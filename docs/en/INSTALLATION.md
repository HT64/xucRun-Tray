<!--
Purpose: Describes installation, update, and uninstallation of xucRun Tray.
Approach: Guides users from a verified release package through graphical installation and maintenance.
-->
# Install and update xucRun Tray

**Language:** [Deutsch](../de/INSTALLATION.md) | English

## Prerequisites

- an x64 Windows system,
- 64-bit Windows PowerShell 5.1 or a stable 64-bit PowerShell installation from version 7 onward
  that is available to all users,
- administrator privileges,
- a supported xucRun installation that the Tray installer recognizes as compatible,
- the valid local signing certificate configured by that xucRun installation.

For signing and installation, the installer supports 64-bit Windows PowerShell 5.1 and stable
64-bit PowerShell installations from version 7 onward that are available to all users.
PowerShell installations for all users are also recognized in non-default locations. Merely
copied, portable, and preview versions are not offered, nor are installations set up for a single
user account only. This usually also applies to PowerShell installed from the Microsoft Store.
Before selection, the installer checks path protection, Microsoft signature, 64-bit architecture,
and version. It checks the selected installation for the required cmdlets before continuing.

The Tray installer verifies the broker protocol, installation paths, and signatures and locally
signs the Tray components with the certificate already configured by xucRun.

## Release package

xucRun Tray is an open-source project under the [Apache License 2.0](../../LICENSE).
The public Tray release package contains:

```text
xucRun-Tray-<Version>-x64.exe
BUILD-TOOLCHAIN.txt
SHA256SUMS.txt
LICENSE
NOTICE
```

`BUILD-TOOLCHAIN.txt` identifies the source commit and the Visual Studio, MSBuild, MSVC, and
Windows SDK versions actually resolved for the build. Its SHA-256 checksum is also included in
`SHA256SUMS.txt`.

The release provides no separate binary ZIP containing `xucRunTray.exe` and its language DLLs.
The ZIP and TAR.GZ archives generated automatically by GitHub contain source code, not an
installable binary package. The Tray installer is the supported installation method; copying
individual files manually establishes neither the required common signer identity nor the logon
task.

Download all files from the same
[xucRun Tray GitHub release](https://github.com/HT64/xucRun-Tray/releases/latest). The installer is
not Authenticode-signed, so Windows may report an unknown publisher when it starts.

Display the installer's local SHA-256 checksum, for example, with:

```powershell
Get-FileHash .\xucRun-Tray-*-x64.exe -Algorithm SHA256
```

The complete hash must match the entry for that file in `SHA256SUMS.txt`. If the hashes differ, do
not run the installer.

## Graphical installation

Before opening the installation interface, the installer checks for a compatible xucRun
installation. It verifies the required xucRun files, signatures, installation paths, broker
protocol, and compatibility. A properly configured manual Core installation is not rejected
solely because its Windows uninstall entry is missing. The installer stops with an error if
xucRun is missing, incompatible, or unverifiable.

![Installer rejection when a supported xucRun installation is missing](images/unsupported-core-installation.png)

Run `xucRun-Tray-<Version>-x64.exe` and approve the Windows UAC request. If several PowerShell
installations are available, the installer first asks which one to use; if only one is available,
it is used automatically.

![PowerShell selection when multiple installations are available](images/powershell-selection.png)

The selected PowerShell then starts the installation interface, performs signing and installation,
and is recorded for later uninstallation and autostart maintenance. The installer:

1. verifies its embedded package and product version;
2. checks the installed xucRun broker protocol, files, signatures, and paths;
3. verifies that xucRun and xucRun Tray use the same signer identity;
4. asks which existing local Windows user should start the Tray automatically;
5. requires agreement to the license terms and acknowledgment of the security information;
6. installs the Tray program, installer script, language DLLs, license, and attribution notices;
7. creates the selected user's non-elevated logon task;
8. registers a separate **xucRun Tray** entry under **Installed apps**.

![xucRun Tray graphical installer](images/installer.png)

The installer language defaults to **Automatic** and then follows the Windows display language of
the interactively signed-in user. It can be switched immediately to German or English. This
selection affects only the installer interface and does not change the machine-wide xucRun
application language.

After successful installation, the installer shows the local signing certificate used, including
its name, validity period, and thumbprint. If the selected user is signed
in, the Tray starts immediately through its non-elevated logon task; otherwise, it starts at that
user's next Windows logon.

![Successful xucRun Tray installation](images/installation-success.png)

The installer places `LICENSE-xucRun-Tray.txt` and `NOTICE-xucRun-Tray.txt` in
`%ProgramFiles%\xucRun\Licenses`. These text files are not Authenticode-signed and are removed with
the Tray.

## Unattended installation

Package managers and scripts can run the installer without interactive windows:

```powershell
.\xucRun-Tray-<Version>-x64.exe /silent
```

Silent mode performs the same PowerShell-host, package, Core-protocol, signer, and installation
checks as the graphical workflow. It selects the first supported machine-wide PowerShell
installation using the installer's normal deterministic order and configures Tray autostart for
the eligible user of the active interactive Windows session. If no such user can be determined,
for example because the installer runs as `LocalSystem` without a signed-in user, it installs
xucRun Tray without autostart instead of selecting another account. Existing logon tasks remain
in place. Autostart can then be enabled from the Tray
menu or with `xucRunTray.exe /enable-autostart`, as described under
[User account and autostart](../../README.md#user-account-and-autostart).

The installer records an omitted autostart and failures in the diagnostic log
`xucRun-Tray-Installer.log` in the temporary directory (`%TEMP%`) of the account it runs under;
failures are also reported through the process exit code. No message boxes are displayed.
Starting `/silent` constitutes the caller's unattended acknowledgment of the bundled license terms
and security information.

Apart from `/silent`, the installer only knows the help request: with `/?`, `/help`, `-?`, `-h`,
or `--help`, it displays
its parameters in a window without installing anything. Windows first asks for administrator
privileges here as well. The installer rejects any other parameter without a message with exit
code 87.

## Local signing

xucRun uses a machine-local signing certificate. The Tray installer uses the certificate already
configured by the Core to sign the embedded Tray files locally. This lets Windows and xucRun
verify that Core and Tray belong to the same installation and have not been replaced with
differently signed files. xucRun Tray does not create a certificate or add trust entries.

The
[xucRun installation guide](https://github.com/HT64/xucRun/blob/main/docs/en/INSTALLATION.md#local-signing-and-trust)
describes the certificate's purpose and storage locations.

The Tray installer does not install or modify Core components, stored credentials, or approvals.

## Verify the installation

After installation, verify the Tray runtime information and security-relevant properties of the
combined installation:

```powershell
& 'C:\Program Files\xucRun\xucRunTray.exe' /info
& 'C:\Program Files\xucRun\xucRun.exe' /audit
```

`xucRunTray.exe /info` shows, among other details, the version, signer, language, and logon-task
state. `xucRun.exe /audit` also checks the installed Tray files and signatures, uninstall
registration, and existing per-user autostart tasks. A missing autostart task is not reported as
a deviation.

## Update and repair

xucRun and xucRun Tray are compatible when they use the same broker protocol version. Product
versions may differ. `xucRun.exe /info` and `xucRunTray.exe /info` show the broker protocol
version of the installed programs; the release notes state that of a release. A Core update with
an unchanged broker protocol leaves the installed Tray
usable. After a Core update that changes the protocol, install a Tray release with the matching
protocol; the broker rejects the older Tray until then.

To repair or reinstall the same version, run the Tray installer again and select the required local
user. It validates the existing installation, briefly stops running Tray instances, and replaces
only Tray files. After successful installation, it restarts the previously running instances and
the newly selected signed-in user's Tray.

Updating the same PowerShell at its unchanged installation location normally requires no action.
A PowerShell installed as an MSIX package, however, receives a new installation location with
every update and must then be treated like a moved installation. Before removing the selected
PowerShell installation or moving it to another installation location, run the matching Core
installer first when necessary and then run the matching Tray installer again to select another
available PowerShell installation. If it was already removed or moved, rerunning the installers in
the same order repairs Tray uninstallation and autostart maintenance.

## Uninstall

Remove **xucRun Tray** through its separate entry under **Installed apps** before uninstalling
xucRun.

Uninstalling through **Installed apps** uses the PowerShell installation selected during
installation. If it is no longer available, run the matching Tray installer again to select and
record an available PowerShell installation before uninstalling.

Alternatively, start uninstallation directly through the installed script:

```powershell
$powerShell = (Get-Process -Id $PID).Path
& $powerShell -NoProfile -ExecutionPolicy Bypass `
  -File 'C:\Program Files\xucRun\Install-xucRunTray.ps1' `
  -Uninstall
```

For unattended removal, add `-NoSuccessDialog`. The registered `QuietUninstallString` uses this
option automatically so that package managers can uninstall xucRun Tray without success and error
dialogs.

Run the command from a supported PowerShell; it uses that PowerShell executable's full path, so
manual uninstallation does not specifically require Windows PowerShell 5.1. When uninstallation is
started without administrator privileges, it requests them itself through Windows UAC; this prompt
also appears during an unattended removal. If it is declined, the installation remains unchanged
and uninstallation ends with an error.

Tray uninstallation removes Tray files, logon tasks, and the Tray uninstall entry. xucRun,
including its broker service, local signing certificate, stored credentials, approvals, and
configuration, remains unchanged.

![Successful xucRun Tray uninstallation](images/uninstallation-success.png)

When uninstall is started through **Installed apps**, its PowerShell window remains hidden. A
failure appears in a visible dialog that shows the full path of the technical diagnostic log and
can open the log folder. When possible, that log is stored under
`%ProgramData%\xucRun\InstallerLogs`, including during an unattended removal, which displays no
dialog. It contains error, script, and system information but no stored passwords.

Use the [manual removal instructions](MANUAL_REMOVAL.md) only if normal uninstallation is
unavailable or cannot complete.
