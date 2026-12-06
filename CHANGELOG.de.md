# Änderungsprotokoll

**Sprache:** [English](CHANGELOG.md) | Deutsch

Dieses Änderungsprotokoll beschreibt ausschließlich Änderungen, die für Anwender von xucRun Tray
relevant sind. Interne Entwicklungs- und Veröffentlichungsabläufe werden nicht aufgeführt.

## [0.9.2.1] - 2026-12-06

### Hinzugefügt

- Der Installer unterstützt mit `/silent` eine unbeaufsichtigte Installation ohne Fenster, wie sie
  Paketmanager und Skripte benötigen. Er richtet den Autostart für den geeigneten Benutzer der
  aktiven Windows-Sitzung ein; gibt es keinen solchen Benutzer, installiert er xucRun Tray ohne
  Autostart. Fehler meldet er über den Exitcode und vermerkt sie in einem Diagnoseprotokoll.
  Zusätzlich registriert er eine dialogfreie Deinstallation, die Fehler ebenfalls protokolliert.
  Mit `/?`, `/help`, `-?`, `-h` oder `--help` zeigt er seine Aufrufparameter an.
- `xucRunTray /info` zeigt die Broker-Protokollversion an, die über die Kompatibilität mit xucRun
  entscheidet.

### Geändert

- Der Installer prüft die Kompatibilität mit xucRun Core anhand der Broker-Protokollversion statt
  anhand einer exakt übereinstimmenden Produktversion. Kompatible Core- und Tray-Versionen können
  dadurch unabhängig voneinander aktualisiert werden.
- Die Deinstallation fordert die erforderlichen Administratorrechte jetzt selbst über die
  Windows-UAC an, wenn sie ohne sie gestartet wird.
### Behoben

- Fehlermeldungen eines fehlgeschlagenen Installationsschritts zeigt der Installer mit korrekten
  Umlauten an.

## [0.9.2.0] - 2026-12-04

### Geändert

- xucRun Tray 0.9.2.0 setzt xucRun Core 0.9.2.0 voraus.
- Der Installer unterstützt neben der 64-Bit-Fassung von Windows PowerShell 5.1 jetzt auch
  stabile 64-Bit-PowerShell-Installationen ab Version 7, die für alle Benutzer installiert sind.
  Sind mehrere PowerShell-Installationen verfügbar, fragt er, welche verwendet werden soll. Ist
  nur eine verfügbar, verwendet er sie automatisch.
- Die bei der Installation verwendete PowerShell-Installation wird gespeichert und für die
  spätere Deinstallation sowie für das Ein- und Ausschalten des Autostarts im Tray-Menü
  verwendet. Bevor sie entfernt oder an einen anderen Installationsort verschoben wird, sind bei
  Bedarf zuerst der Core-Installer und danach der Tray-Installer erneut auszuführen. Wurde sie
  bereits entfernt oder verschoben, reparieren erneute Installerläufe in derselben Reihenfolge
  die gespeicherte Auswahl.
- Die Sprachauswahl des Installers bietet jetzt zusätzlich **Automatisch** an und ist darauf
  voreingestellt. Diese Einstellung folgt der Windows-Anzeigesprache des angemeldeten Benutzers.
- Das Deaktivieren und erneute Aktivieren des xucRun-Dienstes im Tray-Menü verwendet jetzt die
  xucRun-Befehle `/disable-service` und `/enable-service`. Beim erneuten Aktivieren fordert
  xucRun die Windows-UAC-Bestätigung selbst an.
- Bei einer vorhandenen Installation zeigt der Installer zusätzlich die bei der letzten
  Installation verwendete PowerShell an und nennt wie der xucRun-Installer, ob er die
  Installation repariert oder aktualisiert. Das Installerfenster zeigt jetzt das xucRun-Symbol.

### Sicherheit

- Vor der Verwendung einer PowerShell-Installation prüfen Installer und Installationsskripte
  deren Pfadschutz, Microsoft-Signatur, 64-Bit-Architektur und Version. Lediglich kopierte,
  portable und Preview-Versionen werden nicht angeboten, ebenso wenig Installationen, die nur für
  ein einzelnes Benutzerkonto eingerichtet sind. Das betrifft in der Regel auch eine über den
  Microsoft Store installierte PowerShell.
- Die Deinstallation über die Windows-Einstellungen und die Autostartwartung starten die
  gespeicherte PowerShell-Installation über ihren vollständigen Pfad, statt nach dem
  Programmnamen zu suchen. Vor einer Änderung des Autostarts prüft xucRun Tray diese
  PowerShell-Installation erneut.
- Der Installer lädt Systembibliotheken ausschließlich aus dem Windows-Systemverzeichnis und
  nicht aus dem Ordner, aus dem er gestartet wird.
- Die mit Administratorrechten laufenden Installationsskripte laden PowerShell-Module nur noch
  aus den Verzeichnissen der verwendeten PowerShell und des Systems.
- `xucRunTray.exe` wird jetzt mit denselben zusätzlichen Schutzoptionen des Compilers erstellt wie
  der Installer.

## [0.9.1.10] - 2026-11-29

Diese Wartungsversion stellt die Kompatibilität mit xucRun Core 0.9.1.10 her. Das Verhalten und der
Funktionsumfang von xucRun Tray bleiben unverändert.

## [0.9.1.9] - 2026-11-28

Diese Wartungsversion konzentriert sich auf die Härtung bestehender Funktionen und
präzisiert die zugehörigen Sicherheitshinweise. Sie führt keine neuen Funktionen ein.

### Geändert

- xucRun Tray 0.9.1.9 setzt xucRun Core 0.9.1.9 voraus.
- Das Deaktivieren des xucRun-Dienstes für alle Benutzer muss im Tray-Menü bestätigt werden.
- Die Installationsanleitung nennt jetzt Windows PowerShell 5.1 als Voraussetzung für die
  Installation und Deinstallation. Andere PowerShell-Versionen sind kein Ersatz.

### Behoben

- Das Tray-Symbol bleibt rot, wenn der Broker erhöhte Prozesse meldet, ihre Liste aber nicht
  abgerufen werden kann.

### Sicherheit

- Bei der Deinstallation über die Windows-Einstellungen wird Windows PowerShell direkt aus
  dem Systemverzeichnis gestartet, statt nach dem Programmnamen zu suchen.
- Tray aktiviert seine Prozessschutzmaßnahmen früher beim Start, noch bevor es die
  Sprachressourcen lädt.
- Temporäre Dateien und Unterordner, die der Installer entpackt, erben die Zugriffsrechte
  des geschützten Entpackverzeichnisses.

## [0.9.1.8] - 2026-11-14

### Geändert

- Die offiziellen Core- und Tray-Release-Dateien werden jetzt automatisiert aus dem getaggten
  Quellstand auf GitHub-Actions-Runnern erstellt, geprüft und mit Herkunftsnachweisen sowie einem
  Bericht der verwendeten Build-Toolchain veröffentlicht.
- Das öffentliche Prüfsummenformat wurde von `SHA256SUMS.json` auf das konventionelle
  `SHA256SUMS.txt` vereinheitlicht. Der unsignierte Installer signiert die installierten
  Tray-Komponenten weiterhin lokal mit dem Zertifikat des installierten Core.
- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.8
  aktualisiert.

## [0.9.1.7] - 2026-11-13

### Geändert

- Der Installer legt die Lizenz- und Urheberhinweise im Unterverzeichnis `Licenses` ab.
- Der grafische Installer zeigt Lizenztext, Urheberhinweise sowie Status- und Sicherheitshinweise
  offline auf eigenen Registerkarten an und verlangt bei jeder Installation oder Aktualisierung
  deren Bestätigung.
- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.7
  aktualisiert.

### Behoben

- Die anfängliche Sprache des Tray-Installers folgt jetzt den Windows-Sprachpräferenzen des
  interaktiv angemeldeten Benutzers.

## [0.9.1.6] - 2026-11-10

Diese Version enthält sicherheitsrelevante Korrekturen, die alle früheren Versionen betreffen.
Die behobenen Schwächen wurden bei einer internen Sicherheitsüberprüfung gefunden; Angriffe sind
nicht bekannt. Sie lassen sich nur von Schadcode ausnutzen, der bereits auf demselben Rechner
ausgeführt wird. Eine Aktualisierung von xucRun und xucRun Tray auf diese Version wird empfohlen.

### Sicherheit

- Die temporären Arbeitskopien des Skripts zum Signieren eines Tray-Pakets sind jetzt nur noch
  für Administratoren und SYSTEM zugänglich.
- xucRun Tray und sein Installer wurden zusätzlich gegen manipulierte lokale Umgebungen
  gehärtet.

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.6
  aktualisiert.

## [0.9.1.5] - 2026-11-09

### Hinzugefügt

- Solange mindestens ein verfolgter Prozess als `LocalSystem` oder mit der
  TrustedInstaller-Identität läuft, beginnt jeder Eintrag unter **Erhöhte Prozesse** mit seiner
  vom Broker validierten Identität: `[ADM]` und dem Kontonamen für einen erhöhten
  Administrator, `[SYS] SYSTEM` für `LocalSystem` oder `[TI] TrustedInstaller`. Andernfalls
  bleiben die Einträge kompakt; nur Prozessen eines anderen Kontos als dem des angemeldeten
  Benutzers wird dessen Kontoname vorangestellt.
- Solange ein verfolgter Prozess mit TrustedInstaller-Identität ein sichtbares Hauptfenster
  besitzt, pulsiert das rote Warnsymbol einmal pro Sekunde. Gewöhnliche erhöhte und
  `LocalSystem`-Fenster halten das Symbol durchgehend rot.

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.5
  aktualisiert.
- Die Dokumentation erklärt jetzt, welche Prozesse die Liste **Erhöhte Prozesse** enthält, dass
  sie keine systemweite Übersicht aller erhöhten oder SYSTEM-Prozesse ist und dass Prozesse ohne
  geeignetes sichtbares Fenster als ausgegraute Einträge mit dem Zusatz `kein Fenster`
  erscheinen.

## [0.9.1.4] - 2026-11-07

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.4
  aktualisiert.

## [0.9.1.3] - 2026-11-04

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.3
  aktualisiert.
- Der Titel der Tray-Laufzeitinformationen enthält jetzt den Computernamen; die Dokumentation
  zeigt die aktuelle Laufzeitinformationsansicht.
- Die Dokumentation stellt jetzt klar, dass xucRun ohne Tray funktioniert, und beschreibt das
  Deaktivieren beziehungsweise erneute Aktivieren des Tray-Starts bei der Windows-Anmeldung sowie
  das manuelle Beenden und erneute Starten des Trays.

## [0.9.1.1] - 2026-11-01

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.1
  aktualisiert.

## [0.9.1.0] - 2026-11-01

### Hinzugefügt

- Kontobezogene Funktionen aktivieren, reparieren, deaktivieren und prüfen jetzt die nicht erhöhte
  Windows-Anmeldeaufgabe. Dieselben Funktionen stehen über `/enable-autostart`,
  `/disable-autostart` und `/autostart-status` zur Verfügung.
- Tray-spezifische Ansichten für `/info` und `/help` wurden ergänzt. Die Untermenüs Hilfe und
  Informationen bieten jetzt getrennte Einträge für xucRun und xucRun Tray.
- Eine neue Aktion unter Protokolle öffnet das Windows-Anwendungsereignisprotokoll ohne
  Rechteerhöhung und filtert die Ansicht vorübergehend auf die Quelle `xucRunBroker`.

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.1.0
  aktualisiert.
- Das Untermenü Protokolle zeigt jetzt die Anzahl löschbarer Clientprotokolldateien. Das Tray liest
  die Clientprotokollierungskonfiguration bei jedem Öffnen seines Kontextmenüs neu ein und ermittelt
  die vorhandenen Protokolldateien, sodass Konfigurationsänderungen und neue Dateien ohne Neustart
  des Trays verfügbar werden.
- Die Laufzeitinformationen des Trays verwenden jetzt das gemeinsame Core-Format für Angaben zu
  Programmidentität, Sprache, Signatur, Konto, Konfiguration und Protokollierung und ergänzen den
  Zustand der Windows-Anmeldeaufgabe des aktuellen Benutzers.

## [0.9.0.3] - 2026-10-29

### Geändert

- Die Kompatibilitätsanforderung des Tray-Pakets und -Installers wurde auf xucRun Core 0.9.0.3
  aktualisiert.
- Das Tray liest die Client-Logging-Konfiguration jetzt bei jedem Öffnen seines Kontextmenüs neu
  ein, sodass geänderte Logverzeichnisse und neu angelegte Logdateien ohne Neustart des Trays
  verfügbar werden.
- Das Tray prüft extern geänderte Spracheinstellungen jetzt vor seinem Neustart in der neuen Sprache
  und bleibt bei einem ungültigen Wert oder einer ungültigen Ressource in der bisherigen Sprache
  aktiv.
- Der Tooltip des Symbols nennt jetzt Traykonto und Erhöhungszustand, wenn mehrere Trayinstanzen
  vorhanden sind, das Traykonto vom interaktiv angemeldeten Benutzer abweicht oder die Identität
  nicht zuverlässig bestimmt werden kann.

## [0.9.0.2] - 2026-10-23

### Hinweis

- Dies ist die erste öffentliche Veröffentlichung von xucRun Tray.

[0.9.2.1]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.2.1
[0.9.2.0]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.2.0
[0.9.1.10]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.10
[0.9.1.9]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.9
[0.9.1.8]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.8
[0.9.1.7]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.7
[0.9.1.6]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.6
[0.9.1.5]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.5
[0.9.1.4]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.4
[0.9.1.3]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.3
[0.9.1.1]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.1
[0.9.1.0]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.1.0
[0.9.0.3]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.0.3
[0.9.0.2]: https://github.com/HT64/xucRun-Tray/releases/tag/v0.9.0.2
