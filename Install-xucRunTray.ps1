<#
.SYNOPSIS
Validates, installs, updates, or removes the xucRun Tray add-on.

.DESCRIPTION
In the Install parameter set, validates a Tray package manifest, hashes,
versions, Authenticode signers, the installed xucRun broker protocol and broker
authorization, and, when UserSid is specified, the selected local user. Unless
ValidateOnly is specified,
it stages and revalidates the payload, stops installed Tray processes, backs
up replaced files, installs the Tray executable, language resources, this
installer, and the separately hash-checked LICENSE and NOTICE as
Licenses\LICENSE-xucRun-Tray.txt and Licenses\NOTICE-xucRun-Tray.txt,
removes legacy copies from the installation root, configures a per-user
logon task when UserSid is specified, and writes a protected uninstall
entry including the contract version required by local development refreshes.
Without UserSid, no logon task is created or changed and logon tasks of
earlier installations remain in place.
Failed replacement is rolled back; previously running Tray instances
are restarted where possible.

In the Uninstall parameter set, it first requests administrator privileges
through the Windows elevation prompt when it was started without them. It then
stops the installed Tray, removes all of
its logon tasks, files, and uninstall registration, but leaves xucRun Core,
the broker, certificates, credentials, and approvals unchanged. Uninstall
success or failure is shown to the interactive user unless NoSuccessDialog is
specified; with and without that switch, a failure is also written to a
protected diagnostic-log directory when possible.

In the EnableAutostart and DisableAutostart parameter sets, it creates,
repairs, or removes only the selected user's Tray logon task in an existing
standalone Tray installation. These maintenance operations do not start or
stop the running Tray process.

.PARAMETER PackageDirectory
Directory containing TrayPackage.json, the signed payload, LICENSE and NOTICE.
Required for installation and validation. The directory and payload files
must exist, must not be reparse points, and must satisfy the manifest and
same-signer checks.

.PARAMETER UserSid
SID of the regular local Windows user whose Tray logon task is validated,
created, or removed. Required for EnableAutostart and DisableAutostart and
optional for installation and validation: when omitted there, the Tray is
installed or validated without configuring autostart. An empty value, special
profiles, and SIDs without a local profile are rejected.

.PARAMETER ValidateOnly
Performs all package, installed-Core, broker-binding, signature, and user
validation without staging files or changing the installation. Defaults to
false and is valid only in the Install parameter set.

.PARAMETER Uninstall
Selects removal instead of installation. This mandatory switch for the
Uninstall parameter set cannot be combined with PackageDirectory, UserSid,
or ValidateOnly.

.PARAMETER NoSuccessDialog
Suppresses uninstall success and failure dialogs for unattended removal.
This switch belongs only to the Uninstall parameter set; failures still
terminate, are written to the caller, and are recorded in the diagnostic log
when possible.

.PARAMETER NoElevation
Fails instead of requesting administrator privileges when uninstallation is
started without them. Without this switch, such a run starts the same
PowerShell host and this script again through the Windows elevation prompt,
waits for it, and returns its exit code; that elevated run receives this
switch. It belongs only to the Uninstall parameter set.

.PARAMETER EnableAutostart
Creates or repairs the selected user's non-elevated Tray logon task in an
existing standalone Tray installation.

.PARAMETER DisableAutostart
Removes only the selected user's Tray logon task from an existing standalone
Tray installation.

.EXAMPLE
.\Install-xucRunTray.ps1 -PackageDirectory 'C:\Packages\xucRun-Tray' `
    -UserSid 'S-1-5-21-123456789-123456789-123456789-1001' -ValidateOnly

Validates the package and target account without modifying the installed
system.

.EXAMPLE
.\Install-xucRunTray.ps1 -PackageDirectory 'C:\Packages\xucRun-Tray'

Installs or updates the Tray without creating or changing a logon task.

.EXAMPLE
.\Install-xucRunTray.ps1 -Uninstall

Removes only the Tray add-on and its autostart tasks.

.EXAMPLE
.\Install-xucRunTray.ps1 -Uninstall -NoSuccessDialog

Removes the Tray add-on without displaying dialogs.

.EXAMPLE
.\Install-xucRunTray.ps1 -EnableAutostart `
    -UserSid 'S-1-5-21-123456789-123456789-123456789-1001'

Creates or repairs the selected user's non-elevated Tray logon task.

.EXAMPLE
.\Install-xucRunTray.ps1 -DisableAutostart `
    -UserSid 'S-1-5-21-123456789-123456789-123456789-1001'

Removes only the selected user's Tray logon task.

.NOTES
Requires elevated 64-bit Windows PowerShell 5.1 or a stable, machine-wide
registered 64-bit PowerShell installation from version 7 onward on Windows. A PowerShell package
installed from the Microsoft Store for a single account is rejected. Installation requires a
supported xucRun installation in Program Files, a matching broker protocol,
trusted same-publisher signatures, an intact broker authorization, and
permission to modify Program Files, HKLM, processes, and Task Scheduler.
Security checks reject reparse points and mismatched hashes or signers.
The uninstall entry and elevated autostart maintenance use the PowerShell host
selected during installation.
Installation changes Tray files, scheduled tasks, and the Tray uninstall
key; removal deletes those resources and may create a diagnostic log under
ProgramData. Removal started without administrator privileges requests them
through the Windows elevation prompt unless NoElevation is specified; a
declined request changes nothing and is a terminating error. Normal completion
returns 0 when run with powershell.exe -File.
Validation, authorization, file, registry, task, or rollback failures are
terminating errors and produce a nonzero process exit code; immediate Tray
restart failure is reported as a warning and does not fail installation.
#>
[CmdletBinding(DefaultParameterSetName = 'Install')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Install')]
    [string]$PackageDirectory,
    [Parameter(ParameterSetName = 'Install')]
    [Parameter(Mandatory, ParameterSetName = 'EnableAutostart')]
    [Parameter(Mandatory, ParameterSetName = 'DisableAutostart')]
    [ValidateNotNullOrEmpty()]
    [string]$UserSid,
    [Parameter(ParameterSetName = 'Install')]
    [switch]$ValidateOnly,
    [Parameter(Mandatory, ParameterSetName = 'Uninstall')]
    [switch]$Uninstall,
    [Parameter(ParameterSetName = 'Uninstall')]
    [switch]$NoSuccessDialog,
    [Parameter(ParameterSetName = 'Uninstall')]
    [switch]$NoElevation,
    [Parameter(Mandatory, ParameterSetName = 'EnableAutostart')]
    [switch]$EnableAutostart,
    [Parameter(Mandatory, ParameterSetName = 'DisableAutostart')]
    [switch]$DisableAutostart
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
$programFiles = [Environment]::GetFolderPath(
    [Environment+SpecialFolder]::ProgramFiles)
$installDirectory = Join-Path $programFiles 'xucRun'
$languageDirectory = Join-Path $installDirectory 'Languages'
$legalDirectory = Join-Path $installDirectory 'Licenses'
$installedCore = Join-Path $installDirectory 'xucRun.exe'
$installedBroker = Join-Path $installDirectory 'xucRunBroker.exe'
$installedTray = Join-Path $installDirectory 'xucRunTray.exe'
$installedInstaller = Join-Path $installDirectory 'Install-xucRunTray.ps1'
$trayLanguageFiles = @('xucRunTray.de-DE.dll', 'xucRunTray.en-US.dll')
$taskPath = '\xucRun\'
$taskPrefix = 'BrokerStatus-'
# Contract 7 includes unattended uninstall registration.
$installationContractVersion = 7
$uninstallSubKey =
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\xucRun Tray'
$uninstallPath = 'HKLM:\' + $uninstallSubKey
$coreUninstallPath =
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\xucRun'
$coreParametersPath =
    'HKLM:\SYSTEM\CurrentControlSet\Services\xucRunBroker\Parameters'
$installerLogDirectory = Join-Path ([Environment]::GetFolderPath(
    [Environment+SpecialFolder]::CommonApplicationData)) 'xucRun\InstallerLogs'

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
    Assert-NotReparsePoint -Path $hostPath
    Assert-ProtectedPowerShellHostPath -Path $hostPath
    $signature = Get-AuthenticodeSignature -LiteralPath $hostPath
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
        -not $signature.SignerCertificate -or
        $signature.SignerCertificate.Subject -notmatch
            '(^|,\s*)O=Microsoft Corporation(,|$)') {
        throw "The PowerShell host does not have a valid Microsoft signature: $hostPath"
    }
}

function Get-BrokerProtocolVersion {
    param([Parameter(Mandatory)][string]$Path)

    $output = @(& $Path /version 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "The broker protocol version could not be read from '$Path' " +
            "(exit code $LASTEXITCODE): $($output -join ' ')"
    }
    $text = ($output -join "`n").Trim()
    if ($text -notmatch '^xucRunBroker protocol ([1-9]\d*)$') {
        throw "The broker returned an invalid protocol version: $text"
    }
    [uint32]$protocolVersion = 0
    if (-not [uint32]::TryParse($Matches[1], [ref]$protocolVersion)) {
        throw "The broker returned an unsupported protocol version: $($Matches[1])"
    }
    return $protocolVersion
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

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-Administrator {
    if (-not (Test-Administrator)) {
        throw 'Administrator privileges are required to install or remove xucRun Tray.'
    }
}

function Invoke-ElevatedUninstall {
    # Package managers start the registered uninstall command without
    # elevation. The same PowerShell host then runs this script again through
    # the Windows elevation prompt, and that run validates itself as usual
    # before it changes anything. NoElevation keeps that run from asking again.
    $arguments = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass ' +
        '-File "' + $PSCommandPath + '" -Uninstall -NoElevation'
    if ($NoSuccessDialog) {
        $arguments += ' -NoSuccessDialog'
    }
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = [IO.Path]::GetFullPath((Get-Process -Id $PID).Path)
    $startInfo.Arguments = $arguments
    $startInfo.WorkingDirectory = [Environment]::GetFolderPath(
        [Environment+SpecialFolder]::System)
    $startInfo.UseShellExecute = $true
    $startInfo.Verb = 'runas'
    $startInfo.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
    try {
        $process = [Diagnostics.Process]::Start($startInfo)
    }
    catch {
        $startError = $_.Exception.GetBaseException()
        if ($startError -is [ComponentModel.Win32Exception] -and
            $startError.NativeErrorCode -eq 1223) {
            throw 'The Windows request for administrator privileges was declined. Nothing was changed.'
        }
        throw
    }
    if (-not $process) {
        throw 'The elevated uninstallation could not be started.'
    }
    try {
        $process.WaitForExit()
        return $process.ExitCode
    }
    finally {
        $process.Dispose()
    }
}

function Assert-NotReparsePoint {
    param([Parameter(Mandatory)][string]$Path)

    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Reparse points are not allowed for the Tray installation: $Path"
        }
    }
}

function Get-ValidSignerHash {
    param([Parameter(Mandatory)][string]$Path)

    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
        -not $signature.SignerCertificate) {
        throw "A valid trusted signature is required: $Path ($($signature.Status))"
    }
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        return [Convert]::ToBase64String(
            $sha256.ComputeHash($signature.SignerCertificate.RawData))
    }
    finally {
        $sha256.Dispose()
    }
}

function Stop-InstalledTray {
    Get-CimInstance -ClassName Win32_Process -Filter "Name='xucRunTray.exe'" |
        Where-Object {
            $_.ExecutablePath -and
            [string]::Equals($_.ExecutablePath, $installedTray,
                [StringComparison]::OrdinalIgnoreCase)
        } |
        ForEach-Object {
            Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop
        }
}

function Initialize-TaskFolder {
    $scheduler = New-Object -ComObject 'Schedule.Service'
    $scheduler.Connect()
    try {
        [void]$scheduler.GetFolder('\').GetFolder('xucRun')
    }
    catch {
        if ($_.Exception.HResult -notin @(-2147024894, -2147024893)) {
            throw
        }
        [void]$scheduler.GetFolder('\').CreateFolder('xucRun')
    }
}

function Set-TrayUninstallRegistryAcl {
    $inheritance = [Security.AccessControl.InheritanceFlags]::ContainerInherit
    $propagation = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $administratorsSid =
        [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $usersSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
    $acl = [Security.AccessControl.RegistrySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($administratorsSid)
    $acl.AddAccessRule([Security.AccessControl.RegistryAccessRule]::new(
        $systemSid, 'FullControl', $inheritance, $propagation, $allow))
    $acl.AddAccessRule([Security.AccessControl.RegistryAccessRule]::new(
        $administratorsSid, 'FullControl', $inheritance, $propagation, $allow))
    $acl.AddAccessRule([Security.AccessControl.RegistryAccessRule]::new(
        $usersSid, 'ReadKey', $inheritance, $propagation, $allow))
    $localMachine = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine,
        [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $key = $localMachine.OpenSubKey(
            $uninstallSubKey,
            [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
            [Security.AccessControl.RegistryRights]::FullControl)
        if (-not $key) {
            throw "The Tray uninstall registry key does not exist: $uninstallSubKey"
        }
        try {
            if ($PSVersionTable.PSEdition -eq 'Core') {
                [Microsoft.Win32.RegistryAclExtensions]::SetAccessControl(
                    $key, $acl)
            }
            else {
                $key.SetAccessControl($acl)
            }
        }
        finally {
            $key.Dispose()
        }
    }
    finally {
        $localMachine.Dispose()
    }
}

function Assert-SelectableUser {
    param([Parameter(Mandatory)][string]$Sid)

    $securityIdentifier = [Security.Principal.SecurityIdentifier]::new($Sid)
    [void]$securityIdentifier.Translate([Security.Principal.NTAccount])
    $profile = Get-CimInstance -ClassName Win32_UserProfile -Filter "SID='$Sid'"
    if (-not $profile -or $profile.Special) {
        throw "No regular local user profile exists for SID '$Sid'."
    }
}

function Set-StatusTask {
    param([Parameter(Mandatory)][string]$Sid)

    Assert-SelectableUser -Sid $Sid
    Initialize-TaskFolder
    $action = New-ScheduledTaskAction -Execute $installedTray
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $Sid
    $principal = New-ScheduledTaskPrincipal -UserId $Sid -LogonType Interactive `
        -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName ($taskPrefix + $Sid) -TaskPath $taskPath `
        -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Force | Out-Null
}

function Get-InstalledTrayProcessUserSids {
    $sids = @{}
    foreach ($process in @(Get-CimInstance -ClassName Win32_Process `
        -Filter "Name='xucRunTray.exe'")) {
        if (-not $process.ExecutablePath -or
            -not [string]::Equals($process.ExecutablePath, $installedTray,
                [StringComparison]::OrdinalIgnoreCase)) {
            continue
        }
        $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid
        if ($owner.ReturnValue -eq 0 -and
            -not [string]::IsNullOrWhiteSpace($owner.Sid)) {
            $sids[$owner.Sid] = $true
        }
    }
    return @($sids.Keys)
}

function Test-TrayProcessForUser {
    param([Parameter(Mandatory)][string]$Sid)

    return $Sid -in @(Get-InstalledTrayProcessUserSids)
}

function Test-InteractiveUserLoggedOn {
    param([Parameter(Mandatory)][string]$Sid)

    foreach ($process in @(Get-CimInstance -ClassName Win32_Process `
        -Filter "Name='explorer.exe'")) {
        $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid
        if ($owner.ReturnValue -eq 0 -and $owner.Sid -eq $Sid) {
            return $true
        }
    }
    return $false
}

function Start-StatusTaskIfUserLoggedOn {
    param([Parameter(Mandatory)][string]$Sid)

    if (-not (Test-InteractiveUserLoggedOn -Sid $Sid)) {
        return 'Deferred'
    }
    try {
        Start-ScheduledTask -TaskName ($taskPrefix + $Sid) -TaskPath $taskPath
        $deadline = [DateTime]::UtcNow.AddSeconds(10)
        do {
            if (Test-TrayProcessForUser -Sid $Sid) {
                return 'Started'
            }
            Start-Sleep -Milliseconds 200
        } while ([DateTime]::UtcNow -lt $deadline)
        Write-Warning "xucRun Tray did not start for the logged-on SID '$Sid'."
    }
    catch {
        Write-Warning "xucRun Tray could not be started for SID '$Sid': $($_.Exception.Message)"
    }
    return 'Failed'
}

function Remove-StatusTasks {
    Get-ScheduledTask -TaskPath $taskPath -ErrorAction SilentlyContinue |
        Where-Object { $_.TaskName.StartsWith($taskPrefix) } |
        Unregister-ScheduledTask -Confirm:$false
    Remove-EmptyTaskFolder
}

function Remove-StatusTask {
    param([Parameter(Mandatory)][string]$Sid)

    $task = Get-ScheduledTask -TaskPath $taskPath `
        -TaskName ($taskPrefix + $Sid) -ErrorAction SilentlyContinue
    if ($task) {
        $task | Unregister-ScheduledTask -Confirm:$false
    }
    Remove-EmptyTaskFolder
}

function Remove-EmptyTaskFolder {
    $scheduler = New-Object -ComObject 'Schedule.Service'
    $scheduler.Connect()
    try {
        $folder = $scheduler.GetFolder('\').GetFolder('xucRun')
        if ($folder.GetTasks(0).Count -eq 0 -and
            $folder.GetFolders(0).Count -eq 0) {
            $scheduler.GetFolder('\').DeleteFolder('xucRun', 0)
        }
    }
    catch {
        if ($_.Exception.HResult -notin @(-2147024894, -2147024893)) {
            throw
        }
    }
}

function Set-InstallerLogDirectoryAcl {
    param([Parameter(Mandatory)][string]$Path)

    $inheritance =
        [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $propagation = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $administratorsSid =
        [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $usersSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($administratorsSid)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $systemSid, 'FullControl', $inheritance, $propagation, $allow))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $administratorsSid, 'FullControl', $inheritance, $propagation, $allow))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $usersSid, 'ReadAndExecute', $inheritance, $propagation, $allow))
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Initialize-InstallerLogDirectory {
    # The log directory and its parent may be missing or may have been created
    # by another account before xucRun was installed. Missing directories are
    # created already restricted, because a directory restricted afterwards
    # briefly inherits the ProgramData rights that let any account add entries.
    # Existing ones must belong to administrators or SYSTEM.
    $inheritance =
        [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $propagation = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $sidType = [Security.Principal.SecurityIdentifier]
    $systemSid = $sidType::new('S-1-5-18')
    $administratorsSid = $sidType::new('S-1-5-32-544')
    foreach ($directory in @(
        (Split-Path -Parent $installerLogDirectory), $installerLogDirectory
    )) {
        if (-not (Test-Path -LiteralPath $directory)) {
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
                [void][IO.Directory]::CreateDirectory($directory, $directorySecurity)
            }
            else {
                [XucRun.SecureDirectory]::Create($directory)
            }
        }
        Assert-NotReparsePoint -Path $directory
        $owner = (Get-Acl -LiteralPath $directory).GetOwner($sidType)
        if (-not (Test-Path -LiteralPath $directory -PathType Container) -or
            $owner.Value -notin @('S-1-5-18', 'S-1-5-32-544')) {
            throw "Log directory is not owned by administrators or SYSTEM: $directory"
        }
    }
    Set-InstallerLogDirectoryAcl -Path $installerLogDirectory
}

function Write-TrayUninstallDiagnostic {
    param([Parameter(Mandatory)][Management.Automation.ErrorRecord]$ErrorRecord)

    Initialize-InstallerLogDirectory
    $logPath = Join-Path $installerLogDirectory (
        'xucRunTray-Uninstall-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.log')
    $lines = @(
        "TimestampUtc=$([DateTimeOffset]::UtcNow.ToString('o'))",
        'Component=xucRun Tray uninstall',
        "Computer=$env:COMPUTERNAME",
        "PowerShell=$($PSVersionTable.PSVersion)",
        '',
        'ExceptionType:',
        $ErrorRecord.Exception.GetType().FullName,
        '',
        'Message:',
        $ErrorRecord.Exception.Message,
        '',
        'Category:',
        [string]$ErrorRecord.CategoryInfo,
        '',
        'FullyQualifiedErrorId:',
        $ErrorRecord.FullyQualifiedErrorId,
        '',
        'Position:',
        $ErrorRecord.InvocationInfo.PositionMessage,
        '',
        'ScriptStackTrace:',
        $ErrorRecord.ScriptStackTrace
    )
    Set-Content -LiteralPath $logPath -Value $lines -Encoding UTF8
    return $logPath
}

function Show-TrayUninstallFailure {
    param(
        [Parameter(Mandatory)][string]$Details,
        [string]$LogPath,
        [string]$LogError
    )

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $german =
        [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'de'
    if ($german) {
        $title = 'xucRun Tray deinstallieren'
        $headingText = 'Die Deinstallation ist fehlgeschlagen.'
        $detailsText = 'Fehlerdetails:'
        $logText = 'Diagnoseprotokoll:'
        $openText = 'Protokollordner ' + [char]0x00F6 + 'ffnen'
        $closeText = 'Schlie' + [char]0x00DF + 'en'
        $logUnavailable = 'Das Diagnoseprotokoll konnte nicht geschrieben werden.'
        $openFailed = 'Der Protokollordner konnte nicht ge' +
            [char]0x00F6 + 'ffnet werden.'
    }
    else {
        $title = 'Uninstall xucRun Tray'
        $headingText = 'Uninstall failed.'
        $detailsText = 'Error details:'
        $logText = 'Diagnostic log:'
        $openText = 'Open log folder'
        $closeText = 'Close'
        $logUnavailable = 'The diagnostic log could not be written.'
        $openFailed = 'The log folder could not be opened.'
    }

    $form = [Windows.Forms.Form]::new()
    $form.Text = $title
    $form.ClientSize = [Drawing.Size]::new(680, 330)
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.StartPosition = 'CenterScreen'

    $heading = [Windows.Forms.Label]::new()
    $heading.AutoSize = $true
    $heading.Font = [Drawing.Font]::new(
        $form.Font, [Drawing.FontStyle]::Bold)
    $heading.Location = [Drawing.Point]::new(20, 18)
    $heading.Text = $headingText
    $form.Controls.Add($heading)

    $detailsLabel = [Windows.Forms.Label]::new()
    $detailsLabel.SetBounds(20, 52, 640, 20)
    $detailsLabel.Text = $detailsText
    $form.Controls.Add($detailsLabel)
    $detailsBox = [Windows.Forms.TextBox]::new()
    $detailsBox.SetBounds(20, 74, 640, 86)
    $detailsBox.Multiline = $true
    $detailsBox.ReadOnly = $true
    $detailsBox.ScrollBars = 'Vertical'
    $detailsBox.Text = $Details
    $form.Controls.Add($detailsBox)

    $logLabel = [Windows.Forms.Label]::new()
    $logLabel.SetBounds(20, 176, 640, 20)
    $logLabel.Text = $logText
    $form.Controls.Add($logLabel)
    $logBox = [Windows.Forms.TextBox]::new()
    $logBox.SetBounds(20, 198, 640, 24)
    $logBox.ReadOnly = $true
    $logBox.Text = if ($LogPath) {
        $LogPath
    } else {
        "$logUnavailable $LogError".Trim()
    }
    $form.Controls.Add($logBox)

    $openButton = [Windows.Forms.Button]::new()
    $openButton.SetBounds(378, 274, 180, 34)
    $openButton.Text = $openText
    $openButton.Enabled = -not [string]::IsNullOrWhiteSpace($LogPath)
    $openButton.Add_Click({
        try {
            [void][Diagnostics.Process]::Start(
                'explorer.exe',
                ('"{0}"' -f [IO.Path]::GetDirectoryName($LogPath)))
        }
        catch {
            [Windows.Forms.MessageBox]::Show(
                "$openFailed`r`n`r`n$($_.Exception.Message)",
                $title, 'OK', 'Error') | Out-Null
        }
    })
    $form.Controls.Add($openButton)

    $closeButton = [Windows.Forms.Button]::new()
    $closeButton.SetBounds(566, 274, 94, 34)
    $closeButton.Text = $closeText
    $closeButton.DialogResult = 'OK'
    $form.AcceptButton = $closeButton
    $form.CancelButton = $closeButton
    $form.Controls.Add($closeButton)

    [void]$form.ShowDialog()
}

function Remove-Tray {
    Assert-NotReparsePoint -Path $installDirectory
    Assert-NotReparsePoint -Path $legalDirectory
    Stop-InstalledTray
    Remove-StatusTasks
    foreach ($name in @('LICENSE-xucRun-Tray.txt', 'NOTICE-xucRun-Tray.txt')) {
        foreach ($directory in @($legalDirectory, $installDirectory)) {
            $path = Join-Path $directory $name
            Assert-NotReparsePoint -Path $path
            if (Test-Path -LiteralPath $path) {
                if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                    throw "Tray legal file is not a file: $path"
                }
                Remove-Item -LiteralPath $path -Force
            }
        }
    }
    foreach ($path in @(
        $installedTray,
        (Join-Path $languageDirectory $trayLanguageFiles[0]),
        (Join-Path $languageDirectory $trayLanguageFiles[1])
    )) {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $uninstallPath -Recurse -Force `
        -ErrorAction SilentlyContinue
    Write-Host 'xucRun Tray was removed. The xucRun installation was not changed.'
    Remove-Item -LiteralPath $installedInstaller -Force -ErrorAction SilentlyContinue
}

function Show-TrayUninstallSuccess {
    $german =
        [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'de'
    if ($german) {
        $title = 'xucRun Tray deinstallieren'
        $message = @'
xucRun Tray wurde erfolgreich deinstalliert.

Entfernt wurden:
- Tray-Programmdateien, Sprachressourcen und Lizenzdateien
- alle xucRun-Tray-Autostartaufgaben
- Deinstallationseintrag xucRun Tray

Beibehalten wurden:
- xucRun Core und der Brokerdienst
- das lokale xucRun-Zertifikat
- gespeicherte Anmeldedaten und Freigaben
'@
    }
    else {
        $title = 'Uninstall xucRun Tray'
        $message = @'
xucRun Tray was uninstalled successfully.

Removed:
- Tray program files, language resources, and license files
- all xucRun Tray autostart tasks
- xucRun Tray uninstall entry

Unchanged:
- xucRun Core and the broker service
- the local xucRun certificate
- stored credentials and approvals
'@
    }
    Add-Type -AssemblyName System.Windows.Forms
    [Windows.Forms.MessageBox]::Show(
        $message.Trim(), $title, 'OK', 'Information') | Out-Null
}

if ($EnableAutostart -or $DisableAutostart) {
    Assert-SupportedPowerShell
    Assert-Administrator
    $resolvedScript = (Resolve-Path -LiteralPath $PSCommandPath).ProviderPath
    if (-not [string]::Equals(
        $resolvedScript, $installedInstaller,
        [StringComparison]::OrdinalIgnoreCase)) {
        throw "Autostart maintenance must use the installed Tray script: $installedInstaller"
    }
    if (-not (Test-Path -LiteralPath $installedTray -PathType Leaf)) {
        throw "xucRun Tray is not installed at the supported path: $installedTray"
    }
    Assert-NotReparsePoint -Path $installDirectory
    Assert-NotReparsePoint -Path $installedTray
    $UserSid = ([Security.Principal.SecurityIdentifier]::new($UserSid)).Value
    Assert-SelectableUser -Sid $UserSid
    if ($EnableAutostart) {
        Set-StatusTask -Sid $UserSid
    }
    else {
        Remove-StatusTask -Sid $UserSid
    }
    return
}

if ($Uninstall) {
    if (-not $NoElevation -and -not (Test-Administrator)) {
        exit (Invoke-ElevatedUninstall)
    }
    try {
        Assert-SupportedPowerShell
        Assert-Administrator
        Remove-Tray
        if (-not $NoSuccessDialog) {
            Show-TrayUninstallSuccess
        }
    }
    catch {
        $uninstallError = $_
        $logPath = $null
        $logError = $null
        try {
            $logPath =
                Write-TrayUninstallDiagnostic -ErrorRecord $uninstallError
        }
        catch {
            $logError = $_.Exception.Message
        }
        if (-not $NoSuccessDialog) {
            Show-TrayUninstallFailure `
                -Details $uninstallError.Exception.Message `
                -LogPath $logPath -LogError $logError
        }
        throw
    }
    return
}

Assert-SupportedPowerShell
Assert-Administrator

$packageRoot = (Resolve-Path -LiteralPath $PackageDirectory).ProviderPath
Assert-NotReparsePoint -Path $packageRoot
$manifestPath = Join-Path $packageRoot 'TrayPackage.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "Tray package manifest is missing: $manifestPath"
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
[uint32]$manifestProtocolVersion = 0
if ($manifest.schemaVersion -ne 3 -or $manifest.component -ne 'xucRun-Tray' -or
    -not [uint32]::TryParse(
        [string]$manifest.protocolVersion, [ref]$manifestProtocolVersion) -or
    $manifestProtocolVersion -eq 0 -or
    $manifest.signingPolicy -ne 'same-as-installed-core') {
    throw 'The Tray package manifest is unsupported.'
}
if (-not (Test-Path -LiteralPath $installedCore -PathType Leaf)) {
    throw "xucRun is not installed at the supported path: $installedCore"
}
Assert-NotReparsePoint -Path $installDirectory
Assert-NotReparsePoint -Path $languageDirectory
Assert-NotReparsePoint -Path $legalDirectory
if (-not (Test-Path -LiteralPath $coreParametersPath)) {
    throw 'The supported xucRun broker authorization is missing.'
}
if (Test-Path -LiteralPath $coreUninstallPath) {
    $registeredCoreLocation =
        (Get-Item -LiteralPath $coreUninstallPath).GetValue('InstallLocation', '')
    if (-not [string]::Equals(
        [IO.Path]::GetFullPath([string]$registeredCoreLocation),
        [IO.Path]::GetFullPath($installDirectory),
        [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The registered xucRun installation path is invalid.'
    }
}
if ((Test-Path -LiteralPath $installedTray -PathType Leaf) -and
    -not (Test-Path -LiteralPath $uninstallPath)) {
    throw 'An xucRun Tray installation not managed by this add-on is present. ' +
        'Use the installer that manages the existing installation.'
}
$coreVersion = (Get-Item -LiteralPath $installedCore).VersionInfo.ProductVersion
$expectedSigner = Get-ValidSignerHash -Path $installedCore
$parameters = Get-Item -LiteralPath $coreParametersPath
$registeredClientPath = [string]$parameters.GetValue(
    'SensitiveClientImagePath', '')
$registeredSigner = $parameters.GetValue('SensitiveClientSignerSha256', $null)
if (-not [string]::Equals(
    [IO.Path]::GetFullPath($registeredClientPath),
    [IO.Path]::GetFullPath($installedCore),
    [StringComparison]::OrdinalIgnoreCase) -or
    $registeredSigner -isnot [byte[]] -or
    [Convert]::ToBase64String($registeredSigner) -ne $expectedSigner) {
    throw 'The installed xucRun broker authorization does not match xucRun.exe.'
}
$brokerSigner = Get-ValidSignerHash -Path $installedBroker
if ($brokerSigner -ne $expectedSigner) {
    throw 'The installed broker signer does not match xucRun.exe.'
}
$installedProtocolVersion = Get-BrokerProtocolVersion -Path $installedBroker
if ($installedProtocolVersion -ne $manifestProtocolVersion) {
    throw "Tray version $($manifest.productVersion) requires broker protocol " +
        "$($manifest.protocolVersion); installed xucRun $coreVersion provides protocol " +
        "$installedProtocolVersion."
}
$payload = @(
    @{ Relative = 'xucRunTray.exe'; Destination = $installedTray },
    @{
        Relative = 'Languages\xucRunTray.de-DE.dll'
        Destination = Join-Path $languageDirectory 'xucRunTray.de-DE.dll'
    },
    @{
        Relative = 'Languages\xucRunTray.en-US.dll'
        Destination = Join-Path $languageDirectory 'xucRunTray.en-US.dll'
    },
    @{
        Relative = 'Install-xucRunTray.ps1'
        Destination = $installedInstaller
    },
    @{
        Relative = 'LICENSE'
        Destination = Join-Path $legalDirectory 'LICENSE-xucRun-Tray.txt'
    },
    @{
        Relative = 'NOTICE'
        Destination = Join-Path $legalDirectory 'NOTICE-xucRun-Tray.txt'
    }
)
foreach ($file in $payload) {
    $source = Join-Path $packageRoot $file.Relative
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Tray package file is missing: $source"
    }
    Assert-NotReparsePoint -Path $source
    $file.IsLegal = $file.Relative -in @('LICENSE', 'NOTICE')
    $manifestEntries = if ($file.IsLegal) { $manifest.legalFiles } else { $manifest.files }
    $entry = @($manifestEntries | Where-Object {
        $_.path -eq $file.Relative.Replace('\', '/')
    })
    if ($entry.Count -ne 1 -or
        (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne
        $entry[0].sha256) {
        throw "Tray package hash validation failed: $($file.Relative)"
    }
    $file.VerifiedHash = $entry[0].sha256
    if ($file.Relative -eq 'xucRunTray.exe' -and
        (Get-Item -LiteralPath $source).VersionInfo.ProductVersion -ne
            $manifest.productVersion) {
        throw "Tray package version validation failed: $($file.Relative)"
    }
    if (-not $file.IsLegal -and
        (Get-ValidSignerHash -Path $source) -ne $expectedSigner) {
        throw "Tray package signer does not match the installed xucRun: $($file.Relative)"
    }
}
if ($UserSid) {
    Assert-SelectableUser -Sid $UserSid
}
$autostartSummary = if ($UserSid) {
    "for SID $UserSid"
}
else {
    'without configuring autostart'
}
if ($ValidateOnly) {
    Write-Host "xucRun Tray package validation passed for xucRun $coreVersion $autostartSummary."
    return
}

$staging = Join-Path $programFiles (
    '.xucRun-Tray-staging-' + [Guid]::NewGuid().ToString('N'))
$backup = Join-Path $programFiles (
    '.xucRun-Tray-backup-' + [Guid]::NewGuid().ToString('N'))
$startDisposition = if ($UserSid) { 'Deferred' } else { 'NotConfigured' }
New-Item -ItemType Directory -Path $staging | Out-Null
Assert-NotReparsePoint -Path $staging
try {
    foreach ($file in $payload) {
        $target = Join-Path $staging $file.Relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) `
            -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $packageRoot $file.Relative) `
            -Destination $target
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne
            $file.VerifiedHash -or
            (-not $file.IsLegal -and
                (Get-ValidSignerHash -Path $target) -ne $expectedSigner)) {
            throw "Protected Tray staging validation failed: $($file.Relative)"
        }
    }
    $runningTrayUserSids = @(Get-InstalledTrayProcessUserSids)
    Stop-InstalledTray
    New-Item -ItemType Directory -Path $backup | Out-Null
    Assert-NotReparsePoint -Path $backup
    foreach ($file in $payload) {
        Assert-NotReparsePoint -Path $file.Destination
        if (Test-Path -LiteralPath $file.Destination -PathType Leaf) {
            $backupPath = Join-Path $backup $file.Relative
            New-Item -ItemType Directory -Path (Split-Path -Parent $backupPath) `
                -Force | Out-Null
            Copy-Item -LiteralPath $file.Destination -Destination $backupPath
        }
    }
    foreach ($name in @('LICENSE-xucRun-Tray.txt', 'NOTICE-xucRun-Tray.txt')) {
        $legacyPath = Join-Path $installDirectory $name
        Assert-NotReparsePoint -Path $legacyPath
        if (Test-Path -LiteralPath $legacyPath) {
            if (-not (Test-Path -LiteralPath $legacyPath -PathType Leaf)) {
                throw "Legacy Tray legal file is not a file: $legacyPath"
            }
            $legacyBackup = Join-Path (Join-Path $backup 'Legacy') $name
            New-Item -ItemType Directory -Path (Split-Path -Parent $legacyBackup) `
                -Force | Out-Null
            Copy-Item -LiteralPath $legacyPath -Destination $legacyBackup
        }
    }
    $legalDirectoryExisted = Test-Path -LiteralPath $legalDirectory -PathType Container
    try {
        New-Item -ItemType Directory -Path $languageDirectory -Force | Out-Null
        Assert-NotReparsePoint -Path $legalDirectory
        New-Item -ItemType Directory -Path $legalDirectory -Force | Out-Null
        Set-Acl -LiteralPath $legalDirectory -AclObject (
            Get-Acl -LiteralPath $installDirectory)
        foreach ($file in $payload) {
            Assert-NotReparsePoint -Path $file.Destination
            Copy-Item -LiteralPath (Join-Path $staging $file.Relative) `
                -Destination $file.Destination -Force
            if ((Get-FileHash -LiteralPath $file.Destination -Algorithm SHA256).
                    Hash -ne $file.VerifiedHash -or
                (-not $file.IsLegal -and
                    (Get-ValidSignerHash -Path $file.Destination) -ne $expectedSigner)) {
                throw "Installed Tray validation failed: $($file.Destination)"
            }
        }
        foreach ($name in @('LICENSE-xucRun-Tray.txt', 'NOTICE-xucRun-Tray.txt')) {
            $legacyPath = Join-Path $installDirectory $name
            Assert-NotReparsePoint -Path $legacyPath
            if (Test-Path -LiteralPath $legacyPath -PathType Leaf) {
                Remove-Item -LiteralPath $legacyPath -Force
            }
        }
        if ($UserSid) {
            Set-StatusTask -Sid $UserSid
        }

        New-Item -Path $uninstallPath -Force | Out-Null
        Set-TrayUninstallRegistryAcl
        New-ItemProperty -Path $uninstallPath `
            -Name InstallationContractVersion -PropertyType DWord `
            -Value $installationContractVersion -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name DisplayName `
            -PropertyType String -Value 'xucRun Tray' -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name DisplayVersion `
            -PropertyType String -Value $manifest.productVersion -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name BrokerProtocolVersion `
            -PropertyType DWord -Value $manifestProtocolVersion -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name InstallDate `
            -PropertyType String -Value (Get-Date -Format 'yyyyMMdd') -Force |
            Out-Null
        New-ItemProperty -Path $uninstallPath -Name InstallTimestampUtc `
            -PropertyType String -Value (
                [DateTimeOffset]::UtcNow.ToString(
                    'o', [Globalization.CultureInfo]::InvariantCulture)) -Force |
            Out-Null
        New-ItemProperty -Path $uninstallPath -Name Publisher `
            -PropertyType String -Value 'HT64' -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name InstallLocation `
            -PropertyType String -Value $installDirectory -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name DisplayIcon `
            -PropertyType String -Value $installedTray -Force | Out-Null
        # Versions before 0.9.1.11 did not persist the selected PowerShell.
        $selectedPowerShell = (Get-Process -Id $PID).Path
        New-ItemProperty -Path $uninstallPath -Name PowerShellHostPath `
            -PropertyType String -Value $selectedPowerShell -Force | Out-Null
        $powerShellDisplayName = if ($PSVersionTable.PSEdition -eq 'Desktop') {
            'Windows PowerShell 5.1'
        }
        else {
            "PowerShell $($PSVersionTable.PSVersion)"
        }
        New-ItemProperty -Path $uninstallPath -Name PowerShellHostDisplayName `
            -PropertyType String -Value $powerShellDisplayName -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name UninstallString `
            -PropertyType String -Value (
                '"' + $selectedPowerShell + '" -NoProfile -WindowStyle Hidden ' +
                '-ExecutionPolicy Bypass -File "' +
                $installedInstaller + '" -Uninstall') -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name QuietUninstallString `
            -PropertyType String -Value (
                '"' + $selectedPowerShell + '" -NoProfile -WindowStyle Hidden ' +
                '-ExecutionPolicy Bypass -File "' +
                $installedInstaller + '" -Uninstall -NoSuccessDialog') -Force |
            Out-Null
        New-ItemProperty -Path $uninstallPath -Name NoModify `
            -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $uninstallPath -Name NoRepair `
            -PropertyType DWord -Value 1 -Force | Out-Null
        foreach ($sid in @($runningTrayUserSids + $UserSid | Where-Object { $_ } |
            Sort-Object -Unique)) {
            $disposition = Start-StatusTaskIfUserLoggedOn -Sid $sid
            if ($sid -eq $UserSid) {
                $startDisposition = $disposition
            }
        }
    }
    catch {
        foreach ($file in $payload) {
            $backupPath = Join-Path $backup $file.Relative
            if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
                Copy-Item -LiteralPath $backupPath `
                    -Destination $file.Destination -Force
            }
            else {
                Remove-Item -LiteralPath $file.Destination -Force `
                    -ErrorAction SilentlyContinue
            }
        }
        foreach ($name in @('LICENSE-xucRun-Tray.txt', 'NOTICE-xucRun-Tray.txt')) {
            $legacyBackup = Join-Path (Join-Path $backup 'Legacy') $name
            if (Test-Path -LiteralPath $legacyBackup -PathType Leaf) {
                $legacyPath = Join-Path $installDirectory $name
                Assert-NotReparsePoint -Path $legacyPath
                Copy-Item -LiteralPath $legacyBackup -Destination $legacyPath -Force
            }
        }
        if (-not $legalDirectoryExisted -and
            (Test-Path -LiteralPath $legalDirectory -PathType Container)) {
            Assert-NotReparsePoint -Path $legalDirectory
            if (@([IO.Directory]::EnumerateFileSystemEntries($legalDirectory)).Count -eq 0) {
                Remove-Item -LiteralPath $legalDirectory -Force
            }
        }
        foreach ($sid in $runningTrayUserSids) {
            [void](Start-StatusTaskIfUserLoggedOn -Sid $sid)
        }
        throw
    }
}
finally {
    Remove-Item -LiteralPath $staging, $backup -Recurse -Force `
        -ErrorAction SilentlyContinue
}

Write-Host "xucRun Tray $($manifest.productVersion) installed $autostartSummary."
Write-Host "XUCRUN_TRAY_START_DISPOSITION=$startDisposition"
