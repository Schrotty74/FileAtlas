# FileAtlas

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue) ![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![Lizenz: GPLv3](https://img.shields.io/badge/Lizenz-GPLv3-green) ![Sicherheit: Sauber](https://img.shields.io/badge/Sicherheit-Sauber-brightgreen)

<p align="center">
  <img src="FileAtlas/Assets.xcassets/AppIcon.appiconset/icon_512x512.png" width="150" alt="FileAtlas App Icon">
</p>

[English](README.md) · **Deutsch**

📘 **[Benutzerhandbuch (PDF)](output/pdf/FileAtlas-Handbuch.pdf)** – Scannen, Organisation, Backups, Exporte und Datenschutz ausführlich erklärt.

## Überblick

FileAtlas ist eine native macOS-App zum Indizieren und Vergleichen von Dateien, entwickelt ausschliesslich mit Apple-Frameworks. Die App hilft beim Scannen von Ordnern, Pruefen von Metadaten, Finden von Duplikaten, Vergleichen von Snapshots, Exportieren von Berichten und Verwalten von Backups ohne externe Abhaengigkeiten.

> **Sicherheit:** Es wurden keine privaten Daten, API-Keys oder Zertifikate veroeffentlicht. FileAtlas speichert Scan-Daten lokal. Wenn Update-Checks aktiviert sind, kontaktiert die App ausschliesslich GitHub Releases, um nach einer neueren Version zu suchen. Siehe [SECURITY.md](SECURITY.md) fuer den vollstaendigen Audit.

## Hilfe in der App

Solange FileAtlas noch keine gespeicherten Orte oder indizierten Eintraege hat, bietet die Startansicht eine Ordnerauswahl, das Handbuch und optionale Hilfe von ChatGPT, Google Gemini oder Claude. Beim Auswaehlen eines Dienstes kopiert FileAtlas eine allgemeine, datensparsame Frage mit dem oeffentlichen Handbuch-Link in die Zwischenablage und oeffnet danach den Dienst. Lokale Dateidaten oder andere Nutzerdaten werden niemals automatisch uebertragen.

Das Handbuch und die drei KI-Dienste bleiben danach erreichbar: ueber das KI-Symbol (Sterne) oben links im Fenster oder das Menue **Hilfe**. Details stehen in [KI-Hilfe und Datenschutzhinweise](AI_HELP.md).

## Funktionen

- Private lokale Indizierung mehrerer Ordner mit dauerhaftem Zugriff, Live-Fortschritt, Suche, Filtern, Tags und QuickLook-Vorschau.
- Duplikaterkennung, Ordnervergleich, Speicheranalyse und lokale Analyse aehnlicher Bilder.
- Snapshot-Vergleiche zeigen hinzugefügte, geänderte und entfernte Einträge zuverlässig an. Automatische Scans behalten pro gespeichertem Ordner die zwei neuesten Snapshots; manuell gespeicherte Snapshots bleiben getrennt verfügbar.
- Sichere Organisation mit Stapel-Umbenennen, pruefbarer Aufraeumwarteschlange, Regeln, Smart Collections und Schnellzugriff auf zuletzt verwendete Orte.
- Flexible Backups: Index, Vollbackup, inkrementelle oder gezielt ausgewaehlte ZIP-Backups mit optionaler AES-256-Verschluesselung, SHA-256-Pruefung, Archivinspektion, selektiver Wiederherstellung, Zeitplan und Aufbewahrung.
- Export nach Excel, PDF und CSV.
- Deutsche und englische Oberflaeche, Hell/Dunkel/System-Darstellung, sechs Themes, Reduce Motion und konfigurierbare Tooltips.
- Handbuch und KI-Hilfe sind jederzeit erreichbar. Hilfe und optionale Update-Pruefungen sind datenschutzbewusst: Ein gefundenes Release wird erst nach einem Klick geöffnet. FileAtlas hat keine externen Abhaengigkeiten.
- Der zuletzt gespeicherte Index kann beim Start sofort wiederhergestellt werden; aktive Filtersets bleiben auf Wunsch auch nach einem Neustart aktiv.
- Mehrere Filtersets können gleichzeitig aktiv sein. Gelten sie für denselben Ordner, ergänzen sie sich.
- Alle Einstellungen oder nur Filtersets lassen sich in einer Datei sichern und wieder importieren.

Siehe die vollständige, gruppierte [Funktionsübersicht](FEATURES.de.md).

🤖 **[FileAtlas mit KI-Agenten nutzen (MCP)](MCP.de.md)** – Claude, Codex, Antigravity und andere KI-Apps nur lesend nach deinen Scans fragen.

## Voraussetzungen

- macOS 26.5+
- Xcode mit Swift-6-Unterstuetzung
- Keine externen Abhaengigkeiten

## Installation

1. Repository klonen.
2. `FileAtlas.xcodeproj` in Xcode oeffnen.
3. App bauen und starten.

Alternativ das aktuelle DMG oder ZIP von der [Releases](../../releases)-Seite herunterladen.

## macOS Gatekeeper Hinweis

FileAtlas ist nicht mit einem Apple-Entwicklerzertifikat signiert. Beim ersten Start kann macOS die App blockieren.

**So oeffnest du die App:**

1. `FileAtlas.app` einmal normal oeffnen — macOS blockiert den Start.
2. **Systemeinstellungen → Datenschutz & Sicherheit** oeffnen.
3. Zum Bereich **Sicherheit** scrollen und bei FileAtlas **Dennoch oeffnen** waehlen.
4. Die Warnung mit **Oeffnen** bestaetigen und bei Bedarf authentifizieren.

Die Option **Dennoch oeffnen** erscheint nur fuer begrenzte Zeit nach dem blockierten Startversuch. Verwende sie nur fuer eine FileAtlas-Version aus dem offiziellen GitHub-Release. Dadurch wird nur fuer diese konkrete App eine Ausnahme angelegt; Gatekeeper wird nicht systemweit deaktiviert.

## Lizenz

FileAtlas ist unter der GNU General Public License v3.0 lizenziert. Der vollstaendige Lizenztext steht in [LICENSE](LICENSE).
