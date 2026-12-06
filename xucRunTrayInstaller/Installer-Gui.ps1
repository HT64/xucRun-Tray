<#
.SYNOPSIS
Runs the localized graphical xucRun Tray installation workflow.

.DESCRIPTION
Validates the embedded package manifest and hashes, the installed xucRun
broker protocol, signer, and broker authorization, then displays a German or English
Windows Forms interface. It lists eligible local profiles, shows the Core
certificate and existing Tray state, states whether the run installs, repairs,
or updates xucRun Tray, and lets the user choose the installer
language and target account. It uses the PowerShell installation selected in
the native installer dialog. Automatic installer language is selected by
default and follows the Windows language preferences of the interactive
session user, including when UAC uses a different administrator account.
Explicitly selecting German or English changes the installer UI. Settings,
installation details, security information,
and the bundled license and notices are shown on separate tabs.
The information is available offline and requires acknowledgment for every
installation or update. The red icon from the installed, signer-validated
approval helper identifies the elevated installer window, while the standard
xucRun icon embedded in the graphical installer is displayed in the header.
A README link is opened through the desktop shell.
When required, it invokes the bundled signing
helper so the payload uses the installed Core identity, revalidates hashes,
and invokes the machine installer first for validation and then installation.
The process and uninstallation information explains the Core-then-Tray repair
order when the recorded PowerShell installation is removed or relocated.
With Silent, the same package and Core checks run without windows or prompts.
The Tray user is the active interactive session user if that account is an
eligible local profile. Otherwise the Tray is installed without configuring
autostart, no other account is chosen, and a notice is written to
DiagnosticLogPath.

.PARAMETER PackageDirectory
Mandatory directory containing TrayPackage.json, LICENSE, NOTICE, the complete
payload, and Sign-xucRunTrayPackage.ps1. It is also used briefly for redirected
helper output, which is removed after each helper invocation.

.PARAMETER InstallerPath
Mandatory path to the graphical installer executable. Its package signature
is checked when local payload signing is required.

.PARAMETER DiagnosticLogPath
Mandatory path where an unhandled-error trap attempts to write diagnostic
details before showing an error dialog and exiting with code 1603. A
successful Silent run without an eligible session user writes its notice
about the omitted autostart there.

.PARAMETER PowerShellPath
Specifies the PowerShell executable selected and validated by the native installer.

.PARAMETER Silent
Runs installation without displaying or requiring interactive UI. This mode is
used by the native installer's /silent switch. Autostart is configured only
for an eligible active session user; without one, installation still succeeds.

.EXAMPLE
.\Installer-Gui.ps1 -PackageDirectory 'C:\ProgramData\xucRunTrayPackage' `
    -InstallerPath 'C:\Installers\xucRun-Tray.exe' `
    -DiagnosticLogPath 'C:\ProgramData\xucRunTray-install.log' `
    -PowerShellPath 'C:\Program Files\PowerShell\7\pwsh.exe'

Opens the localized installer, validates the package and installed Core, and
allows an eligible local user to be selected.

.EXAMPLE
.\Installer-Gui.ps1 -PackageDirectory 'C:\ProgramData\xucRunTrayPackage' `
    -InstallerPath 'C:\Installers\xucRun-Tray.exe' `
    -DiagnosticLogPath 'C:\ProgramData\xucRunTray-install.log' `
    -PowerShellPath 'C:\Program Files\PowerShell\7\pwsh.exe' -Silent

Installs unattended and configures autostart for the active interactive
session user if that account is eligible.

.NOTES
Intended for an elevated Windows installer process. The native installer obtains
the user's selection of 64-bit Windows PowerShell 5.1 or a stable 64-bit
PowerShell installation from version 7 onward before starting this interface;
this script validates that selected installation again.
It also requires Windows Forms, CIM/WTS access, a supported installed xucRun, and
the bundled machine installer and signing helper. It may sign payload files
with the existing non-exportable local Core key, create short-lived output
logs in PackageDirectory, and install Tray files, registry data, and a logon
task through Install-xucRunTray.ps1. It does not modify Core or export keys.
Opening the README requires an available desktop shell and internet connection.
Exit code 0 means installation succeeded, 1602 means the user closed or
cancelled the dialog before success, and 1603 means an unhandled validation
or installation error; the error trap makes a best effort to write the
diagnostic log and show the failure.
#>
param(
    [Parameter(Mandatory)][string]$PackageDirectory,
    [Parameter(Mandatory)][string]$InstallerPath,
    [Parameter(Mandatory)][string]$DiagnosticLogPath,
    [Parameter(Mandatory)][string]$PowerShellPath,
    [switch]$Silent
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
$currentPowerShellPath = [IO.Path]::GetFullPath(
    (Get-Process -Id $PID).Path)
$PowerShellPath = [IO.Path]::GetFullPath($PowerShellPath)
if (-not [string]::Equals(
    $currentPowerShellPath, $PowerShellPath,
    [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The installer was not started by the selected PowerShell installation.'
}
trap {
    $details = ($_ | Out-String).Trim()
    try {
        Set-Content -LiteralPath $DiagnosticLogPath -Value $details `
            -Encoding UTF8
    }
    catch {
    }
    if (-not $Silent) {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            [Windows.Forms.MessageBox]::Show(
                $details, 'xucRun Tray Installer', 'OK', 'Error') | Out-Null
        }
        catch {
        }
    }
    exit 1603
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function Assert-PowerShellHostPath {
    param([Parameter(Mandatory)][string]$Path)

    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        if (-not (Test-Path -LiteralPath $current)) {
            throw "PowerShell executable path does not exist: $current"
        }
        $item = Get-Item -LiteralPath $current -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "PowerShell executable paths must not contain reparse points: $current"
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $current) {
            break
        }
        $current = $parent
    }
    Assert-ProtectedPowerShellHostPath -Path $Path
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
        -not $signature.SignerCertificate -or
        $signature.SignerCertificate.Subject -notmatch
            '(^|,\s*)O=Microsoft Corporation(,|$)') {
        throw "PowerShell executable does not have a valid Microsoft signature: $Path"
    }
}

function Assert-ProtectedPowerShellHostPath {
    param([Parameter(Mandatory)][string]$Path)

    $allowedSids = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        [void]$allowedSids.Add($sid)
    }
    $trustedInstallerSid =
        [Security.Principal.NTAccount]::new('NT SERVICE', 'TrustedInstaller').
            Translate([Security.Principal.SecurityIdentifier]).Value
    [void]$allowedSids.Add($trustedInstallerSid)

    $fullPath = [IO.Path]::GetFullPath($Path)
    $hostDirectory = [IO.Path]::GetDirectoryName($fullPath)
    $fileRights =
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
    $directoryRights = $fileRights -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles
    # Delete also covers renaming an ancestor away from under the host.
    $ancestorRights =
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership

    $current = $fullPath
    while ($current) {
        $acl = Get-Acl -LiteralPath $current
        $ownerSid = [Security.Principal.NTAccount]::new($acl.Owner).
            Translate([Security.Principal.SecurityIdentifier]).Value
        if (-not $allowedSids.Contains($ownerSid)) {
            throw "PowerShell installation path has an untrusted owner: $current"
        }
        $dangerousRights = if (
            [string]::Equals($current, $fullPath,
                [StringComparison]::OrdinalIgnoreCase)) {
            $fileRights
        }
        elseif ([string]::Equals($current, $hostDirectory,
            [StringComparison]::OrdinalIgnoreCase)) {
            $directoryRights
        }
        else {
            $ancestorRights
        }
        foreach ($rule in $acl.GetAccessRules(
            $true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -ne
                    [Security.AccessControl.AccessControlType]::Allow -or
                ($rule.PropagationFlags -band
                    [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0 -or
                $allowedSids.Contains($rule.IdentityReference.Value)) {
                continue
            }
            if (($rule.FileSystemRights -band $dangerousRights) -ne 0) {
                throw "PowerShell installation path is writable by an unprivileged identity: $current"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $current) {
            break
        }
        $current = $parent
    }
}

function Get-SupportedPowerShellHosts {
    param([Parameter(Mandatory)][string]$Candidate)

    $probe = @'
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
[pscustomobject]@{
    Edition = $PSVersionTable.PSEdition
    Major = $PSVersionTable.PSVersion.Major
    Minor = $PSVersionTable.PSVersion.Minor
    Patch = if ($PSVersionTable.PSEdition -eq 'Core') {
        $PSVersionTable.PSVersion.Patch
    } else {
        $PSVersionTable.PSVersion.Build
    }
    PreReleaseLabel = [string]$PSVersionTable.PSVersion.PreReleaseLabel
    Is64Bit = [Environment]::Is64BitProcess
    MissingCommands = @($requiredCommands | Where-Object {
        -not (Get-Command $_ -ErrorAction SilentlyContinue)
    })
} | ConvertTo-Json -Compress
'@
    $encodedProbe =
        [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($probe))
    $hosts = @()
    foreach ($candidate in @($Candidate)) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            continue
        }
        Assert-PowerShellHostPath -Path $candidate
        $output = @(& $candidate -NoLogo -NoProfile -NonInteractive `
            -EncodedCommand $encodedProbe 2>$null)
        if ($LASTEXITCODE -ne 0) {
            throw "PowerShell installation validation failed: $candidate"
        }
        $state = ($output -join "`n") | ConvertFrom-Json
        $version = [Version]::new(
            [int]$state.Major, [int]$state.Minor, [int]$state.Patch)
        $supported =
            [bool]$state.Is64Bit -and
            @($state.MissingCommands).Count -eq 0 -and (
                ($state.Edition -eq 'Desktop' -and
                    $version.Major -eq 5 -and $version.Minor -eq 1) -or
                ($state.Edition -eq 'Core' -and
                    $version.Major -ge 7 -and
                    [string]::IsNullOrWhiteSpace($state.PreReleaseLabel)))
        if (-not $supported) {
            continue
        }
        $name = if ($state.Edition -eq 'Desktop') {
            'Windows PowerShell'
        }
        else {
            'PowerShell'
        }
        $hosts += [pscustomobject]@{
            Path = [IO.Path]::GetFullPath($candidate)
            DisplayName = "$name $version - $candidate"
            Edition = [string]$state.Edition
            Version = $version
        }
    }
    if ($hosts.Count -eq 0) {
        throw 'No supported 64-bit Windows PowerShell 5.1 or stable PowerShell installation from version 7 onward available to all users was found.'
    }
    return @($hosts | Sort-Object `
        @{ Expression = { if ($_.Edition -eq 'Desktop') { 0 } else { 1 } } },
        @{ Expression = { $_.Version }; Descending = $true })
}

function Get-InitialInstallerLanguage {
    $sessionUserSid = Get-CurrentSessionUserSid
    if ($sessionUserSid) {
        foreach ($preference in @(
            @{
                SubKey = "$sessionUserSid\Control Panel\Desktop"
                Value = 'PreferredUILanguages'
            },
            @{
                SubKey = "$sessionUserSid\Control Panel\International\User Profile"
                Value = 'Languages'
            }
        )) {
            $key = [Microsoft.Win32.Registry]::Users.OpenSubKey($preference.SubKey)
            if (-not $key) {
                continue
            }
            try {
                $preferredLanguages = @($key.GetValue($preference.Value))
            }
            finally {
                $key.Dispose()
            }
            foreach ($cultureName in $preferredLanguages) {
                if (-not [string]::IsNullOrWhiteSpace($cultureName)) {
                    $culture = [Globalization.CultureInfo]::GetCultureInfo($cultureName)
                    return $(if ($culture.TwoLetterISOLanguageName -eq 'de') {
                        'de'
                    } else {
                        'en'
                    })
                }
            }
        }
    }

    return $(if (
        [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'de') {
        'de'
    } else {
        'en'
    })
}
$texts = @{
    de = @{
        Title = 'xucRun Tray installieren'
        Heading = 'Optionales xucRun Tray-Add-on'
        Description = 'Installiert die zum vorhandenen xucRun-Brokerprotokoll passende Status- und Bedienoberfläche.'
        SettingsTab = 'Einstellungen'
        DetailsTab = 'Ablauf und Deinstallation'
        Language = 'Installationssprache'
        LanguageAutomatic = 'Automatisch'
        LanguageGerman = 'Deutsch'
        LanguageEnglish = 'English'
        PowerShell = 'PowerShell für Installation'
        PowerShellHint = 'Die gewählte PowerShell-Installation wird für Installation, Deinstallation und Autostartwartung gespeichert.'
        Version = 'Paketversion'
        CoreVersion = 'Installierte xucRun-Version: {0} (Brokerprotokoll {1}, kompatibel)'
        CoreCertificate = "Core-Zertifikat für die Tray-Signierung:`r`nName: {0}`r`nGültig seit: {1}   Gültig bis: {2}`r`nFingerabdruck: {3}"
        InstalledTray = "Installierte Tray-Version: {0}`r`nInstalliert/zuletzt aktualisiert: {1}`r`nBei der letzten Installation verwendete PowerShell: {2}"
        RepairNotice = 'Die Installation wird mit den gewählten Einstellungen repariert.'
        UpdateNotice = 'Die Installation wird mit den gewählten Einstellungen aktualisiert.'
        TrayNotInstalled = 'Es wurde keine vorhandene xucRun-Tray-Installation erkannt. xucRun Tray wird mit den gewählten Einstellungen installiert.'
        UnknownInstallTime = 'nicht verfügbar'
        UnknownInstallPowerShell = 'nicht aufgezeichnet'
        User = 'Automatisch starten für'
        CertificateGroup = 'Vertrauen und Codesignierung'
        Install = 'Installieren'
        Cancel = 'Abbrechen'
        SecurityTab = 'Sicherheitshinweise'
        LicenseTab = 'Lizenzbedingungen'
        LicenseIntroduction = 'xucRun Tray ist Open Source und steht unter der Apache License 2.0. Der vollständige Lizenztext und die Urheberhinweise werden unten angezeigt.'
        Acknowledgment = 'Ich stimme den Lizenzbedingungen zu und habe die Sicherheitshinweise verstanden.'
        SecurityNotice = @'
xucRun Tray zeigt Statusinformationen an und ruft vorhandene Verwaltungsfunktionen von xucRun auf. Es erweitert weder die Berechtigungen von xucRun noch ersetzt es dessen Sicherheitsmechanismen. Aus den angezeigten Informationen lässt sich keine Garantie für die Sicherheit des Systems, der Anmeldedaten oder gestarteter Programme ableiten. Für den vollständigen Einsatzbereich, die Schutzmechanismen, Einsatzgrenzen und verbleibenden Risiken gilt das Sicherheitsmodell von xucRun.
'@
        ReadmeLink = 'Anwenderdokumentation auf GitHub öffnen'
        ReadmeUrl = 'https://github.com/HT64/xucRun-Tray/blob/main/README.de.md'
        ReadmeOpenFailed = 'Die README konnte nicht über den Windows-Desktop geöffnet werden. Öffnen Sie diese Adresse in Ihrem Browser:'
        LicenseReadFailed = 'Lizenztext oder Hinweise konnten nicht gelesen werden. Die Installation kann nicht fortgesetzt werden.'
        Ready = 'Bereit.'
        Working = 'Paket, Brokerprotokoll und Signaturen werden geprüft ...'
        Signing = 'Das Tray wird mit dem vorhandenen lokalen xucRun-Zertifikat signiert ...'
        Installing = 'Tray-Dateien und Anmeldeaufgabe werden eingerichtet ...'
        SuccessStarted = 'xucRun Tray wurde erfolgreich installiert und für {0} gestartet.'
        SuccessDeferred = 'xucRun Tray wurde erfolgreich installiert. Es startet für {0} bei der nächsten Anmeldung.'
        SuccessStartFailed = 'xucRun Tray wurde installiert, konnte aber nicht sofort für {0} gestartet werden. Es startet bei der nächsten Anmeldung.'
        CertificateSuccess = "`r`n`r`nDie Tray-Dateien wurden mit dem vorhandenen Core-Zertifikat signiert und installiert.`r`n`r`nName: {0}`r`nGültig seit: {1}`r`nGültig bis: {2}`r`nFingerabdruck: {3}"
        Failure = 'Die Installation ist fehlgeschlagen.'
        NoUsers = 'Es wurde kein auswählbares lokales Benutzerprofil gefunden.'
        CoreMissing = 'Eine unterstützte xucRun-Installation wurde nicht gefunden.'
        CoreProtocolMismatch = 'Dieses Tray-Paket benötigt Brokerprotokoll {0}. Das installierte xucRun {1} stellt Brokerprotokoll {2} bereit.'
        CoreInvalid = 'Die installierte xucRun-Version besitzt keine passende, überprüfbare Signatur und Brokerbindung.'
        SignerMismatch = 'Die ursprünglichen Paketsignaturen stimmen nicht mit dem Installer überein.'
        Details = @'
Das Add-on setzt eine installierte xucRun-Version mit demselben Brokerprotokoll voraus. Vor Anzeige
dieser Oberfläche wurden Protokollversion, Signatur und Brokerbindung geprüft. Tray und xucRun
müssen denselben vertrauenswürdigen Signierer verwenden.

Wenn xucRun bei der Installation mit einem rechnerlokalen Zertifikat neu signiert wurde,
verwendet dieser Installer denselben bereits vorhandenen, nicht exportierbaren privaten Schlüssel
für die drei Tray-Dateien.

Installiert werden xucRunTray.exe, die Tray-Sprach-DLLs, der Tray-Maschineninstaller sowie Lizenz
und NOTICE. xucRun, Broker, gespeicherte Anmeldedaten und Freigaben werden nicht verändert. Die
Deinstallation erfolgt über den separaten Eintrag "xucRun Tray" in den Windows-Einstellungen.

Die ausgewählte PowerShell-Installation wird für Installation, Deinstallation und
Autostartwartung gespeichert und muss dafür verfügbar bleiben. Eine Aktualisierung derselben
PowerShell am unveränderten Installationsort erfordert normalerweise keine Anpassung. Bevor die
gespeicherte PowerShell entfernt oder an einen anderen Installationsort verschoben wird, werden
bei Bedarf zuerst der passende Core-Installer und danach dieser Tray-Installer erneut ausgeführt,
um eine andere verfügbare PowerShell auszuwählen. Wurde sie bereits entfernt oder verschoben,
reparieren erneute Installerläufe in derselben Reihenfolge die Wartungseinträge.

Für jeden zusätzlichen lokalen Benutzer kann der Installer erneut ausgeführt und das betreffende
Konto ausgewählt werden. Bereits eingerichtete Benutzeraufgaben bleiben erhalten. Ist der neu
ausgewählte Benutzer angemeldet, startet sein Tray sofort; andernfalls bei seiner nächsten
Windows-Anmeldung. Für den Dateiaustausch kurzzeitig beendete Tray-Instanzen anderer Benutzer
werden anschließend wieder gestartet. Die Deinstallation entfernt die Aufgaben aller
eingerichteten Benutzer und bestätigt sichtbar, dass Core, Zertifikat, Anmeldedaten und Freigaben
unverändert geblieben sind.
'@
    }
    en = @{
        Title = 'Install xucRun Tray'
        Heading = 'Optional xucRun Tray add-on'
        Description = 'Installs the status and control interface matching the existing xucRun broker protocol.'
        SettingsTab = 'Settings'
        DetailsTab = 'Process and uninstallation'
        Language = 'Installer language'
        LanguageAutomatic = 'Automatic'
        LanguageGerman = 'Deutsch'
        LanguageEnglish = 'English'
        PowerShell = 'PowerShell for installation'
        PowerShellHint = 'The selected PowerShell installation is recorded for installation, uninstallation, and autostart maintenance.'
        Version = 'Package version'
        CoreVersion = 'Installed xucRun version: {0} (broker protocol {1}, compatible)'
        CoreCertificate = "Core certificate used for Tray signing:`r`nName: {0}`r`nValid from: {1}   Valid until: {2}`r`nThumbprint: {3}"
        InstalledTray = "Installed Tray version: {0}`r`nInstalled/last updated: {1}`r`nPowerShell used for the last installation: {2}"
        RepairNotice = 'The installation will be repaired with the selected settings.'
        UpdateNotice = 'The installation will be updated with the selected settings.'
        TrayNotInstalled = 'No existing xucRun Tray installation was detected. xucRun Tray will be installed with the selected settings.'
        UnknownInstallTime = 'not available'
        UnknownInstallPowerShell = 'not recorded'
        User = 'Start automatically for'
        CertificateGroup = 'Trust and code signing'
        Install = 'Install'
        Cancel = 'Cancel'
        SecurityTab = 'Security information'
        LicenseTab = 'License terms'
        LicenseIntroduction = 'xucRun Tray is open source and is licensed under the Apache License 2.0. The complete license text and attribution notices are shown below.'
        Acknowledgment = 'I agree to the license terms and understand the security information.'
        SecurityNotice = @'
xucRun Tray displays status information and invokes existing xucRun management functions. It neither extends xucRun's permissions nor replaces its security mechanisms. The displayed information does not guarantee the security of the system, credentials, or launched programs. For the complete intended use, safeguards, operating limits, and remaining risks, follow the xucRun security model.
'@
        ReadmeLink = 'Open user documentation on GitHub'
        ReadmeUrl = 'https://github.com/HT64/xucRun-Tray/blob/main/README.md'
        ReadmeOpenFailed = 'The README could not be opened through the Windows desktop. Open this address in your browser:'
        LicenseReadFailed = 'The license text or notices could not be read. Installation cannot continue.'
        Ready = 'Ready.'
        Working = 'Validating package, broker protocol, and signatures ...'
        Signing = 'Signing Tray with the existing local xucRun certificate ...'
        Installing = 'Installing Tray files and logon task ...'
        SuccessStarted = 'xucRun Tray was installed successfully and started for {0}.'
        SuccessDeferred = 'xucRun Tray was installed successfully. It will start for {0} at the next logon.'
        SuccessStartFailed = 'xucRun Tray was installed but could not be started immediately for {0}. It will start at the next logon.'
        CertificateSuccess = "`r`n`r`nThe Tray files were signed and installed with the existing Core certificate.`r`n`r`nName: {0}`r`nValid from: {1}`r`nValid until: {2}`r`nThumbprint: {3}"
        Failure = 'Installation failed.'
        NoUsers = 'No selectable local user profile was found.'
        CoreMissing = 'A supported xucRun installation was not found.'
        CoreProtocolMismatch = 'This Tray package requires broker protocol {0}. Installed xucRun {1} provides broker protocol {2}.'
        CoreInvalid = 'The installed xucRun version does not have a matching, verifiable signature and broker binding.'
        SignerMismatch = 'The original package signatures do not match the installer.'
        Details = @'
The add-on requires an installed xucRun with the same broker protocol. Its protocol version,
signature, and broker binding were validated before this interface was shown. Tray and xucRun
must use the same trusted signer.

If xucRun was re-signed with a machine-local certificate during installation, this installer uses
the same existing non-exportable private key for the three Tray files.

The installer installs xucRunTray.exe, the Tray language DLLs, the Tray machine installer, and
LICENSE and NOTICE. xucRun, the broker, stored credentials and approvals are not changed. Remove
the add-on through the separate "xucRun Tray" entry in Windows Settings.

The selected PowerShell installation is recorded for installation, uninstallation, and autostart
maintenance and must remain available for those operations. Updating the same PowerShell at its
unchanged installation location normally requires no action. Before removing the recorded
PowerShell installation or moving it to another location, run the matching Core installer first
when necessary and then run this Tray installer again to select another available PowerShell
installation. If it was already removed or moved, rerunning the installers in the same order
repairs the maintenance entries.

Run the installer again for each additional local user and select that account. Tasks already
configured for other users remain in place. If the newly selected user is signed in, their Tray
starts immediately; otherwise, it starts at their next Windows sign-in. Tray instances for other
users that were stopped briefly while replacing files are restarted afterwards. Uninstalling
removes the tasks for all configured users and visibly confirms that Core, the certificate,
credentials, and approvals remain unchanged.
'@
    }
}

function Get-Signer {
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$AllowUntrusted
    )
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    $allowed = if ($AllowUntrusted) {
        @('Valid', 'NotTrusted')
    } else {
        @('Valid')
    }
    if (-not $signature.SignerCertificate -or
        $signature.Status.ToString() -notin $allowed) {
        throw "Signature validation failed: $Path ($($signature.Status))"
    }
    return $signature.SignerCertificate
}

function Test-PackageSignature {
    param([Parameter(Mandatory)]$Signature)

    if (-not $Signature.SignerCertificate) {
        return $false
    }
    if ($Signature.Status.ToString() -in @('Valid', 'NotTrusted')) {
        return $true
    }
    if ($Signature.Status -ne [Management.Automation.SignatureStatus]::UnknownError -or
        $Signature.SignerCertificate.Subject -ne
        $Signature.SignerCertificate.Issuer) {
        return $false
    }

    $chain = [Security.Cryptography.X509Certificates.X509Chain]::new()
    try {
        $chain.ChainPolicy.ApplicationPolicy.Add(
            [Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))
        $chain.ChainPolicy.RevocationMode =
            [Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
        $chain.ChainPolicy.VerificationFlags =
            [Security.Cryptography.X509Certificates.X509VerificationFlags]::
                AllowUnknownCertificateAuthority
        return $chain.Build($Signature.SignerCertificate) -and
            $chain.ChainElements.Count -eq 1 -and
            @($chain.ChainStatus | Where-Object {
                $_.Status -ne
                [Security.Cryptography.X509Certificates.X509ChainStatusFlags]::
                    UntrustedRoot
            }).Count -eq 0
    }
    finally {
        $chain.Dispose()
    }
}

function Get-PackageSignature {
    param([Parameter(Mandatory)][string]$Path)

    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -eq [Management.Automation.SignatureStatus]::NotSigned -and
        -not $signature.SignerCertificate) {
        return $signature
    }
    if (Test-PackageSignature -Signature $signature) {
        return $signature
    }
    throw "Signature validation failed: $Path ($($signature.Status))"
}

function Get-SelectableUsers {
    $profiles = @{}
    Get-CimInstance -ClassName Win32_UserProfile |
        Where-Object { -not $_.Special -and $_.LocalPath } |
        ForEach-Object { $profiles[$_.SID] = $_.LocalPath }
    return @(Get-CimInstance -ClassName Win32_UserAccount `
        -Filter 'LocalAccount=True AND Disabled=False' |
        Where-Object { $profiles.ContainsKey($_.SID) } |
        ForEach-Object {
            [pscustomobject]@{
                DisplayName = "$($_.Domain)\$($_.Name)"
                Sid = $_.SID
            }
        } | Sort-Object DisplayName)
}

function Get-WtsSessionValue {
    param(
        [Parameter(Mandatory)][int]$SessionId,
        [Parameter(Mandatory)][int]$InformationClass
    )

    if (-not ('Native.WtsSession' -as [type])) {
        Add-Type -Namespace Native -Name WtsSession -MemberDefinition @'
[DllImport("Wtsapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool WTSQuerySessionInformation(
    IntPtr server, int sessionId, int informationClass,
    out IntPtr buffer, out int bytesReturned);

[DllImport("Wtsapi32.dll")]
public static extern void WTSFreeMemory(IntPtr buffer);
'@
    }

    $buffer = [IntPtr]::Zero
    $bytesReturned = 0
    if (-not [Native.WtsSession]::WTSQuerySessionInformation(
        [IntPtr]::Zero, $SessionId, $InformationClass,
        [ref]$buffer, [ref]$bytesReturned)) {
        $errorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw [ComponentModel.Win32Exception]::new(
            $errorCode, 'The interactive Windows session could not be queried.')
    }
    try {
        if ($buffer -eq [IntPtr]::Zero -or $bytesReturned -le 2) {
            return ''
        }
        return [Runtime.InteropServices.Marshal]::PtrToStringUni($buffer)
    }
    finally {
        if ($buffer -ne [IntPtr]::Zero) {
            [Native.WtsSession]::WTSFreeMemory($buffer)
        }
    }
}

function Get-CurrentSessionUserSid {
    $sessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $userName = Get-WtsSessionValue -SessionId $sessionId -InformationClass 5
    if ([string]::IsNullOrWhiteSpace($userName)) {
        return $null
    }
    $domainName = Get-WtsSessionValue -SessionId $sessionId -InformationClass 7
    $accountName = if ([string]::IsNullOrWhiteSpace($domainName)) {
        $userName
    }
    else {
        "$domainName\$userName"
    }
    return [Security.Principal.NTAccount]::new($accountName).Translate(
        [Security.Principal.SecurityIdentifier]).Value
}

function Set-SelectedInstallerLanguage {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('auto', 'de', 'en')]
        [string]$SelectedLanguage
    )

    $script:selectedInstallerLanguage = $SelectedLanguage
    $script:language = if ($SelectedLanguage -eq 'auto') {
        $script:initialInstallerLanguage
    }
    else {
        $SelectedLanguage
    }
}

$script:initialInstallerLanguage = Get-InitialInstallerLanguage
Set-SelectedInstallerLanguage -SelectedLanguage 'auto'
$script:installInProgress = $false
$script:t = $texts[$script:language]

try {
    $licenseText = [IO.File]::ReadAllText(
        (Join-Path $PackageDirectory 'LICENSE'), [Text.Encoding]::UTF8)
    $noticeText = [IO.File]::ReadAllText(
        (Join-Path $PackageDirectory 'NOTICE'), [Text.Encoding]::UTF8)
}
catch {
    throw "$($t.LicenseReadFailed)`r`n`r`n$($_.Exception.Message)"
}

function Read-ChildProcessOutput {
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return ''
    }
    # A hidden child console writes redirected text in the system OEM code page,
    # and PowerShell 7 adds ANSI color sequences to its error output.
    $encoding = try {
        [Text.Encoding]::GetEncoding([int](Get-ItemProperty -LiteralPath `
            'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').OEMCP)
    }
    catch {
        [Console]::OutputEncoding
    }
    $text = $encoding.GetString([IO.File]::ReadAllBytes($Path))
    return [regex]::Replace($text, "$([char]27)\[[0-?]*[ -/]*[@-~]", '')
}

function Invoke-HiddenPowerShell {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $powershell = $PowerShellPath
    $id = [Guid]::NewGuid().ToString('N')
    $stdout = Join-Path $PackageDirectory "$id.stdout.log"
    $stderr = Join-Path $PackageDirectory "$id.stderr.log"
    try {
        $process = Start-Process -FilePath $powershell -ArgumentList $Arguments `
            -WindowStyle Hidden -RedirectStandardOutput $stdout `
            -RedirectStandardError $stderr -Wait -PassThru
        $details = @(
            Read-ChildProcessOutput -Path $stderr
            Read-ChildProcessOutput -Path $stdout
        ) -join "`r`n"
        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            Details = $details.Trim()
        }
    }
    finally {
        Remove-Item -LiteralPath $stdout, $stderr -Force `
            -ErrorAction SilentlyContinue
    }
}

function Invoke-TrayInstallation {
    # Without a user, the Tray is installed without configuring autostart.
    param($User)

    $coreSigner = $coreState.Signer
    $payloadPaths = @($manifest.files | ForEach-Object {
        Join-Path $PackageDirectory ($_.path -replace '/', '\')
    })
    $payloadSignatures = @($payloadPaths | ForEach-Object {
        Get-PackageSignature -Path $_
    })
    $requiresLocalSigning = @($payloadSignatures | Where-Object {
        -not $_.SignerCertificate -or
        $_.SignerCertificate.Thumbprint -ne $coreSigner.Thumbprint
    }).Count -ne 0
    if ($requiresLocalSigning) {
        $installerSignature = Get-PackageSignature -Path $InstallerPath
        $unsignedPayload = @($payloadSignatures | Where-Object {
            $_.Status -eq [Management.Automation.SignatureStatus]::NotSigned
        }).Count -eq $payloadSignatures.Count
        $publisherPayload = $installerSignature.SignerCertificate -and
            @($payloadSignatures | Where-Object {
                -not $_.SignerCertificate -or
                $_.SignerCertificate.Thumbprint -ne
                    $installerSignature.SignerCertificate.Thumbprint
            }).Count -eq 0
        if (-not $unsignedPayload -and -not $publisherPayload) {
            throw $t.SignerMismatch
        }
        $signResult = Invoke-HiddenPowerShell -Arguments @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            ('"' + (Join-Path $PackageDirectory `
                'Sign-xucRunTrayPackage.ps1') + '"'),
            '-PackageDirectory', ('"' + $PackageDirectory + '"')
        )
        if ($signResult.ExitCode -ne 0) {
            throw "Local Tray signing failed.`r`n$($signResult.Details)"
        }
        foreach ($payloadPath in $payloadPaths) {
            $payloadSigner = Get-Signer -Path $payloadPath
            if ($payloadSigner.Thumbprint -ne $coreSigner.Thumbprint) {
                throw $t.SignerMismatch
            }
        }
    }

    $installArguments = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        ('"' + (Join-Path $PackageDirectory 'Install-xucRunTray.ps1') + '"'),
        '-PackageDirectory', ('"' + $PackageDirectory + '"')
    )
    if ($User) {
        $installArguments += '-UserSid', ('"' + $User.Sid + '"')
    }
    $installResult = Invoke-HiddenPowerShell -Arguments $installArguments
    if ($installResult.ExitCode -ne 0) {
        throw "Tray installation failed.`r`n$($installResult.Details)"
    }
    $startDisposition = if ($installResult.Details -match
        '(?m)^XUCRUN_TRAY_START_DISPOSITION=(Started|Deferred|Failed|NotConfigured)\s*$') {
        $Matches[1]
    }
    else {
        'Failed'
    }
    return [pscustomobject]@{
        User = $User
        StartDisposition = $startDisposition
        Details = $installResult.Details
    }
}

function Assert-ManifestHashes {
    param([Parameter(Mandatory)]$Manifest)
    foreach ($file in @($Manifest.files) + @($Manifest.legalFiles)) {
        $path = Join-Path $PackageDirectory ($file.path -replace '/', '\')
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or
            (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne
            $file.sha256) {
            throw "Package hash validation failed: $($file.path)"
        }
    }
}

function Get-InstalledTrayState {
    $uninstallPath =
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\xucRun Tray'
    if (-not (Test-Path -LiteralPath $uninstallPath)) {
        return $null
    }

    $key = Get-Item -LiteralPath $uninstallPath
    $version = [string]$key.GetValue('DisplayVersion', '')
    if ([string]::IsNullOrWhiteSpace($version)) {
        return $null
    }

    # Pre-0.9.1.11 entries can lack some or all metadata read below.
    $installedAt = [DateTimeOffset]::MinValue
    $timestamp = [string]$key.GetValue('InstallTimestampUtc', '')
    if (-not [DateTimeOffset]::TryParse(
        $timestamp,
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::RoundtripKind,
        [ref]$installedAt)) {
        $installLocation = [string]$key.GetValue('InstallLocation', '')
        $trayPath = if (
            [string]::IsNullOrWhiteSpace($installLocation)) {
            $null
        } else {
            Join-Path $installLocation 'xucRunTray.exe'
        }
        $installedAt = if (
            -not [string]::IsNullOrWhiteSpace($trayPath) -and
            (Test-Path -LiteralPath $trayPath -PathType Leaf)) {
            [DateTimeOffset](Get-Item -LiteralPath $trayPath).CreationTime
        } else {
            $null
        }
    }

    $powerShellDisplayName = [string]$key.GetValue(
        'PowerShellHostDisplayName', '')
    if ([string]::IsNullOrWhiteSpace($powerShellDisplayName)) {
        $powerShellPath = [string]$key.GetValue('PowerShellHostPath', '')
        if (-not [string]::IsNullOrWhiteSpace($powerShellPath) -and
            (Test-Path -LiteralPath $powerShellPath -PathType Leaf)) {
            $executableName = [IO.Path]::GetFileName($powerShellPath)
            if ($executableName -eq 'powershell.exe') {
                $powerShellDisplayName = 'Windows PowerShell 5.1'
            }
            elseif ($executableName -eq 'pwsh.exe') {
                $productVersion = (Get-Item -LiteralPath $powerShellPath).
                    VersionInfo.ProductVersion
                if ($productVersion -match '^\d+\.\d+(?:\.\d+){0,2}') {
                    $powerShellDisplayName = "PowerShell $($Matches[0])"
                }
            }
        }
    }

    return [pscustomobject]@{
        Version = $version
        InstalledAt = $installedAt
        PowerShellDisplayName = $powerShellDisplayName
    }
}

function Get-CompatibleCoreState {
    param(
        [Parameter(Mandatory)][string]$CorePath,
        [Parameter(Mandatory)]$Manifest
    )

    if (-not (Test-Path -LiteralPath $CorePath -PathType Leaf)) {
        throw $t.CoreMissing
    }
    $version = (Get-Item -LiteralPath $CorePath).VersionInfo.ProductVersion
    $brokerPath = Join-Path ([IO.Path]::GetDirectoryName($CorePath)) 'xucRunBroker.exe'

    try {
        $signer = Get-Signer -Path $CorePath
        $parametersPath =
            'HKLM:\SYSTEM\CurrentControlSet\Services\xucRunBroker\Parameters'
        if (-not (Test-Path -LiteralPath $parametersPath)) {
            throw $t.CoreInvalid
        }
        $parameters = Get-Item -LiteralPath $parametersPath
        $registeredPath = [string]$parameters.GetValue(
            'SensitiveClientImagePath', '')
        $registeredSigner = $parameters.GetValue(
            'SensitiveClientSignerSha256', $null)
        $sha256 = [Security.Cryptography.SHA256]::Create()
        try {
            $actualSigner = $sha256.ComputeHash($signer.RawData)
        }
        finally {
            $sha256.Dispose()
        }
        if (-not [string]::Equals(
            [IO.Path]::GetFullPath($registeredPath),
            [IO.Path]::GetFullPath($CorePath),
            [StringComparison]::OrdinalIgnoreCase) -or
            $registeredSigner -isnot [byte[]] -or
            [Convert]::ToBase64String($registeredSigner) -ne
            [Convert]::ToBase64String($actualSigner)) {
            throw $t.CoreInvalid
        }
        $brokerSigner = Get-Signer -Path $brokerPath
        if ($brokerSigner.Thumbprint -ne $signer.Thumbprint) {
            throw $t.CoreInvalid
        }
        $output = @(& $brokerPath /version 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw $t.CoreInvalid
        }
        $protocolText = ($output -join "`n").Trim()
        if ($protocolText -notmatch '^xucRunBroker protocol ([1-9]\d*)$') {
            throw $t.CoreInvalid
        }
        [uint32]$protocolVersion = 0
        if (-not [uint32]::TryParse(
                $Matches[1], [ref]$protocolVersion) -or
            $protocolVersion -ne [uint32]$Manifest.protocolVersion) {
            throw ($t.CoreProtocolMismatch -f
                $Manifest.protocolVersion, $version, $protocolVersion)
        }
    }
    catch {
        if ($_.Exception.Message -eq $t.CoreInvalid) {
            throw
        }
        throw $t.CoreInvalid
    }

    return [pscustomobject]@{
        Version = $version
        ProtocolVersion = $protocolVersion
        Signer = $signer
    }
}

$manifest = Get-Content -LiteralPath (
    Join-Path $PackageDirectory 'TrayPackage.json') -Raw | ConvertFrom-Json
$powerShellHosts = @(Get-SupportedPowerShellHosts -Candidate $PowerShellPath)
$selectedPowerShell = $powerShellHosts[0]
$programFiles = [Environment]::GetFolderPath(
    [Environment+SpecialFolder]::ProgramFiles)
$installedCore = Join-Path $programFiles 'xucRun\xucRun.exe'
$installedApproval = Join-Path $programFiles 'xucRun\xucRunApproval.exe'
try {
    [uint32]$manifestProtocolVersion = 0
    if ($manifest.schemaVersion -ne 3 -or
        $manifest.component -ne 'xucRun-Tray' -or
        -not [uint32]::TryParse(
            [string]$manifest.protocolVersion, [ref]$manifestProtocolVersion) -or
        $manifestProtocolVersion -eq 0 -or
        $manifest.signingPolicy -ne 'same-as-installed-core') {
        throw $t.CoreInvalid
    }
    $manifest.protocolVersion = $manifestProtocolVersion
    Assert-ManifestHashes -Manifest $manifest
    $coreState = Get-CompatibleCoreState -CorePath $installedCore `
        -Manifest $manifest
    $approvalSigner = Get-Signer -Path $installedApproval
    if ($approvalSigner.Thumbprint -ne $coreState.Signer.Thumbprint) {
        throw $t.CoreInvalid
    }
}
catch {
    if ($Silent) {
        throw
    }
    else {
        [Windows.Forms.MessageBox]::Show(
            $_.Exception.Message, $t.Title, 'OK', 'Error') |
            Out-Null
        exit 1603
    }
}
$users = @(Get-SelectableUsers)
if ($users.Count -eq 0 -and -not $Silent) {
    [Windows.Forms.MessageBox]::Show($t.NoUsers, $t.Title, 'OK', 'Error') |
        Out-Null
    exit 1603
}
$installedTrayState = Get-InstalledTrayState
$certificateName = $coreState.Signer.GetNameInfo(
    [Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)

if ($Silent) {
    # Only the session user may receive autostart; no other account is chosen.
    $currentSessionUserSid = Get-CurrentSessionUserSid
    $selectedUser = @($users | Where-Object {
        $_.Sid -eq $currentSessionUserSid
    })
    $result = if ($selectedUser.Count -eq 1) {
        Invoke-TrayInstallation -User $selectedUser[0]
    }
    else {
        Invoke-TrayInstallation
    }
    if (-not [string]::IsNullOrWhiteSpace($result.Details)) {
        Write-Output $result.Details
    }
    if ($selectedUser.Count -ne 1) {
        try {
            Set-Content -LiteralPath $DiagnosticLogPath -Encoding UTF8 -Value (
                'xucRun Tray was installed without configuring autostart because ' +
                'the active Windows session has no eligible local user. Autostart ' +
                'can be enabled later from the Tray menu or with ' +
                '"xucRunTray.exe /enable-autostart".')
        }
        catch {
        }
    }
    exit 0
}

function Get-SelectedCulture {
    return [Globalization.CultureInfo]::GetCultureInfo(
        $(if ($script:language -eq 'de') { 'de-DE' } else { 'en-US' }))
}

function Get-CertificateArguments {
    $culture = Get-SelectedCulture
    return @(
        $certificateName,
        $coreState.Signer.NotBefore.ToString('g', $culture),
        $coreState.Signer.NotAfter.ToString('g', $culture),
        $coreState.Signer.Thumbprint)
}

function Get-InstalledTrayText {
    if (-not $installedTrayState) {
        return $t.TrayNotInstalled
    }
    $installedAtText = if ($installedTrayState.InstalledAt) {
        $installedTrayState.InstalledAt.ToLocalTime().ToString(
            'g', (Get-SelectedCulture))
    } else {
        $t.UnknownInstallTime
    }
    $powerShellDisplayName =
        $installedTrayState.PowerShellDisplayName
    if ([string]::IsNullOrWhiteSpace($powerShellDisplayName)) {
        $powerShellDisplayName = $t.UnknownInstallPowerShell
    }
    $installedVersion = $null
    $notice = if ([Version]::TryParse(
            [string]$installedTrayState.Version, [ref]$installedVersion) -and
        $installedVersion -eq [Version]$manifest.productVersion) {
        $t.RepairNotice
    }
    else {
        $t.UpdateNotice
    }
    return ($t.InstalledTray -f $installedTrayState.Version, $installedAtText,
        $powerShellDisplayName) + "`r`n" + $notice
}

$script:certificateArguments = Get-CertificateArguments

$windowIcon = [Drawing.Icon]::ExtractAssociatedIcon($installedApproval)
if (-not $windowIcon) {
    throw "The xucRun approval icon could not be loaded: $installedApproval"
}
$logoIcon = [Drawing.Icon]::ExtractAssociatedIcon($InstallerPath)
if (-not $logoIcon) {
    $windowIcon.Dispose()
    throw "The xucRun application icon could not be loaded: $InstallerPath"
}
$form = [Windows.Forms.Form]::new()
$form.ClientSize = [Drawing.Size]::new(620, 545)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.Icon = $windowIcon

$logo = [Windows.Forms.PictureBox]::new()
$logo.Image = $logoIcon.ToBitmap()
$logo.Location = [Drawing.Point]::new(542, 18)
$logo.Size = [Drawing.Size]::new(48, 48)
$logo.SizeMode = 'Zoom'
$form.Controls.Add($logo)

$heading = [Windows.Forms.Label]::new()
$heading.Font = [Drawing.Font]::new('Segoe UI', 17, [Drawing.FontStyle]::Bold)
$heading.Location = [Drawing.Point]::new(28, 20)
$heading.Size = [Drawing.Size]::new(500, 38)
$form.Controls.Add($heading)

$description = [Windows.Forms.Label]::new()
$description.AutoSize = $true
$description.Location = [Drawing.Point]::new(30, 62)
$description.MaximumSize = [Drawing.Size]::new(490, 0)
$form.Controls.Add($description)

$tabs = [Windows.Forms.TabControl]::new()
$tabs.Location = [Drawing.Point]::new(28, 100)
$tabs.Size = [Drawing.Size]::new(562, 315)
$form.Controls.Add($tabs)
$settingsTab = [Windows.Forms.TabPage]::new()
$detailsTab = [Windows.Forms.TabPage]::new()
$securityTab = [Windows.Forms.TabPage]::new()
$licenseTab = [Windows.Forms.TabPage]::new()
$tabs.TabPages.AddRange(@($settingsTab, $detailsTab, $securityTab, $licenseTab))

$languageLabel = [Windows.Forms.Label]::new()
$languageLabel.Location = [Drawing.Point]::new(14, 18)
$languageLabel.Size = [Drawing.Size]::new(180, 24)
$settingsTab.Controls.Add($languageLabel)
$languageCombo = [Windows.Forms.ComboBox]::new()
$languageCombo.DropDownStyle = 'DropDownList'
$languageCombo.Location = [Drawing.Point]::new(210, 15)
$languageCombo.Size = [Drawing.Size]::new(326, 24)
[void]$languageCombo.Items.Add($t.LanguageAutomatic)
[void]$languageCombo.Items.Add($t.LanguageGerman)
[void]$languageCombo.Items.Add($t.LanguageEnglish)
$languageCombo.SelectedIndex = 0
$settingsTab.Controls.Add($languageCombo)

$powerShellLabel = [Windows.Forms.Label]::new()
$powerShellLabel.Size = [Drawing.Size]::new(180, 24)
$settingsTab.Controls.Add($powerShellLabel)
$powerShellValue = [Windows.Forms.Label]::new()
$powerShellValue.AutoEllipsis = $true
$powerShellValue.Size = [Drawing.Size]::new(326, 36)
$powerShellValue.Text = $selectedPowerShell.DisplayName
$settingsTab.Controls.Add($powerShellValue)
$powerShellHint = [Windows.Forms.Label]::new()
$powerShellHint.AutoSize = $true
$powerShellHint.MaximumSize = [Drawing.Size]::new(522, 0)
$settingsTab.Controls.Add($powerShellHint)

$userLabel = [Windows.Forms.Label]::new()
$userLabel.Location = [Drawing.Point]::new(14, 50)
$userLabel.Size = [Drawing.Size]::new(180, 24)
$settingsTab.Controls.Add($userLabel)
$userBox = [Windows.Forms.ComboBox]::new()
$userBox.DropDownStyle = 'DropDownList'
$userBox.DisplayMember = 'DisplayName'
$userBox.Location = [Drawing.Point]::new(210, 47)
$userBox.Size = [Drawing.Size]::new(326, 24)
[void]$userBox.Items.AddRange($users)
$preferredUserSid = Get-CurrentSessionUserSid
$preferredUserIndex = -1
if ($preferredUserSid) {
    for ($index = 0; $index -lt $users.Count; $index++) {
        if ($users[$index].Sid -eq $preferredUserSid) {
            $preferredUserIndex = $index
            break
        }
    }
}
if ($preferredUserIndex -lt 0) {
    $processUserSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    for ($index = 0; $index -lt $users.Count; $index++) {
        if ($users[$index].Sid -eq $processUserSid) {
            $preferredUserIndex = $index
            break
        }
    }
}
$userBox.SelectedIndex = if ($preferredUserIndex -ge 0) {
    $preferredUserIndex
}
else {
    0
}
$settingsTab.Controls.Add($userBox)

$version = [Windows.Forms.Label]::new()
$version.AutoSize = $true
$version.Location = [Drawing.Point]::new(14, 82)
$version.MaximumSize = [Drawing.Size]::new(522, 0)
$settingsTab.Controls.Add($version)
$coreVersion = [Windows.Forms.Label]::new()
$coreVersion.AutoSize = $true
$coreVersion.Location = [Drawing.Point]::new(14, 105)
$coreVersion.MaximumSize = [Drawing.Size]::new(522, 0)
$settingsTab.Controls.Add($coreVersion)

$certificateGroup = [Windows.Forms.GroupBox]::new()
$certificateGroup.Location = [Drawing.Point]::new(14, 130)
$certificateGroup.Size = [Drawing.Size]::new(522, 100)
$settingsTab.Controls.Add($certificateGroup)
$coreCertificate = [Windows.Forms.Label]::new()
$coreCertificate.AutoSize = $true
$coreCertificate.Location = [Drawing.Point]::new(18, 24)
$coreCertificate.MaximumSize = [Drawing.Size]::new(486, 0)
$certificateGroup.Controls.Add($coreCertificate)

$installedTray = [Windows.Forms.Label]::new()
$installedTray.AutoSize = $true
$installedTray.Location = [Drawing.Point]::new(14, 240)
$installedTray.MaximumSize = [Drawing.Size]::new(522, 0)
$settingsTab.Controls.Add($installedTray)

$details = [Windows.Forms.TextBox]::new()
$details.Location = [Drawing.Point]::new(10, 12)
$details.Size = [Drawing.Size]::new(534, 244)
$details.Multiline = $true
$details.ReadOnly = $true
$details.ScrollBars = 'Vertical'
$details.BackColor = [Drawing.SystemColors]::Window
$detailsTab.Controls.Add($details)

$securityDetails = [Windows.Forms.TextBox]::new()
$securityDetails.Location = [Drawing.Point]::new(10, 12)
$securityDetails.Size = [Drawing.Size]::new(522, 190)
$securityDetails.Multiline = $true
$securityDetails.ReadOnly = $true
$securityDetails.ScrollBars = 'Vertical'
$securityDetails.BackColor = [Drawing.SystemColors]::Window
$securityTab.Controls.Add($securityDetails)
$readmeLink = [Windows.Forms.LinkLabel]::new()
$readmeLink.AutoSize = $true
$readmeLink.Location = [Drawing.Point]::new(10, 100)
$securityTab.Controls.Add($readmeLink)

$licenseIntroduction = [Windows.Forms.Label]::new()
$licenseIntroduction.AutoSize = $true
$licenseIntroduction.Location = [Drawing.Point]::new(10, 12)
$licenseIntroduction.MaximumSize = [Drawing.Size]::new(522, 0)
$licenseTab.Controls.Add($licenseIntroduction)
$licenseDetails = [Windows.Forms.TextBox]::new()
$licenseDetails.Location = [Drawing.Point]::new(10, 12)
$licenseDetails.Size = [Drawing.Size]::new(522, 244)
$licenseDetails.Multiline = $true
$licenseDetails.ReadOnly = $true
$licenseDetails.ScrollBars = 'Vertical'
$licenseDetails.BackColor = [Drawing.SystemColors]::Window
$licenseDetails.Text = (($licenseText + "`n`nNOTICE`n`n" + $noticeText) `
    -replace "`r?`n", "`r`n")
$licenseTab.Controls.Add($licenseDetails)

$acknowledgment = [Windows.Forms.CheckBox]::new()
$acknowledgment.AutoSize = $true
$acknowledgment.Location = [Drawing.Point]::new(28, 420)
$acknowledgment.MaximumSize = [Drawing.Size]::new(562, 0)
$acknowledgment.Checked = $false
$form.Controls.Add($acknowledgment)

$status = [Windows.Forms.Label]::new()
$status.Location = [Drawing.Point]::new(28, 432)
$status.Size = [Drawing.Size]::new(562, 18)
$form.Controls.Add($status)
$progress = [Windows.Forms.ProgressBar]::new()
$progress.Location = [Drawing.Point]::new(28, 454)
$progress.Size = [Drawing.Size]::new(562, 18)
$progress.Style = 'Marquee'
$progress.Visible = $false
$form.Controls.Add($progress)
$installButton = [Windows.Forms.Button]::new()
$installButton.Location = [Drawing.Point]::new(378, 495)
$installButton.Size = [Drawing.Size]::new(102, 34)
$installButton.Enabled = $false
$form.AcceptButton = $installButton
$form.Controls.Add($installButton)
$cancelButton = [Windows.Forms.Button]::new()
$cancelButton.Location = [Drawing.Point]::new(488, 495)
$cancelButton.Size = [Drawing.Size]::new(102, 34)
$cancelButton.DialogResult = 'Cancel'
$form.CancelButton = $cancelButton
$form.Controls.Add($cancelButton)

function Update-InstallerLayout {
    $tabs.Top = [Math]::Max(100, $description.Bottom + 8)
    $powerShellLabel.Location =
        [Drawing.Point]::new(14, $languageCombo.Bottom + 8)
    $powerShellValue.Location =
        [Drawing.Point]::new(210, $powerShellLabel.Top - 3)
    $powerShellHint.Location = [Drawing.Point]::new(
        14, [Math]::Max($powerShellLabel.Bottom, $powerShellValue.Bottom) + 6)
    $userLabel.Top = $powerShellHint.Bottom + 8
    $userBox.Top = $userLabel.Top - 3
    $version.Top = [Math]::Max($userBox.Bottom, $userLabel.Bottom) + 8
    $coreVersion.Top = $version.Bottom + 8
    $certificateGroup.Top = $coreVersion.Bottom + 10
    $certificateGroup.Height = $coreCertificate.Bottom + 12
    $installedTray.Top = $certificateGroup.Bottom + 10
    $tabs.Height = [Math]::Max(315, $installedTray.Bottom + 38)
    $details.Height = $tabs.Height - 56
    $securityDetails.Height = $tabs.Height - 85
    $readmeLink.Top = $securityDetails.Bottom + 8
    $licenseDetails.Top = $licenseIntroduction.Bottom + 10
    $licenseDetails.Height = $tabs.Height - $licenseDetails.Top - 44
    $acknowledgment.Top = $tabs.Bottom + 12
    $status.Top = $acknowledgment.Bottom + 12
    $progress.Top = $status.Bottom + 4
    $installButton.Top = $progress.Bottom + 24
    $cancelButton.Top = $installButton.Top
    $form.ClientSize = [Drawing.Size]::new(
        620, $installButton.Bottom + 16)
}

function Update-Language {
    $script:t = $texts[$script:language]
    $script:certificateArguments = Get-CertificateArguments
    $form.Text = $t.Title
    $heading.Text = $t.Heading
    $description.Text = $t.Description
    $settingsTab.Text = $t.SettingsTab
    $detailsTab.Text = $t.DetailsTab
    $securityTab.Text = $t.SecurityTab
    $licenseTab.Text = $t.LicenseTab
    $licenseIntroduction.Text = $t.LicenseIntroduction
    $languageLabel.Text = $t.Language
    $languageCombo.Items[0] = $t.LanguageAutomatic
    $languageCombo.Items[1] = $t.LanguageGerman
    $languageCombo.Items[2] = $t.LanguageEnglish
    $powerShellLabel.Text = $t.PowerShell
    $powerShellHint.Text = $t.PowerShellHint
    $version.Text = "$($t.Version): $($manifest.productVersion)"
    $coreVersion.Text = $t.CoreVersion -f @(
        $coreState.Version, $coreState.ProtocolVersion)
    $certificateGroup.Text = $t.CertificateGroup
    $coreCertificate.Text = $t.CoreCertificate -f $certificateArguments
    $installedTray.Text = Get-InstalledTrayText
    $userLabel.Text = $t.User
    $details.Text = ($t.Details.Trim() -replace "`r?`n", "`r`n")
    $securityDetails.Text = ($t.SecurityNotice.Trim() -replace "`r?`n", "`r`n")
    $readmeLink.Text = $t.ReadmeLink
    $acknowledgment.Text = $t.Acknowledgment
    $status.Text = $t.Ready
    $installButton.Text = $t.Install
    $cancelButton.Text = $t.Cancel
    Update-InstallerLayout
}

function Update-InstallAvailability {
    $installButton.Enabled = $acknowledgment.Checked -and
        -not $script:installInProgress
}

function Open-Readme {
    param([string]$Url)
    try {
        $shell = New-Object -ComObject Shell.Application
        $desktopHandle = 0
        $desktop = $shell.Windows().FindWindowSW(
            0, 0, 8, [ref]$desktopHandle, 1)
        if ($null -eq $desktop) {
            throw 'The Windows desktop shell is unavailable.'
        }
        $desktop.Document.Application.ShellExecute($Url, '', '', 'open', 1)
    }
    catch {
        [Windows.Forms.MessageBox]::Show(
            ($t.ReadmeOpenFailed + "`r`n`r`n" + $Url +
                "`r`n`r`n" + $_.Exception.Message),
            $t.Title, 'OK', 'Error') | Out-Null
    }
}

$acknowledgment.Add_CheckedChanged({ Update-InstallAvailability })
$readmeLink.Add_LinkClicked({ Open-Readme -Url $t.ReadmeUrl })
$languageCombo.Add_SelectedIndexChanged({
    Set-SelectedInstallerLanguage -SelectedLanguage @('auto', 'de', 'en')[
        $languageCombo.SelectedIndex]
    Update-Language
})

Update-Language

$script:exitCode = 1602
$installButton.Add_Click({
    $script:installInProgress = $true
    Update-InstallAvailability
    $acknowledgment.Enabled = $false
    $cancelButton.Enabled = $false
    $languageCombo.Enabled = $false
    $userBox.Enabled = $false
    $progress.Visible = $true
    $form.UseWaitCursor = $true
    try {
        $status.Text = $t.Working
        [Windows.Forms.Application]::DoEvents()
        $selected = $userBox.SelectedItem
        $installResult = Invoke-TrayInstallation -User $selected
        $startDisposition = $installResult.StartDisposition
        $status.Text = switch ($startDisposition) {
            'Started' { $t.SuccessStarted -f $selected.DisplayName }
            'Deferred' { $t.SuccessDeferred -f $selected.DisplayName }
            default { $t.SuccessStartFailed -f $selected.DisplayName }
        }
        $messageIcon = if ($startDisposition -eq 'Failed') {
            'Warning'
        } else {
            'Information'
        }
        $successMessage =
            $status.Text + ($t.CertificateSuccess -f $certificateArguments)
        [Windows.Forms.MessageBox]::Show(
            $successMessage, $t.Title, 'OK', $messageIcon) | Out-Null
        $script:exitCode = 0
        $form.Close()
    }
    catch {
        $status.Text = $t.Failure
        [Windows.Forms.MessageBox]::Show(
            $_.Exception.Message, $t.Title, 'OK', 'Error') | Out-Null
        $script:installInProgress = $false
        $acknowledgment.Enabled = $true
        Update-InstallAvailability
        $cancelButton.Enabled = $true
        $languageCombo.Enabled = $true
        $userBox.Enabled = $true
        $progress.Visible = $false
        $form.UseWaitCursor = $false
    }
})

try {
    [void]$form.ShowDialog()
}
finally {
    $logo.Image.Dispose()
    $logoIcon.Dispose()
    $windowIcon.Dispose()
    $form.Dispose()
}
exit $script:exitCode
