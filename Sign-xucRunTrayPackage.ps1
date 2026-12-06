<#
.SYNOPSIS
Signs an xucRun Tray payload with the installed xucRun signing identity.

.DESCRIPTION
Locates the supported installed xucRun executable, requires its valid
Authenticode signer to have exactly one matching private key in the local
machine certificate store, and copies the four Tray payload files into a
new ProgramData staging directory that is created together with an access
control list for administrators and SYSTEM only. Each staged copy must match
its source hash before it is signed and verified. The package files are
replaced only after all signatures succeed,
then recalculates every hash in TrayPackage.json. The protected staging
directory is removed in a finally block.

.PARAMETER PackageDirectory
Directory containing xucRunTray.exe, both language assemblies,
Install-xucRunTray.ps1, and TrayPackage.json. The path is mandatory and must
resolve to an accessible package directory.

.PARAMETER TimestampServer
Optional timestamp service URL passed to Set-AuthenticodeSignature for every
payload file. The default is no timestamp server.

.EXAMPLE
.\Sign-xucRunTrayPackage.ps1 -PackageDirectory 'C:\Packages\xucRun-Tray' `
    -TimestampServer 'http://timestamp.digicert.com'

Signs all payload files with the installed xucRun certificate, timestamps
them, verifies them, and refreshes the manifest hashes.

.NOTES
Requires elevated 64-bit Windows PowerShell 5.1 or a stable, machine-wide
registered 64-bit PowerShell installation from version 7 onward, an installed and validly signed
xucRun at the supported Program Files path, and exactly one corresponding
code-signing certificate with a private key in Cert:\LocalMachine\My.
A PowerShell package installed from the Microsoft Store for a single account
is rejected.
Signing uses a temporary directory under the ProgramData known folder that is
accessible to administrators and SYSTEM only from the moment it is created; an
existing or differently protected staging path aborts signing. Payload files
and manifest hashes are overwritten only after all staged
signatures validate. It never exports the private key. Normal completion
returns 0 when run with powershell.exe -File. Missing files or certificates,
invalid signatures, signing failures, manifest errors, and access failures
are terminating errors and produce a nonzero process exit code.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PackageDirectory,
    [string]$TimestampServer
)

$ErrorActionPreference = 'Stop'
# An elevated run must not auto-load modules from per-user or inherited paths.
# Only .NET calls are used here because no cmdlet may be resolved before this.
$env:PSModulePath = @(
    [IO.Path]::Combine($PSHOME, 'Modules')
    [IO.Path]::Combine(
        [Environment]::GetFolderPath([Environment+SpecialFolder]::System),
        'WindowsPowerShell\v1.0\Modules')
) -join [IO.Path]::PathSeparator

function Assert-SupportedPowerShell {
    $isWindowsPowerShell =
        $PSVersionTable.PSEdition -eq 'Desktop' -and
        $PSVersionTable.PSVersion.Major -eq 5 -and
        $PSVersionTable.PSVersion.Minor -eq 1
    $isRegisteredPowerShell =
        $PSVersionTable.PSEdition -eq 'Core' -and
        $PSVersionTable.PSVersion.Major -ge 7 -and
        [string]::IsNullOrWhiteSpace(
            [string]$PSVersionTable.PSVersion.PreReleaseLabel)
    if (-not [Environment]::Is64BitProcess -or
        (-not $isWindowsPowerShell -and -not $isRegisteredPowerShell)) {
        throw 'Run this script with 64-bit Windows PowerShell 5.1 or a stable 64-bit PowerShell installation from version 7 onward that is available to all users.'
    }
    if ($isRegisteredPowerShell) {
        Assert-RequiredPowerShellCapabilities
    }
    $hostPath = (Get-Process -Id $PID).Path
    if ($isWindowsPowerShell) {
        $expectedPath = Join-Path ([Environment]::SystemDirectory) `
            'WindowsPowerShell\v1.0\powershell.exe'
        if (-not [string]::Equals(
            [IO.Path]::GetFullPath($hostPath), [IO.Path]::GetFullPath($expectedPath),
            [StringComparison]::OrdinalIgnoreCase)) {
            throw "Use the supported Windows PowerShell host: $expectedPath"
        }
    }
    else {
        $registeredPaths = @(Get-RegisteredPowerShellHostPaths)
        if (-not ($registeredPaths | Where-Object {
            [string]::Equals(
                [IO.Path]::GetFullPath($_), [IO.Path]::GetFullPath($hostPath),
                [StringComparison]::OrdinalIgnoreCase)
        })) {
            throw "The PowerShell executable does not belong to a supported installation available to all users: $hostPath"
        }
    }
    $current = [IO.Path]::GetFullPath($hostPath)
    while ($current) {
        $item = Get-Item -LiteralPath $current -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "PowerShell host paths must not contain reparse points: $current"
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $current) {
            break
        }
        $current = $parent
    }
    Assert-ProtectedPowerShellHostPath -Path $hostPath
    $signature = Get-AuthenticodeSignature -LiteralPath $hostPath
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
        -not $signature.SignerCertificate -or
        $signature.SignerCertificate.Subject -notmatch
            '(^|,\s*)O=Microsoft Corporation(,|$)') {
        throw "The PowerShell host does not have a valid Microsoft signature: $hostPath"
    }
}

function Assert-RequiredPowerShellCapabilities {
    $requiredCommands = @(
        'Export-Certificate'
        'Get-Acl'
        'Get-AuthenticodeSignature'
        'Get-CimInstance'
        'Get-ScheduledTask'
        'Import-Certificate'
        'New-ScheduledTaskAction'
        'New-ScheduledTaskPrincipal'
        'New-ScheduledTaskSettingsSet'
        'New-ScheduledTaskTrigger'
        'New-SelfSignedCertificate'
        'Register-ScheduledTask'
        'Set-Acl'
        'Set-AuthenticodeSignature'
        'Unregister-ScheduledTask'
    )
    $missingCommands = @($requiredCommands | Where-Object {
        -not (Get-Command $_ -ErrorAction SilentlyContinue)
    })
    if ($missingCommands.Count -ne 0) {
        throw "The PowerShell host lacks required commands: $($missingCommands -join ', ')"
    }
}

function Assert-ProtectedPowerShellHostPath {
    param([Parameter(Mandatory)][string]$Path)

    # A validly signed executable still loads libraries from its own directory.
    # No account other than SYSTEM, administrators, or TrustedInstaller may
    # therefore be able to change, replace, or rename any part of the path.
    $sidType = [Security.Principal.SecurityIdentifier]
    $trustedSids = @(
        'S-1-5-18'
        'S-1-5-32-544'
        [Security.Principal.NTAccount]::new('NT SERVICE', 'TrustedInstaller').
            Translate($sidType).Value
    )
    $rights = [Security.AccessControl.FileSystemRights]
    $changeRights = $rights::WriteData -bor $rights::AppendData -bor
        $rights::WriteExtendedAttributes -bor $rights::WriteAttributes -bor
        $rights::Delete -bor $rights::ChangePermissions -bor $rights::TakeOwnership
    $directoryRights = $changeRights -bor $rights::DeleteSubdirectoriesAndFiles
    $ancestorRights = $rights::DeleteSubdirectoriesAndFiles -bor $rights::Delete -bor
        $rights::ChangePermissions -bor $rights::TakeOwnership
    # GENERIC_ALL and GENERIC_WRITE are not mapped to specific rights in an entry.
    $genericChangeRights = 0x10000000 -bor 0x40000000

    $fullPath = [IO.Path]::GetFullPath($Path)
    $hostDirectory = [IO.Path]::GetDirectoryName($fullPath)
    $current = $fullPath
    while ($current) {
        $item = Get-Item -LiteralPath $current -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "PowerShell path contains a reparse point: $current"
        }
        $acl = Get-Acl -LiteralPath $current
        if ($acl.GetOwner($sidType).Value -notin $trustedSids) {
            throw "PowerShell path has an untrusted owner: $current"
        }
        $forbiddenRights = if ($current -eq $fullPath) {
            $changeRights
        }
        elseif ($current -eq $hostDirectory) {
            $directoryRights
        }
        else {
            $ancestorRights
        }
        foreach ($rule in $acl.GetAccessRules($true, $true, $sidType)) {
            if ($rule.AccessControlType -ne
                    [Security.AccessControl.AccessControlType]::Allow -or
                ($rule.PropagationFlags -band
                    [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0 -or
                $rule.IdentityReference.Value -in $trustedSids) {
                continue
            }
            if (([int]$rule.FileSystemRights -band
                    ([int]$forbiddenRights -bor $genericChangeRights)) -ne 0) {
                throw "PowerShell path can be changed by an unprivileged account: $current"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $current) {
            break
        }
        $current = $parent
    }
}

function Get-RegisteredPowerShellHostPaths {
    $paths = [Collections.Generic.List[string]]::new()
    $localMachine = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine,
        [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $installedVersions = $localMachine.OpenSubKey(
            'SOFTWARE\Microsoft\PowerShellCore\InstalledVersions')
        if ($installedVersions) {
            try {
                foreach ($subKeyName in $installedVersions.GetSubKeyNames()) {
                    $installedVersion = $installedVersions.OpenSubKey($subKeyName)
                    if (-not $installedVersion) {
                        continue
                    }
                    try {
                        $location =
                            [string]$installedVersion.GetValue('InstallLocation', '')
                    }
                    finally {
                        $installedVersion.Dispose()
                    }
                    if (-not [string]::IsNullOrWhiteSpace($location)) {
                        $paths.Add((Join-Path $location 'pwsh.exe'))
                    }
                }
            }
            finally {
                $installedVersions.Dispose()
            }
        }
    }
    finally {
        $localMachine.Dispose()
    }

    if ((Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) -and
        (Get-Command Get-AppxProvisionedPackage -ErrorAction SilentlyContinue)) {
        $packages = @(foreach ($packageName in @(
            'Microsoft.PowerShell', 'Microsoft.PowerShell-LTS')) {
            Get-AppxPackage -AllUsers -Name $packageName
        })
        if ($packages.Count -ne 0) {
            # A Store package installed for one account is registered but not provisioned.
            $provisionedFamilies = @(
                Get-AppxProvisionedPackage -Online | ForEach-Object {
                    $nameParts = ([string]$_.PackageName).Split('_')
                    "$($nameParts[0])_$($nameParts[-1])"
                })
            foreach ($package in $packages) {
                if ($provisionedFamilies -contains $package.PackageFamilyName -and
                    -not [string]::IsNullOrWhiteSpace($package.InstallLocation)) {
                    $paths.Add((Join-Path $package.InstallLocation 'pwsh.exe'))
                }
            }
        }
    }
    return @($paths | Select-Object -Unique)
}

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator privileges are required to use the installed xucRun signing key.'
    }
}

function Get-ValidSigner {
    param([Parameter(Mandatory)][string]$Path)

    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
        -not $signature.SignerCertificate) {
        throw "The installed xucRun does not have a valid signature: $Path " +
            "($($signature.Status))"
    }
    return $signature.SignerCertificate
}

function Assert-ProtectedDirectory {
    param([Parameter(Mandatory)][string]$Path)

    $directory = [IO.DirectoryInfo]::new($Path)
    if (-not $directory.Exists -or
        ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Staging directory is missing or is a reparse point: $Path"
    }
    $trustedSids = @('S-1-5-18', 'S-1-5-32-544')
    $sidType = [Security.Principal.SecurityIdentifier]
    $acl = Get-Acl -LiteralPath $Path
    $rules = @($acl.GetAccessRules($true, $true, $sidType))
    $unexpectedRules = @($rules | Where-Object {
        $_.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow -or
        $_.IdentityReference.Value -notin $trustedSids
    })
    if ($acl.GetOwner($sidType).Value -ne 'S-1-5-32-544' -or
        -not $acl.AreAccessRulesProtected -or
        $rules.Count -eq 0 -or $unexpectedRules.Count -ne 0) {
        throw "Staging directory is not restricted to administrators and SYSTEM: $Path"
    }
    if (@([IO.Directory]::GetFileSystemEntries($Path)).Count -ne 0) {
        throw "Staging directory was not created empty: $Path"
    }
}

function New-ProtectedStagingDirectory {
    $programData = [Environment]::GetFolderPath(
        [Environment+SpecialFolder]::CommonApplicationData)
    if ([string]::IsNullOrWhiteSpace($programData)) {
        throw 'The Windows ProgramData directory could not be resolved.'
    }
    $path = Join-Path $programData (
        'xucRun-Tray-Signing-' + [Guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $path) {
        throw "Staging path already exists: $path"
    }
    if ($PSVersionTable.PSEdition -ne 'Desktop' -and
        -not ('XucRun.SecureDirectory' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace XucRun
{
    public static class SecureDirectory
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct SecurityAttributes
        {
            public int Length;
            public IntPtr SecurityDescriptor;
            public int InheritHandle;
        }

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(
            string descriptor, uint revision, out IntPtr securityDescriptor, IntPtr size);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CreateDirectory(
            string path, ref SecurityAttributes securityAttributes);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LocalFree(IntPtr memory);

        public static void Create(string path)
        {
            const string descriptor =
                "O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)";
            IntPtr securityDescriptor;
            if (!ConvertStringSecurityDescriptorToSecurityDescriptor(
                descriptor, 1, out securityDescriptor, IntPtr.Zero))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            try
            {
                var attributes = new SecurityAttributes
                {
                    Length = Marshal.SizeOf(typeof(SecurityAttributes)),
                    SecurityDescriptor = securityDescriptor,
                    InheritHandle = 0
                };
                if (!CreateDirectory(path, ref attributes))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            finally
            {
                LocalFree(securityDescriptor);
            }
        }
    }
}
'@
    }
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        # .NET Framework takes the descriptor in the creation call. Compiling the
        # native helper instead would pass through the caller's temporary directory.
        $directorySecurity = [Security.AccessControl.DirectorySecurity]::new()
        $directorySecurity.SetSecurityDescriptorSddlForm(
            'O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
        [void][IO.Directory]::CreateDirectory($path, $directorySecurity)
    }
    else {
        [XucRun.SecureDirectory]::Create($path)
    }
    Assert-ProtectedDirectory -Path $path
    return $path
}

Assert-SupportedPowerShell
Assert-Administrator
$packageRoot = (Resolve-Path -LiteralPath $PackageDirectory).ProviderPath
$programFiles = [Environment]::GetFolderPath(
    [Environment+SpecialFolder]::ProgramFiles)
$installedCore = Join-Path $programFiles 'xucRun\xucRun.exe'
if (-not (Test-Path -LiteralPath $installedCore -PathType Leaf)) {
    throw "xucRun is not installed at the supported path: $installedCore"
}
$installedSigner = Get-ValidSigner -Path $installedCore
$certificates = @(Get-ChildItem Cert:\LocalMachine\My -CodeSigningCert |
    Where-Object {
        $_.Thumbprint -eq $installedSigner.Thumbprint -and $_.HasPrivateKey
    })
if ($certificates.Count -ne 1) {
    throw 'The installed xucRun signer does not have one usable private key in ' +
        'Cert:\LocalMachine\My. Install a Tray package signed by the same publisher instead.'
}
$certificate = $certificates[0]
$relativePaths = @(
    'xucRunTray.exe',
    'Languages\xucRunTray.de-DE.dll',
    'Languages\xucRunTray.en-US.dll',
    'Install-xucRunTray.ps1'
)
$staging = New-ProtectedStagingDirectory
try {
    foreach ($relativePath in $relativePaths) {
        $source = Join-Path $packageRoot $relativePath
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
            throw "Tray payload file is missing: $source"
        }
        $target = Join-Path $staging $relativePath
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) `
            -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $target
        if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne
            (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash) {
            throw "Staged Tray payload file does not match its source: $relativePath"
        }
        $arguments = @{
            FilePath = $target
            Certificate = $certificate
            HashAlgorithm = 'SHA256'
            IncludeChain = 'All'
        }
        if (-not [string]::IsNullOrWhiteSpace($TimestampServer)) {
            $arguments.TimestampServer = $TimestampServer
        }
        $result = Set-AuthenticodeSignature @arguments
        if ($result.Status -ne [Management.Automation.SignatureStatus]::Valid) {
            throw "Local signing failed for '$relativePath': $($result.Status)"
        }
        $signature = Get-AuthenticodeSignature -LiteralPath $target
        if (-not $signature.SignerCertificate -or
            $signature.SignerCertificate.Thumbprint -ne $certificate.Thumbprint) {
            throw "Local signature verification failed for '$relativePath'."
        }
    }
    foreach ($relativePath in $relativePaths) {
        Copy-Item -LiteralPath (Join-Path $staging $relativePath) `
            -Destination (Join-Path $packageRoot $relativePath) -Force
    }

    $manifestPath = Join-Path $packageRoot 'TrayPackage.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw |
        ConvertFrom-Json
    foreach ($file in $manifest.files) {
        $path = Join-Path $packageRoot ($file.path -replace '/', '\')
        $file.sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    }
    $manifest | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath $manifestPath -Encoding UTF8
}
finally {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Tray payload signed with installed xucRun signer: $($certificate.Thumbprint)"
