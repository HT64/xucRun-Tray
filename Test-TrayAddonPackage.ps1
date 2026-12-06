<#
.SYNOPSIS
Tests the built xucRun Tray payload and release package contract.

.DESCRIPTION
Validates the selected payload manifest, file set, SHA-256 hashes, versions,
binary metadata, PowerShell syntax, installer behavior contracts, and
signature consistency. It also verifies the bootstrap installer and public
package contents, checks legal-file hashes and NOTICE attribution, exercises
legal-file validation, installation, rollback, and removal in an isolated
temporary directory with system operations mocked, confirms there that an
installation without a user SID touches no logon task, rejects
forbidden Core mutation patterns in the Tray installer, and confirms that the
pinned sibling Core installer contains the required Tray update safeguards. It
also exercises installed-Tray detection with legacy registry data that lacks
the newer installation-location and PowerShell-host values, checks that the
installer announces a new installation, a repair, or an update, and verifies with
mocked package queries that the machine installer and the package signer
accept a PowerShell app package only when it is provisioned for all users, and
that both accept the protected Windows PowerShell path but reject a host in a
temporary directory.
It also checks the unattended install and quiet-uninstall source contracts
used by package managers, runs the unattended target-user decision in child
processes with simulated session users, checks with mocked log and dialog
functions that a failed uninstall writes its diagnostic log with and without
dialogs and ends with the original error, checks in child processes that an
uninstall started without administrator privileges requests them and returns
that result unless NoElevation is given and, when the test itself runs
elevated, that the relaunched script receives the switches and its exit code
is returned, checks that every installer function
is defined at script
scope, and that the installer reads the broker protocol from a stand-in
broker command in an isolated temporary directory. It verifies there as well
that captured child-process output is decoded with the system OEM code page
and freed from ANSI color sequences before it is displayed.
The test reads artifacts and source files without changing the installation.

.PARAMETER Configuration
Artifact configuration to test. Allowed values are Debug and Release; the
default is Release.

.EXAMPLE
.\Test-TrayAddonPackage.ps1 -Configuration Release

Validates the Release payload, bootstrap installer, public package, and
cross-repository update contracts.

.NOTES
Requires PowerShell, a complete previously built and packaged artifact set
for the selected configuration, and the pinned sibling xucRun checkout.
Authenticode status and Windows version-resource metadata are inspected.
The test has no installation side effects and does not sign or rewrite
artifacts; its temporary test directory is removed afterward. Normal
completion returns 0 when run with powershell.exe -File.
Any missing file, parser error, contract mismatch, unexpected package file,
invalid hash, metadata, version, or signature state causes a terminating
error and a nonzero process exit code.
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Release'
)

$ErrorActionPreference = 'Stop'
$expectedCopyright =
    'Copyright (C) 2024-2026 G' + [char]0x00FC + 'nther Thrum'
$expectedNoticeCopyright =
    'Copyright 2024-2026 G' + [char]0x00FC + 'nther Thrum'
$repositoryRoot = $PSScriptRoot
$payloadRoot = Join-Path $repositoryRoot "artifacts\Payload\$Configuration"
$packageRoot = Join-Path $repositoryRoot "artifacts\Package\$Configuration"
$manifestPath = Join-Path $payloadRoot 'TrayPackage.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "Tray package manifest is missing: $manifestPath"
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
[uint32]$manifestProtocolVersion = 0
if ($manifest.schemaVersion -ne 3 -or
    $manifest.component -ne 'xucRun-Tray' -or
    $manifest.productVersion -notmatch '^\d+\.\d+\.\d+\.\d+$' -or
    -not [uint32]::TryParse(
        [string]$manifest.protocolVersion, [ref]$manifestProtocolVersion) -or
    $manifestProtocolVersion -eq 0 -or
    $manifest.coreCommit -notmatch '^[0-9a-f]{40}$' -or
    $null -ne $manifest.requiredCoreProductVersion -or
    $manifest.signingPolicy -ne 'same-as-installed-core') {
    throw 'Tray package manifest contract is invalid.'
}
$expectedPayload = @(
    'xucRunTray.exe',
    'Languages/xucRunTray.de-DE.dll',
    'Languages/xucRunTray.en-US.dll',
    'Install-xucRunTray.ps1'
)
$actualPayload = @($manifest.files.path | Sort-Object)
if (($actualPayload -join "`n") -ne (($expectedPayload | Sort-Object) -join "`n")) {
    throw "Tray package manifest has an unexpected payload: $($actualPayload -join ', ')"
}
foreach ($file in $manifest.files) {
    $path = Join-Path $payloadRoot ($file.path -replace '/', '\')
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Manifested Tray file is missing: $path"
    }
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.sha256) {
        throw "Manifested Tray hash is invalid: $($file.path)"
    }
    if ($file.path -eq 'xucRunTray.exe' -and
        (Get-Item -LiteralPath $path).VersionInfo.ProductVersion -ne
            $manifest.productVersion) {
        throw "Manifested Tray version is invalid: $($file.path)"
    }
    if ($file.path -ne 'Install-xucRunTray.ps1') {
        $versionInfo = (Get-Item -LiteralPath $path).VersionInfo
        if ($versionInfo.CompanyName -ne 'HT64' -or
            $versionInfo.LegalCopyright -ne $expectedCopyright -or
            $versionInfo.FileVersion -ne $manifest.productVersion -or
            $versionInfo.ProductVersion -ne $manifest.productVersion -or
            [string]::IsNullOrWhiteSpace($versionInfo.FileDescription) -or
            [string]::IsNullOrWhiteSpace($versionInfo.OriginalFilename)) {
            throw "Manifested Tray file metadata is incomplete: $($file.path)"
        }
    }
}
$expectedLegal = @('LICENSE', 'NOTICE')
$actualLegal = @($manifest.legalFiles.path | Sort-Object)
if (($actualLegal -join "`n") -ne (($expectedLegal | Sort-Object) -join "`n")) {
    throw "Tray package manifest has unexpected legal files: $($actualLegal -join ', ')"
}
foreach ($file in $manifest.legalFiles) {
    $path = Join-Path $payloadRoot $file.path
    $source = Join-Path $repositoryRoot $file.path
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or
        (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.sha256 -or
        (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $file.sha256) {
        throw "Manifested Tray legal file is missing or invalid: $($file.path)"
    }
}
foreach ($scriptName in @(
    'Install-xucRunTray.ps1',
    'Sign-xucRunTrayPackage.ps1',
    'xucRunTrayInstaller\Installer-Gui.ps1'
)) {
    $path = Join-Path $repositoryRoot $scriptName
    $tokens = $null
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseFile(
        $path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) {
        throw "PowerShell parser error in '$scriptName': $($errors.Message -join '; ')"
    }
}
$machineInstaller = [IO.File]::ReadAllText(
    (Join-Path $repositoryRoot 'Install-xucRunTray.ps1'))
$graphicalInstaller = [IO.File]::ReadAllText(
    (Join-Path $repositoryRoot 'xucRunTrayInstaller\Installer-Gui.ps1'))
$graphicalInstallerTokens = $null
$graphicalInstallerErrors = $null
$graphicalInstallerAst =
    [Management.Automation.Language.Parser]::ParseInput(
        $graphicalInstaller, [ref]$graphicalInstallerTokens,
        [ref]$graphicalInstallerErrors)
if ($graphicalInstallerErrors.Count -ne 0) {
    throw "Tray graphical installer parser error: " +
        ($graphicalInstallerErrors.Message -join '; ')
}
$getInstalledTrayStateFunction = $graphicalInstallerAst.Find({
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Get-InstalledTrayState'
}, $true)
if (-not $getInstalledTrayStateFunction) {
    throw 'Installed-Tray state function was not found.'
}
& {
    $uninstallPath =
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\xucRun Tray'
    $legacyKey = [pscustomobject]@{}
    $legacyKey | Add-Member -MemberType ScriptMethod -Name GetValue -Value {
        param($name, $defaultValue)
        if ($name -eq 'DisplayVersion') {
            return '0.9.1.10'
        }
        return $defaultValue
    }
    function Test-Path {
        param([string]$LiteralPath, [string]$PathType)
        if ([string]::IsNullOrWhiteSpace($LiteralPath)) {
            throw 'Legacy Tray detection passed an empty path.'
        }
        return $LiteralPath -eq $uninstallPath
    }
    function Get-Item {
        param([string]$LiteralPath)
        if ($LiteralPath -ne $uninstallPath) {
            throw "Unexpected installed-Tray path: $LiteralPath"
        }
        return $legacyKey
    }

    . ([scriptblock]::Create($getInstalledTrayStateFunction.Extent.Text))
    $legacyState = Get-InstalledTrayState
    if ($legacyState.Version -ne '0.9.1.10' -or
        $null -ne $legacyState.InstalledAt -or
        -not [string]::IsNullOrWhiteSpace(
            $legacyState.PowerShellDisplayName)) {
        throw 'Legacy installed-Tray state was not handled safely.'
    }
}
$getInstalledTrayTextFunction = $graphicalInstallerAst.Find({
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Get-InstalledTrayText'
}, $true)
if (-not $getInstalledTrayTextFunction) {
    throw 'Installed-Tray text function was not found.'
}
& {
    $t = @{
        InstalledTray = '{0}|{1}|{2}'
        RepairNotice = 'repair'
        UpdateNotice = 'update'
        TrayNotInstalled = 'new'
        UnknownInstallTime = 'unknown'
        UnknownInstallPowerShell = 'unknown'
    }
    $manifest = [pscustomobject]@{ productVersion = '0.9.2.0' }
    function Get-SelectedCulture { return [Globalization.CultureInfo]::InvariantCulture }
    . ([scriptblock]::Create($getInstalledTrayTextFunction.Extent.Text))
    foreach ($case in @(
        @{ State = $null; Expected = 'new' },
        @{ State = [pscustomobject]@{
            Version = '0.9.2.0'; InstalledAt = $null; PowerShellDisplayName = '' }
           Expected = 'repair' },
        @{ State = [pscustomobject]@{
            Version = '0.9.1.10'; InstalledAt = $null; PowerShellDisplayName = '' }
           Expected = 'update' }
    )) {
        $installedTrayState = $case.State
        if (-not (Get-InstalledTrayText).EndsWith($case.Expected)) {
            throw "Installed-Tray notice must end with '$($case.Expected)'."
        }
    }
}
foreach ($scriptName in @('Install-xucRunTray.ps1', 'Sign-xucRunTrayPackage.ps1')) {
    $scriptTokens = $null
    $scriptErrors = $null
    $scriptAst = [Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $repositoryRoot $scriptName), [ref]$scriptTokens, [ref]$scriptErrors)
    $registeredHostPathsFunction = $scriptAst.Find({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-RegisteredPowerShellHostPaths'
    }, $true)
    if (-not $registeredHostPathsFunction) {
        throw "Registered PowerShell path function was not found in '$scriptName'."
    }
    & {
        function Get-AppxPackage {
            param([switch]$AllUsers, [string]$Name)
            if ($Name -eq 'Microsoft.PowerShell') {
                [pscustomobject]@{
                    PackageFamilyName = 'Microsoft.PowerShell_8wekyb3d8bbwe'
                    InstallLocation = 'C:\Test\SingleAccount'
                }
            }
            elseif ($Name -eq 'Microsoft.PowerShell-LTS') {
                [pscustomobject]@{
                    PackageFamilyName = 'Microsoft.PowerShell-LTS_8wekyb3d8bbwe'
                    InstallLocation = 'C:\Test\AllUsers'
                }
            }
        }
        function Get-AppxProvisionedPackage {
            param([switch]$Online)
            [pscustomobject]@{
                PackageName = 'Microsoft.PowerShell-LTS_7.4.6.0_neutral_~_8wekyb3d8bbwe'
            }
        }

        . ([scriptblock]::Create($registeredHostPathsFunction.Extent.Text))
        $registeredHostPaths = @(Get-RegisteredPowerShellHostPaths)
        if ($registeredHostPaths -notcontains 'C:\Test\AllUsers\pwsh.exe' -or
            $registeredHostPaths -contains 'C:\Test\SingleAccount\pwsh.exe') {
            throw "'$scriptName' must accept only PowerShell packages provisioned for all users."
        }
    }
    $protectedHostPathFunction = $scriptAst.Find({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Assert-ProtectedPowerShellHostPath'
    }, $true)
    if (-not $protectedHostPathFunction) {
        throw "PowerShell path protection function was not found in '$scriptName'."
    }
    & {
        . ([scriptblock]::Create($protectedHostPathFunction.Extent.Text))
        Assert-ProtectedPowerShellHostPath -Path (Join-Path (
            [Environment]::GetFolderPath([Environment+SpecialFolder]::System)
        ) 'WindowsPowerShell\v1.0\powershell.exe')
        $unprotectedDirectory = Join-Path ([IO.Path]::GetTempPath()) (
            'xucRun-host-path-test-' + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $unprotectedDirectory | Out-Null
        try {
            $unprotectedHost = Join-Path $unprotectedDirectory 'pwsh.exe'
            [IO.File]::WriteAllText($unprotectedHost, 'test')
            $rejected = $false
            try {
                Assert-ProtectedPowerShellHostPath -Path $unprotectedHost
            }
            catch {
                $rejected = $true
            }
            if (-not $rejected) {
                throw "'$scriptName' must reject a PowerShell path outside protected directories."
            }
        }
        finally {
            Remove-Item -LiteralPath $unprotectedDirectory -Recurse -Force
        }
    }
}
foreach ($requiredContract in @(
    'InstallDate',
    'InstallTimestampUtc',
    '$installationContractVersion = 7',
    'PowerShellHostDisplayName',
    'InstallationContractVersion',
    'QuietUninstallString',
    '-Uninstall -NoSuccessDialog'
)) {
    if (-not $machineInstaller.Contains($requiredContract)) {
        throw "Tray installation timestamp contract is missing '$requiredContract'."
    }
}
foreach ($requiredContract in @(
    '$uninstallSubKey',
    '[Microsoft.Win32.RegistryView]::Registry64',
    '[Microsoft.Win32.RegistryAclExtensions]::SetAccessControl',
    '[Security.AccessControl.RegistryRights]::FullControl'
)) {
    if (-not $machineInstaller.Contains($requiredContract)) {
        throw "Cross-version registry ACL contract is missing '$requiredContract'."
    }
}
foreach ($requiredContract in @(
    'Get-InitialInstallerLanguage',
    '$sessionUserSid\Control Panel\Desktop',
    '$sessionUserSid\Control Panel\International\User Profile',
    'PreferredUILanguages',
    'Get-InstalledTrayState',
    'Get-CompatibleCoreState',
    'InstallTimestampUtc',
    'InstalledTray',
    'PowerShellHostDisplayName',
    'UnknownInstallPowerShell',
    'CoreVersion',
    'CoreCertificate',
    'CertificateSuccess',
    'Installationssprache',
    'Installer language',
    '$languageCombo.Add_SelectedIndexChanged',
    '$script:certificateArguments = Get-CertificateArguments',
    'Update-Language',
    'Eine Aktualisierung derselben',
    'Updating the same PowerShell at its',
    'zuerst der passende Core-Installer und danach dieser Tray-Installer',
    'run the matching Core installer first',
    'Bei der letzten Installation verwendete PowerShell',
    'PowerShell used for the last installation',
    'Einstellungen repariert.',
    'Einstellungen aktualisiert.',
    'will be repaired with the selected settings',
    'will be updated with the selected settings',
    'xucRun Tray will be installed with the selected settings',
    'LicenseTab = ''Lizenzbedingungen''',
    'LicenseTab = ''License terms''',
    '[switch]$Silent',
    'function Invoke-TrayInstallation',
    'Invoke-TrayInstallation -User $selectedUser[0]',
    'installed without configuring autostart'
)) {
    if (-not $graphicalInstaller.Contains($requiredContract)) {
        throw "Tray installer display contract is missing '$requiredContract'."
    }
}
$silentBranch = $graphicalInstallerAst.Find({
    param($node)
    $node -is [Management.Automation.Language.IfStatementAst] -and
    $node.Clauses[0].Item1.Extent.Text -eq '$Silent' -and
    $node.Extent.Text.Contains('Get-CurrentSessionUserSid')
}, $false)
if (-not $silentBranch) {
    throw 'Tray installer silent user selection was not found.'
}
$silentTestRoot = Join-Path ([IO.Path]::GetTempPath()) (
    'xucRunTraySilentUserTest-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $silentTestRoot | Out-Null
try {
    # The branch ends with exit, so each case runs in its own process.
    $silentNotice = Join-Path $silentTestRoot 'diagnostic.log'
    $silentRecord = Join-Path $silentTestRoot 'user.txt'
    $silentScript = Join-Path $silentTestRoot 'case.ps1'
    foreach ($case in @(
        @{ Name = 'an eligible session user'; SessionSid = 'S-1-5-21-2'; User = 'S-1-5-21-2' },
        @{ Name = 'no session user'; SessionSid = ''; User = '' },
        @{ Name = 'an ineligible session user'; SessionSid = 'S-1-5-21-9'; User = '' }
    )) {
        Remove-Item -LiteralPath $silentNotice, $silentRecord -Force `
            -ErrorAction SilentlyContinue
        [IO.File]::WriteAllText($silentScript, @"
`$Silent = `$true
`$DiagnosticLogPath = '$silentNotice'
`$users = @(
    [pscustomobject]@{ Sid = 'S-1-5-21-1' },
    [pscustomobject]@{ Sid = 'S-1-5-21-2' })
function Get-CurrentSessionUserSid {
    if ('$($case.SessionSid)') { return '$($case.SessionSid)' }
    return `$null
}
function Invoke-TrayInstallation {
    param(`$User)
    [IO.File]::WriteAllText('$silentRecord', [string]`$User.Sid)
    return [pscustomobject]@{ Details = '' }
}
$($silentBranch.Extent.Text)
exit 3
"@)
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass `
            -File $silentScript | Out-Null
        if ($LASTEXITCODE -ne 0 -or
            -not (Test-Path -LiteralPath $silentRecord -PathType Leaf) -or
            [IO.File]::ReadAllText($silentRecord) -ne $case.User -or
            (Test-Path -LiteralPath $silentNotice -PathType Leaf) -ne
                ($case.User -eq '')) {
            throw "Silent Tray installation handles $($case.Name) incorrectly."
        }
    }
}
finally {
    Remove-Item -LiteralPath $silentTestRoot -Recurse -Force
}
$readChildProcessOutputFunction = $graphicalInstallerAst.Find({
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Read-ChildProcessOutput'
}, $false)
if (-not $readChildProcessOutputFunction) {
    throw 'Tray installer child-output reader was not found.'
}
$childOutputTestRoot = Join-Path ([IO.Path]::GetTempPath()) (
    'xucRunTrayChildOutputTest-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $childOutputTestRoot | Out-Null
try {
    # ESC[31;1m, "A", one non-ASCII byte of the OEM code page, ESC[0m.
    $childOutputPath = Join-Path $childOutputTestRoot 'stderr.log'
    [IO.File]::WriteAllBytes($childOutputPath, [byte[]](
        0x1B, 0x5B, 0x33, 0x31, 0x3B, 0x31, 0x6D, 0x41, 0x81, 0x1B, 0x5B, 0x30, 0x6D))
    $expectedChildOutput = [Text.Encoding]::GetEncoding(
        [int](Get-ItemProperty -LiteralPath `
            'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').OEMCP).GetString(
        [byte[]](0x41, 0x81))
    . ([scriptblock]::Create($readChildProcessOutputFunction.Extent.Text))
    if ((Read-ChildProcessOutput -Path $childOutputPath) -cne $expectedChildOutput -or
        (Read-ChildProcessOutput -Path (
            Join-Path $childOutputTestRoot 'missing.log')) -ne '') {
        throw 'Tray installer does not turn child process output into readable plain text.'
    }
}
finally {
    Remove-Item -LiteralPath $childOutputTestRoot -Recurse -Force
}
foreach ($requiredContract in @(
    'Get-InstalledTrayProcessUserSids',
    '$runningTrayUserSids + $UserSid',
    'Start-StatusTaskIfUserLoggedOn -Sid $sid',
    "Relative = 'Install-xucRunTray.ps1'",
    'Get-FileHash -LiteralPath $file.Destination',
    'Get-ValidSignerHash -Path $file.Destination'
)) {
    if (-not $machineInstaller.Contains($requiredContract)) {
        throw "Tray process restart contract is missing '$requiredContract'."
    }
}
foreach ($requiredContract in @(
    'Show-TrayUninstallSuccess',
    'Write-TrayUninstallDiagnostic',
    'Show-TrayUninstallFailure',
    'InstallerLogs',
    '-WindowStyle Hidden',
    'Open log folder',
    'xucRun Tray wurde erfolgreich deinstalliert.',
    'xucRun Tray was uninstalled successfully.',
    'das lokale xucRun-Zertifikat',
    'stored credentials and approvals'
)) {
    if (-not $machineInstaller.Contains($requiredContract)) {
        throw "Tray uninstall confirmation contract is missing '$requiredContract'."
    }
}
$installer = Join-Path $repositoryRoot (
    "artifacts\$Configuration\xucRunTray-Installer.exe")
if (-not (Test-Path -LiteralPath $installer -PathType Leaf)) {
    throw "Tray bootstrap installer is missing: $installer"
}
$installerVersionInfo = (Get-Item -LiteralPath $installer).VersionInfo
if ($installerVersionInfo.CompanyName -ne 'HT64' -or
    $installerVersionInfo.LegalCopyright -ne $expectedCopyright -or
    $installerVersionInfo.ProductVersion -ne $manifest.productVersion) {
    throw 'Tray bootstrap installer metadata does not match the package contract.'
}
$versionedInstaller = Join-Path $packageRoot (
    "xucRun-Tray-$($manifest.productVersion)-x64.exe")
if (-not (Test-Path -LiteralPath $versionedInstaller -PathType Leaf)) {
    throw "Versioned Tray bootstrap installer is missing: $versionedInstaller"
}
$installerSignature =
    Get-AuthenticodeSignature -LiteralPath $versionedInstaller
$payloadSignatures = @(
    foreach ($file in $manifest.files) {
        Get-AuthenticodeSignature -LiteralPath (
            Join-Path $payloadRoot ($file.path -replace '/', '\'))
    }
)
if ($installerSignature.Status -eq [Management.Automation.SignatureStatus]::NotSigned) {
    if (@($payloadSignatures | Where-Object {
        $_.Status -ne [Management.Automation.SignatureStatus]::NotSigned
    }).Count -ne 0) {
        throw 'Unsigned Tray package contains a signed payload file.'
    }
}
elseif ($installerSignature.Status.ToString() -in @('Valid', 'NotTrusted') -and
    $installerSignature.SignerCertificate) {
    if (@($payloadSignatures | Where-Object {
        $_.Status.ToString() -notin @('Valid', 'NotTrusted') -or
        -not $_.SignerCertificate -or
        $_.SignerCertificate.Thumbprint -ne
            $installerSignature.SignerCertificate.Thumbprint
    }).Count -ne 0) {
        throw 'Signed Tray package does not use one certificate for installer and payload.'
    }
}
else {
    throw "Tray package installer signature is invalid: $($installerSignature.Status)"
}
$checksumPath = Join-Path $packageRoot 'SHA256SUMS.txt'
$checksums = @{}
foreach ($line in [IO.File]::ReadAllLines($checksumPath)) {
    if ($line -notmatch '^([0-9A-F]{64})  (.+)$') {
        throw "Tray release checksum line is invalid: $line"
    }
    if ($checksums.ContainsKey($matches[2])) {
        throw "Tray release checksum file contains duplicate '$($matches[2])'."
    }
    $checksums[$matches[2]] = $matches[1]
}
$installerName = Split-Path -Leaf $versionedInstaller
$expectedHash = $checksums[$installerName]
if ($expectedHash -ne
    (Get-FileHash -LiteralPath $versionedInstaller -Algorithm SHA256).Hash) {
    throw 'Tray bootstrap installer checksum is invalid.'
}
foreach ($legalFileName in @('LICENSE', 'NOTICE')) {
    $legalFile = Join-Path $packageRoot $legalFileName
    if (-not (Test-Path -LiteralPath $legalFile -PathType Leaf)) {
        throw "Public Tray release is missing $legalFileName."
    }
    if ($checksums[$legalFileName] -ne
        (Get-FileHash -LiteralPath $legalFile -Algorithm SHA256).Hash) {
        throw "Public Tray release checksum is invalid for $legalFileName."
    }
    if ($legalFileName -eq 'NOTICE' -and
        -not ([IO.File]::ReadAllText($legalFile).Contains(
            $expectedNoticeCopyright))) {
        throw 'Tray release NOTICE does not identify the expected copyright holder.'
    }
}
$toolchainReport = Join-Path $packageRoot 'BUILD-TOOLCHAIN.txt'
if (-not (Test-Path -LiteralPath $toolchainReport -PathType Leaf)) {
    throw 'Public Tray release is missing BUILD-TOOLCHAIN.txt.'
}
if ($checksums['BUILD-TOOLCHAIN.txt'] -ne
    (Get-FileHash -LiteralPath $toolchainReport -Algorithm SHA256).Hash) {
    throw 'Tray release BUILD-TOOLCHAIN.txt checksum is invalid.'
}
$expectedChecksumNames = @(
    'BUILD-TOOLCHAIN.txt',
    $installerName,
    'LICENSE',
    'NOTICE'
) | Sort-Object
$actualChecksumNames = @($checksums.Keys | Sort-Object)
if (($actualChecksumNames -join "`n") -cne
    ($expectedChecksumNames -join "`n")) {
    throw "Tray release checksum entries differ from the exact contract: " +
        ($actualChecksumNames -join ', ')
}
$toolchainText = [IO.File]::ReadAllText($toolchainReport)
foreach ($requiredToolchainLine in @(
    'Format-Version: 1',
    'Product: xucRun Tray',
    "Configuration: $Configuration",
    'Platform: x64',
    'Visual-Studio-Version:',
    'MSBuild-Version:',
    'MSVC-Toolset-Version:',
    'MSVC-Compiler-Version:',
    'Windows-SDK-Version:'
)) {
    if ($toolchainText -notmatch
        "(?m)^$([regex]::Escape($requiredToolchainLine))") {
        throw "Tray release toolchain report is missing '$requiredToolchainLine'."
    }
}
$publishedFiles = @(
    Get-ChildItem -LiteralPath $packageRoot -Recurse -File |
        ForEach-Object {
            $_.FullName.Substring($packageRoot.Length).TrimStart('\')
        } | Sort-Object
)
$expectedPublishedFiles = @(
    'BUILD-TOOLCHAIN.txt',
    $installerName,
    'LICENSE',
    'NOTICE',
    'SHA256SUMS.txt'
) | Sort-Object
if (($publishedFiles -join "`n") -ne ($expectedPublishedFiles -join "`n")) {
    throw "Tray release package contains unexpected files: $($publishedFiles -join ', ')"
}

$installerScript = [IO.File]::ReadAllText(
    (Join-Path $repositoryRoot 'Install-xucRunTray.ps1'))
foreach ($forbidden in @(
    'New-Service',
    'sc.exe create',
    'xucRunApproval.exe'
)) {
    if ($installerScript.Contains($forbidden)) {
        throw "Tray installer contains forbidden xucRun mutation '$forbidden'."
    }
}
if ($installerScript -match
    'New-ItemProperty[\s\S]{0,300}SensitiveClientSignerSha256') {
    throw 'Tray installer must not modify the xucRun broker signer binding.'
}
if (-not $installerScript.Contains(
        'Get-BrokerProtocolVersion -Path $installedBroker')) {
    throw 'Tray installer must read the installed broker protocol without modifying Core.'
}
$installerTokens = $null
$installerErrors = $null
$installerAst = [Management.Automation.Language.Parser]::ParseInput(
    $installerScript, [ref]$installerTokens, [ref]$installerErrors)
$isFunctionDefinition = {
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst]
}
# The installer calls its functions from script scope; a nested definition is invisible there.
$scriptScopeFunctions = @($installerAst.FindAll($isFunctionDefinition, $false))
if ($scriptScopeFunctions.Count -ne
    @($installerAst.FindAll($isFunctionDefinition, $true)).Count) {
    throw 'Tray installer must define all of its functions at script scope.'
}
$uninstallBranch = $installerAst.Find({
    param($node)
    $node -is [Management.Automation.Language.IfStatementAst] -and
    $node.Clauses[0].Item1.Extent.Text -eq '$Uninstall' -and
    $node.Extent.Text.Contains('Write-TrayUninstallDiagnostic')
}, $false)
if (-not $uninstallBranch) {
    throw 'Tray installer uninstall failure handling was not found.'
}
foreach ($noSuccessDialog in @($true, $false)) {
    $uninstallCalls = [Collections.Generic.List[string]]::new()
    $uninstallFailure = $null
    try {
        & ([scriptblock]::Create(@"
param(`$NoSuccessDialog, `$uninstallCalls)
`$Uninstall = `$true
function Test-Administrator { `$true }
function Assert-SupportedPowerShell { throw 'Simulated uninstall failure.' }
function Write-TrayUninstallDiagnostic { `$uninstallCalls.Add('log'); return 'log' }
function Show-TrayUninstallFailure { `$uninstallCalls.Add('dialog') }
$($uninstallBranch.Extent.Text)
"@)) $noSuccessDialog $uninstallCalls
    }
    catch {
        $uninstallFailure = $_
    }
    $expectedUninstallCalls = if ($noSuccessDialog) { 'log' } else { 'log dialog' }
    if (-not $uninstallFailure -or
        $uninstallFailure.Exception.Message -cne 'Simulated uninstall failure.' -or
        ($uninstallCalls -join ' ') -cne $expectedUninstallCalls) {
        throw 'A failed Tray uninstall must always write its log and keep its error.'
    }
}
$elevatedUninstallFunction = $installerAst.Find({
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Invoke-ElevatedUninstall'
}, $false)
if (-not $elevatedUninstallFunction) {
    throw 'Tray installer elevation request was not found.'
}
# The directory name contains spaces because the installed script path does.
$elevationTestRoot = Join-Path ([IO.Path]::GetTempPath()) (
    'xucRun Uninstall Elevation Test ' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $elevationTestRoot | Out-Null
try {
    # The branch ends with exit, so each case runs in its own process.
    $elevationRecord = Join-Path $elevationTestRoot 'record.txt'
    $elevationScript = Join-Path $elevationTestRoot 'case.ps1'
    $elevationTestHost = (Get-Process -Id $PID).Path
    [IO.File]::WriteAllText($elevationScript, @"
param([switch]`$NoElevation)
# The uninstall error would otherwise be written to the error stream.
trap { exit 5 }
`$Uninstall = `$true
`$NoSuccessDialog = `$true
function Test-Administrator { `$false }
function Invoke-ElevatedUninstall {
    [IO.File]::WriteAllText('$elevationRecord', 'requested')
    return 7
}
function Assert-SupportedPowerShell { }
function Assert-Administrator { throw 'Not elevated.' }
function Write-TrayUninstallDiagnostic { return 'log' }
$($uninstallBranch.Extent.Text)
exit 3
"@)
    & $elevationTestHost -NoProfile -ExecutionPolicy Bypass `
        -File $elevationScript | Out-Null
    if ($LASTEXITCODE -ne 7 -or
        -not (Test-Path -LiteralPath $elevationRecord -PathType Leaf)) {
        throw 'A Tray uninstall without administrator privileges must request them and return that result.'
    }
    Remove-Item -LiteralPath $elevationRecord -Force
    & $elevationTestHost -NoProfile -ExecutionPolicy Bypass `
        -File $elevationScript -NoElevation | Out-Null
    if ($LASTEXITCODE -ne 5 -or (Test-Path -LiteralPath $elevationRecord)) {
        throw 'NoElevation must keep a Tray uninstall from requesting administrator privileges.'
    }
    # A real request shows the Windows elevation prompt unless this test
    # already runs elevated, so the relaunch itself is exercised only then.
    $elevationTestPrincipal = [Security.Principal.WindowsPrincipal]::new(
        [Security.Principal.WindowsIdentity]::GetCurrent())
    if ($elevationTestPrincipal.IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)) {
        [IO.File]::WriteAllText($elevationScript, @"
param([switch]`$Uninstall, [switch]`$NoSuccessDialog, [switch]`$NoElevation)
if (`$NoElevation) {
    [IO.File]::WriteAllText('$elevationRecord',
        "`$([bool]`$Uninstall) `$([bool]`$NoSuccessDialog)")
    exit 9
}
`$systemDirectory = [Environment]::GetFolderPath(
    [Environment+SpecialFolder]::System)
$($elevatedUninstallFunction.Extent.Text)
exit (Invoke-ElevatedUninstall)
"@)
        & $elevationTestHost -NoProfile -ExecutionPolicy Bypass `
            -File $elevationScript -Uninstall -NoSuccessDialog | Out-Null
        if ($LASTEXITCODE -ne 9 -or
            -not (Test-Path -LiteralPath $elevationRecord -PathType Leaf) -or
            [IO.File]::ReadAllText($elevationRecord) -cne 'True True') {
            throw 'The elevated Tray uninstall must receive the switches and return its exit code.'
        }
    }
}
finally {
    Remove-Item -LiteralPath $elevationTestRoot -Recurse -Force
    # The expected nonzero exit codes of these cases must not become the
    # result of a caller that evaluates the last exit code.
    $global:LASTEXITCODE = 0
}
$protocolReader = $scriptScopeFunctions |
    Where-Object Name -eq 'Get-BrokerProtocolVersion' |
    Select-Object -First 1
if (-not $protocolReader) {
    throw 'Tray installer must define Get-BrokerProtocolVersion at script scope.'
}
$protocolTestRoot = Join-Path ([IO.Path]::GetTempPath()) (
    'xucRunTrayProtocolTest-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $protocolTestRoot | Out-Null
try {
    $brokerStandIn = Join-Path $protocolTestRoot 'broker.cmd'
    [IO.File]::WriteAllText(
        $brokerStandIn,
        "@echo xucRunBroker protocol $manifestProtocolVersion`r`n",
        [Text.Encoding]::ASCII)
    Invoke-Expression $protocolReader.Extent.Text
    if ((Get-BrokerProtocolVersion -Path $brokerStandIn) -ne $manifestProtocolVersion) {
        throw 'Tray installer does not read the broker protocol version correctly.'
    }
}
finally {
    Remove-Item -LiteralPath $protocolTestRoot -Recurse -Force
}
$coreInstaller = [IO.File]::ReadAllText(
    (Join-Path $repositoryRoot '..\xucRun-Core\Install-xucRun.ps1'))
foreach ($requiredContract in @(
    'Assert-TrayCompatibleWithCorePackage',
    'BrokerProtocolVersion',
    'Get-BrokerProtocolVersion -Path $PackageBrokerPath',
    "XUCRUN_TRAY_PROTOCOL_COMPATIBILITY=",
    'does not use the Core package signer'
)) {
    if (-not $coreInstaller.Contains($requiredContract)) {
        throw "xucRun installer is missing Tray update contract '$requiredContract'."
    }
}

function Test-LegalFileLifecycle {
    param($Manifest, [string]$SourcePayloadRoot, [string]$InstallerScript)

    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput(
        $InstallerScript, [ref]$tokens, [ref]$errors)
    foreach ($name in @('Assert-NotReparsePoint', 'Remove-Tray')) {
        $definition = $ast.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq $name
        }, $true)
        if (-not $definition) {
            throw "Tray installer function is missing: $name"
        }
        Invoke-Expression $definition.Extent.Text
    }

    $validationStart = $InstallerScript.IndexOf('$payload = @(')
    $validationEnd = $InstallerScript.IndexOf(
        'if ($UserSid) {', $validationStart)
    $installStart = $InstallerScript.IndexOf('$staging = Join-Path $programFiles (')
    $installEnd = $InstallerScript.IndexOf(
        'Write-Host "xucRun Tray $($manifest.productVersion) installed', $installStart)
    if ($validationStart -lt 0 -or $validationEnd -lt $validationStart -or
        $installStart -lt 0 -or $installEnd -lt $installStart) {
        throw 'Tray installer payload lifecycle could not be located.'
    }
    $validation = $InstallerScript.Substring(
        $validationStart, $validationEnd - $validationStart)
    $installation = $InstallerScript.Substring(
        $installStart, $installEnd - $installStart)

    function Get-ValidSignerHash {
        param([string]$Path)
        if ((Split-Path -Leaf $Path) -in @('LICENSE', 'NOTICE',
            'LICENSE-xucRun-Tray.txt', 'NOTICE-xucRun-Tray.txt')) {
            throw 'Unsigned legal files must not be checked as signed payload.'
        }
        return 'test-signer'
    }
    function Get-InstalledTrayProcessUserSids { return @() }
    function Stop-InstalledTray {}
    function Remove-StatusTasks {}
    function Set-StatusTask {
        param([string]$Sid)
        if ($failTask) { throw 'Injected task failure' }
    }
    function Set-TrayUninstallRegistryAcl {}
    function New-ItemProperty {}
    function Start-StatusTaskIfUserLoggedOn {
        param([string]$Sid)
        if (-not $Sid) { throw 'A Tray start was requested without a user.' }
        return 'Deferred'
    }

    $testRoot = Join-Path ([IO.Path]::GetTempPath()) (
        'xucRun-Tray-legal-test-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $testRoot | Out-Null
    try {
        $packageRoot = Join-Path $testRoot 'package'
        $programFiles = Join-Path $testRoot 'program-files'
        $installDirectory = Join-Path $programFiles 'xucRun'
        $languageDirectory = Join-Path $installDirectory 'Languages'
        $legalDirectory = Join-Path $installDirectory 'Licenses'
        $installedTray = Join-Path $installDirectory 'xucRunTray.exe'
        $installedInstaller = Join-Path $installDirectory 'Install-xucRunTray.ps1'
        $uninstallPath = Join-Path $testRoot 'uninstall-entry'
        $trayLanguageFiles = @('xucRunTray.de-DE.dll', 'xucRunTray.en-US.dll')
        $expectedSigner = 'test-signer'
        $UserSid = 'S-1-5-21-1-2-3-1001'
        $failTask = $false
        New-Item -ItemType Directory -Path $packageRoot, $languageDirectory -Force |
            Out-Null
        foreach ($file in @($Manifest.files) + @($Manifest.legalFiles)) {
            $relative = $file.path.Replace('/', '\')
            $target = Join-Path $packageRoot $relative
            New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force |
                Out-Null
            Copy-Item -LiteralPath (Join-Path $SourcePayloadRoot $relative) `
                -Destination $target
        }

        foreach ($name in @('LICENSE', 'NOTICE')) {
            $path = Join-Path $packageRoot $name
            Remove-Item -LiteralPath $path
            $failure = $null
            try { Invoke-Expression $validation } catch { $failure = $_ }
            if (-not $failure -or $failure.Exception.Message -notmatch 'package file is missing') {
                throw "Missing $name was not rejected by the Tray installer."
            }
            [IO.File]::WriteAllText($path, 'tampered')
            $failure = $null
            try { Invoke-Expression $validation } catch { $failure = $_ }
            if (-not $failure -or $failure.Exception.Message -notmatch 'hash validation failed') {
                throw "Tampered $name was not rejected by the Tray installer."
            }
            Copy-Item -LiteralPath (Join-Path $SourcePayloadRoot $name) `
                -Destination $path -Force
        }

        Invoke-Expression $validation
        $failTask = $true
        $failure = $null
        try { Invoke-Expression $installation } catch { $failure = $_ }
        if (-not $failure -or $failure.Exception.Message -notmatch 'Injected task failure' -or
            (Test-Path -LiteralPath $legalDirectory)) {
            throw 'The simulated first installation did not roll back its new legal directory.'
        }
        # The injected task failure stays active: no logon task may be touched.
        $UserSid = ''
        Invoke-Expression $installation
        if ($startDisposition -ne 'NotConfigured' -or
            -not (Test-Path -LiteralPath $installedTray -PathType Leaf)) {
            throw 'Installation without a user did not install the Tray without autostart.'
        }
        $UserSid = 'S-1-5-21-1-2-3-1001'
        $failTask = $false
        Invoke-Expression $installation
        foreach ($name in @('LICENSE', 'NOTICE')) {
            $installed = Join-Path $legalDirectory "$name-xucRun-Tray.txt"
            if ((Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash -ne
                (Get-FileHash -LiteralPath (Join-Path $packageRoot $name) -Algorithm SHA256).Hash) {
                throw "Tray installation did not install $name."
            }
            [IO.File]::WriteAllText($installed, 'before-migration')
            [IO.File]::WriteAllText(
                (Join-Path $installDirectory "$name-xucRun-Tray.txt"), 'legacy')
        }
        $failTask = $true
        $failure = $null
        try { Invoke-Expression $installation } catch { $failure = $_ }
        if (-not $failure -or $failure.Exception.Message -notmatch 'Injected task failure') {
            throw 'The simulated Tray migration failure was not reported.'
        }
        foreach ($name in @('LICENSE', 'NOTICE')) {
            if ([IO.File]::ReadAllText((Join-Path $legalDirectory "$name-xucRun-Tray.txt")) -ne
                    'before-migration' -or
                [IO.File]::ReadAllText((Join-Path $installDirectory "$name-xucRun-Tray.txt")) -ne
                    'legacy') {
                throw "Tray rollback did not restore both locations for $name."
            }
        }
        $failTask = $false
        Invoke-Expression $installation
        foreach ($name in @('LICENSE', 'NOTICE')) {
            $installed = Join-Path $legalDirectory "$name-xucRun-Tray.txt"
            if ((Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash -ne
                (Get-FileHash -LiteralPath (Join-Path $packageRoot $name) -Algorithm SHA256).Hash) {
                throw "Tray update did not replace $name."
            }
            if (Test-Path -LiteralPath (Join-Path $installDirectory "$name-xucRun-Tray.txt")) {
                throw "Tray update did not remove the legacy $name."
            }
            [IO.File]::WriteAllText($installed, 'before-rollback')
        }
        $failTask = $true
        $failure = $null
        try { Invoke-Expression $installation } catch { $failure = $_ }
        if (-not $failure -or $failure.Exception.Message -notmatch 'Injected task failure') {
            throw 'The simulated Tray installation failure was not reported.'
        }
        foreach ($name in @('LICENSE', 'NOTICE')) {
            $installed = Join-Path $legalDirectory "$name-xucRun-Tray.txt"
            if ([IO.File]::ReadAllText($installed) -ne 'before-rollback') {
                throw "Tray rollback did not restore $name."
            }
            [IO.File]::WriteAllText((Join-Path $legalDirectory "$name-xucRun.txt"), 'core')
            [IO.File]::WriteAllText((Join-Path $installDirectory "$name-xucRun-Tray.txt"), 'legacy')
        }
        Remove-Tray
        foreach ($name in @('LICENSE', 'NOTICE')) {
            if ((Test-Path -LiteralPath (Join-Path $legalDirectory "$name-xucRun-Tray.txt")) -or
                (Test-Path -LiteralPath (Join-Path $installDirectory "$name-xucRun-Tray.txt")) -or
                [IO.File]::ReadAllText((Join-Path $legalDirectory "$name-xucRun.txt")) -ne 'core') {
                throw "Tray removal did not preserve the separate Core $name."
            }
        }
    }
    finally {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}

Test-LegalFileLifecycle -Manifest $manifest -SourcePayloadRoot $payloadRoot `
    -InstallerScript $installerScript

Write-Host "xucRun Tray add-on package contract passed: $($manifest.productVersion)"
