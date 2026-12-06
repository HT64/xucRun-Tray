<!--
Purpose: Beschreibt Installation, Aktualisierung und Deinstallation von xucRun Tray.
Approach: Führt vom geprüften Releasepaket über die grafische Installation bis zu Wartung und Entfernung.
-->
# xucRun Tray installieren und aktualisieren

**Sprache:** Deutsch | [English](../en/INSTALLATION.md)

## Voraussetzungen

- ein x64-Windows-System,
- die 64-Bit-Fassung von Windows PowerShell 5.1 oder eine stabile 64-Bit-PowerShell ab Version 7,
  die für alle Benutzer installiert ist,
- Administratorrechte,
- eine unterstützte xucRun-Installation, die der Tray-Installer als kompatibel erkennt,
- das von dieser xucRun-Installation eingerichtete gültige lokale Signaturzertifikat.

Für Signierung und Installation unterstützt der Installer die 64-Bit-Fassung von Windows
PowerShell 5.1 sowie stabile 64-Bit-PowerShell-Installationen ab Version 7, die für alle Benutzer
installiert sind. Für alle Benutzer eingerichtete PowerShell-Installationen werden auch an
abweichenden Speicherorten erkannt. Lediglich kopierte, portable und Preview-Versionen werden
nicht angeboten, ebenso wenig Installationen, die nur für ein einzelnes Benutzerkonto eingerichtet
sind. Das betrifft in der Regel auch eine über den Microsoft Store installierte PowerShell. Vor
der Auswahl prüft der Installer Pfadschutz, Microsoft-Signatur, 64-Bit-Architektur und Version.
Die erforderlichen Cmdlets der ausgewählten Installation prüft er, bevor er fortfährt.

Der Tray-Installer prüft Brokerprotokoll, Installationspfade und Signaturen und signiert die
Tray-Komponenten lokal mit dem bereits von xucRun eingerichteten Zertifikat.

## Releasepaket

xucRun Tray ist ein Open-Source-Projekt unter der [Apache License 2.0](../../LICENSE).
Das öffentliche Tray-Releasepaket enthält:

```text
xucRun-Tray-<Version>-x64.exe
BUILD-TOOLCHAIN.txt
SHA256SUMS.txt
LICENSE
NOTICE
```

`BUILD-TOOLCHAIN.txt` nennt den Quellcommit und die beim Build tatsächlich aufgelösten Versionen
von Visual Studio, MSBuild, MSVC und Windows SDK. Seine SHA-256-Prüfsumme steht ebenfalls in
`SHA256SUMS.txt`.

Das Release enthält kein separates Binär-ZIP mit `xucRunTray.exe` und den Sprach-DLLs. Die von
GitHub automatisch angebotenen ZIP- und TAR.GZ-Archive enthalten den Quelltext, nicht ein
installierbares Binärpaket. Der Tray-Installer ist der unterstützte Installationsweg; ein manuelles
Kopieren einzelner Dateien stellt weder die erforderliche gemeinsame Signiereridentität her noch
richtet es die Anmeldeaufgabe ein.

Laden Sie alle Dateien aus demselben
[xucRun-Tray-GitHub-Release](https://github.com/HT64/xucRun-Tray/releases/latest) herunter. Der
Installer ist nicht Authenticode-signiert; Windows kann deshalb beim Start einen unbekannten
Herausgeber melden.

Die lokale SHA-256-Prüfsumme des Installers kann beispielsweise so angezeigt werden:

```powershell
Get-FileHash .\xucRun-Tray-*-x64.exe -Algorithm SHA256
```

Der ausgegebene Hash muss vollständig mit dem Eintrag für diese Datei in `SHA256SUMS.txt`
übereinstimmen. Bei einer Abweichung die Datei nicht ausführen.

## Grafische Installation

Vor dem Öffnen der Installationsoberfläche prüft der Installer, ob eine passende xucRun-Installation
vorhanden ist. Er prüft die erforderlichen xucRun-Dateien, deren Signaturen, Installationspfade,
Brokerprotokoll und Kompatibilität. Eine ordnungsgemäße manuelle Core-Installation wird nicht allein wegen
eines fehlenden Windows-Deinstallationseintrags abgelehnt. Bei fehlender, inkompatibler oder nicht
überprüfbarer xucRun-Installation bricht der Installer mit einer Fehlermeldung ab.

![Ablehnung bei fehlender unterstützter xucRun-Installation](images/unsupported-core-installation.png)

Starten Sie `xucRun-Tray-<Version>-x64.exe` und bestätigen Sie die Windows-UAC-Anforderung. Sind
mehrere PowerShell-Installationen verfügbar, fragt der Installer zuerst, welche verwendet werden
soll; ist nur eine verfügbar, verwendet er sie automatisch.

![PowerShell-Auswahl bei mehreren verfügbaren Installationen](images/powershell-selection.png)

Die ausgewählte PowerShell startet anschließend die Installationsoberfläche, führt Signierung und
Installation aus und wird für die spätere Deinstallation und Autostartwartung festgehalten. Der
Installer:

1. prüft eingebettetes Paket und Produktversion;
2. prüft das installierte xucRun-Brokerprotokoll, Dateien, Signaturen und Pfade;
3. prüft die gemeinsame Signiereridentität von xucRun und xucRun Tray;
4. fragt, für welchen vorhandenen lokalen Windows-Benutzer das Tray automatisch starten soll;
5. verlangt die Zustimmung zu den Lizenzbedingungen und die Kenntnisnahme der Sicherheitshinweise;
6. installiert Tray-Programm, Installationsskript, Sprach-DLLs sowie Lizenz- und Urheberhinweise;
7. erstellt die nicht erhöhte Anmeldeaufgabe des gewählten Benutzers;
8. registriert unter **Installierte Apps** den eigenen Eintrag **xucRun Tray**.

![Grafischer xucRun-Tray-Installer](images/installer.png)

Die Installationssprache steht standardmäßig auf **Automatisch** und folgt dann der Windows-
Anzeigesprache des interaktiv angemeldeten Benutzers. Sie kann unmittelbar auf Deutsch oder
Englisch umgeschaltet werden. Diese Auswahl betrifft nur die Installer-Oberfläche und ändert nicht
die computerweite xucRun-Programmsprache.

Nach erfolgreicher Installation zeigt der Installer das verwendete lokale Signaturzertifikat mit
Name, Gültigkeitszeitraum und Fingerabdruck an. Ist der gewählte Benutzer
angemeldet, startet das Tray sofort über seine nicht erhöhte Anmeldeaufgabe; andernfalls bei dessen
nächster Windows-Anmeldung.

![Erfolgreiche Installation von xucRun Tray](images/installation-success.png)

Der Installer legt `LICENSE-xucRun-Tray.txt` und `NOTICE-xucRun-Tray.txt` unter
`%ProgramFiles%\xucRun\Licenses` ab. Diese Textdateien sind nicht Authenticode-signiert und werden
mit dem Tray entfernt.

## Unbeaufsichtigte Installation

Paketmanager und Skripte können den Installer ohne interaktive Fenster starten:

```powershell
.\xucRun-Tray-<Version>-x64.exe /silent
```

Der Silent-Modus führt dieselben Prüfungen von PowerShell-Host, Paket, Core-Protokoll, Signierer und
Installation wie der grafische Ablauf aus. Er wählt nach der normalen deterministischen
Reihenfolge des Installers die erste unterstützte maschinenweite PowerShell-Installation und
richtet den Tray-Autostart für den geeigneten Benutzer der aktiven interaktiven Windows-Sitzung
ein. Kann kein solcher Benutzer ermittelt werden, etwa weil der Installer als `LocalSystem` ohne
angemeldeten Benutzer läuft, installiert er xucRun Tray ohne Autostart, statt ein anderes Konto
auszuwählen. Bereits eingerichtete Anmeldeaufgaben bleiben dabei erhalten. Der Autostart lässt
sich anschließend wie unter
[Benutzerkonto und Autostart](../../README.de.md#benutzerkonto-und-autostart) beschrieben über das
Tray-Menü oder mit `xucRunTray.exe /enable-autostart` aktivieren.

Den ausgelassenen Autostart und Fehler vermerkt der Installer im Diagnoseprotokoll
`xucRun-Tray-Installer.log` im temporären Verzeichnis (`%TEMP%`) des Kontos, unter dem er läuft;
Fehler meldet er außerdem über den Prozess-Exitcode. Meldungsfenster erscheinen nicht. Mit dem
Start von `/silent` bestätigt der Aufrufer unbeaufsichtigt die mitgelieferten Lizenzbedingungen und
Sicherheitsinformationen.

Neben `/silent` kennt der Installer nur noch die Hilfe: Mit `/?`, `/help`, `-?`, `-h` oder
`--help` zeigt er seine
Aufrufparameter in einem Fenster an, ohne etwas zu installieren. Auch dafür fragt Windows zuerst
nach Administratorrechten. Jeden anderen Parameter weist der Installer ohne Meldung mit
Exitcode 87 zurück.

## Lokale Signierung

xucRun verwendet ein rechnerlokales Signaturzertifikat. Der Tray-Installer nutzt dieses bereits vom
Core eingerichtete Zertifikat, um die eingebetteten Tray-Dateien lokal zu signieren. Dadurch können
Windows und xucRun prüfen, dass Core und Tray zur selben Installation gehören und nicht durch
abweichend signierte Dateien ersetzt wurden. xucRun Tray erzeugt kein eigenes Zertifikat und fügt
keine weiteren Vertrauenseinträge hinzu.

Zweck und Speicherorte des Zertifikats beschreibt die
[xucRun-Installationsanleitung](https://github.com/HT64/xucRun/blob/main/docs/de/INSTALLATION.md#lokale-signierung-und-vertrauen).

Der Tray-Installer installiert oder verändert keine Core-Komponenten und keine gespeicherten
Anmeldedaten oder Freigaben.

## Installation prüfen

Nach der Installation können die Tray-Laufzeitinformationen und die sicherheitsrelevanten
Eigenschaften der gemeinsamen Installation geprüft werden:

```powershell
& 'C:\Program Files\xucRun\xucRunTray.exe' /info
& 'C:\Program Files\xucRun\xucRun.exe' /audit
```

`xucRunTray.exe /info` zeigt unter anderem Version, Signierer, Sprache und Zustand der
Anmeldeaufgabe. `xucRun.exe /audit` prüft auch die installierten Tray-Dateien und Signaturen, die
Deinstallationsregistrierung und vorhandene benutzerbezogene Autostartaufgaben. Ist kein Autostart
eingerichtet, meldet die Diagnose das nicht als Abweichung.

## Aktualisieren und reparieren

xucRun und xucRun Tray sind kompatibel, wenn sie dieselbe Broker-Protokollversion verwenden. Die
Produktversionen dürfen abweichen. Die Broker-Protokollversion der installierten Programme zeigen
`xucRun.exe /info` und `xucRunTray.exe /info`; die einer Veröffentlichung nennen ihre Release
Notes. Ein Core-Update mit unverändertem Brokerprotokoll lässt das
installierte Tray nutzbar. Nach einem Core-Update mit geändertem Protokoll installieren Sie ein
Tray-Release mit passendem Protokoll; bis dahin lehnt der Broker das ältere Tray ab.

Zur Reparatur oder erneuten Installation derselben Version starten Sie den Tray-Installer erneut
und wählen Sie den gewünschten lokalen Benutzer. Er prüft die vorhandene Installation, beendet
laufende Tray-Instanzen kurzzeitig und ersetzt ausschließlich Tray-Dateien. Nach erfolgreicher
Installation startet er die zuvor laufenden Instanzen und das Tray des neu ausgewählten
angemeldeten Benutzers wieder.

Eine Aktualisierung derselben PowerShell am unveränderten Installationsort erfordert normalerweise
keine Anpassung. Eine als MSIX-Paket installierte PowerShell erhält dagegen mit jedem Update einen
neuen Installationsort und ist danach wie eine verschobene Installation zu behandeln. Bevor die
gewählte PowerShell-Installation entfernt oder an einen anderen Installationsort verschoben wird,
werden bei Bedarf zuerst der passende Core-Installer und danach der passende Tray-Installer erneut
gestartet, um eine andere verfügbare PowerShell auszuwählen. Wurde sie bereits entfernt oder
verschoben, reparieren erneute Installerläufe in derselben Reihenfolge Tray-Deinstallation und
Autostartwartung.

## Deinstallieren

Entfernen Sie **xucRun Tray** über seinen eigenen Eintrag unter **Installierte Apps**, bevor xucRun
deinstalliert wird.

Die Deinstallation über **Installierte Apps** verwendet die bei der Installation gewählte
PowerShell-Installation. Ist sie nicht mehr verfügbar, muss vor der Deinstallation der passende
Tray-Installer erneut ausgeführt werden, um eine verfügbare PowerShell-Installation auszuwählen
und zu speichern.

Alternativ können Sie das installierte Skript direkt aufrufen:

```powershell
$powerShell = (Get-Process -Id $PID).Path
& $powerShell -NoProfile -ExecutionPolicy Bypass `
  -File 'C:\Program Files\xucRun\Install-xucRunTray.ps1' `
  -Uninstall
```

Für eine unbeaufsichtigte Entfernung wird `-NoSuccessDialog` ergänzt. Der registrierte
`QuietUninstallString` verwendet diese Option automatisch, sodass Paketmanager xucRun Tray ohne
Erfolgs- oder Fehlerdialoge deinstallieren können.

Der Befehl wird in einer unterstützten PowerShell ausgeführt und verwendet deren vollständigen
Programmpfad; damit setzt die manuelle Deinstallation Windows PowerShell 5.1 nicht fest voraus.
Wird die Deinstallation ohne Administratorrechte gestartet, fordert sie diese selbst über die
Windows-UAC an; diese Abfrage erscheint auch bei einer unbeaufsichtigten Entfernung. Wird sie
abgelehnt, bleibt die Installation unverändert, und die Deinstallation endet mit einem Fehler.

Die Tray-Deinstallation entfernt Tray-Dateien, Anmeldeaufgaben und den Tray-Deinstallationseintrag.
xucRun einschließlich Brokerdienst, lokalem Signaturzertifikat, gespeicherten Anmeldedaten,
Freigaben und Konfiguration bleibt unverändert.

![Erfolgreiche Deinstallation von xucRun Tray](images/uninstallation-success.png)

Beim Start über **Installierte Apps** bleibt das PowerShell-Fenster verborgen. Ein Fehler erscheint
in einem sichtbaren Dialog, der den vollständigen Dateipfad des technischen Diagnoseprotokolls
zeigt und den Protokollordner öffnen kann. Dieses Protokoll wird nach Möglichkeit unter
`%ProgramData%\xucRun\InstallerLogs` gespeichert, auch bei einer unbeaufsichtigten Entfernung, die
keinen Dialog anzeigt. Es enthält Fehler-, Skript- und Systeminformationen, aber keine
gespeicherten Kennwörter.

Verwenden Sie die Anleitung zur [manuellen Entfernung](MANUAL_REMOVAL.md) nur, wenn die normale
Deinstallation nicht verfügbar ist oder nicht abgeschlossen werden kann.
