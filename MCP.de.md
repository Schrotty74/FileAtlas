# FileAtlas mit KI-Agenten nutzen (MCP)

[English](MCP.md) · **Deutsch**

Über den eingebauten MCP-Server kannst du Claude, Codex, Antigravity und andere KI-Apps nach deinen FileAtlas-Scans fragen: Welche Dateien sind doppelt? Was belegt den meisten Platz? Was hat sich in einem Ordner geändert?

Der Zugriff ist nur lesend: Dateien löschen, verschieben oder ändern ist darüber nicht möglich. Zusätzlich sperrt macOS dabei das Schreiben, den Netzwerkzugriff und den Start anderer Programme.

> **Hinweis:** Die veröffentlichte Version 1.11.0 enthält den MCP noch nicht. Er kommt mit einer späteren Version.

## Voraussetzungen

- eine FileAtlas-Version, die in den Einstellungen den Bereich **KI-Agenten (MCP)** hat
- mindestens ein Ordner, den du in FileAtlas gescannt hast. Für Fragen nach Änderungen sind zwei Scans desselben Ordners nötig.

Der MCP ist in FileAtlas eingebaut, du musst nichts zusätzlich installieren. Lege `FileAtlas.app` vor dem Eintragen in den Ordner **Programme**. FileAtlas muss bei der Abfrage nicht geöffnet sein.

## 1. In der KI-App eintragen

Öffne in FileAtlas **Einstellungen → KI-Agenten (MCP)**. Dort kopierst du mit einem Klick den fertigen Befehl oder Eintrag für deine KI-App.

### Claude Code, Codex und Antigravity

Klicke bei deiner App auf **Befehl kopieren**, füge den Befehl im Terminal ein und drücke die Eingabetaste. Liegt FileAtlas in **Programme**, lauten die Befehle:

```bash
claude mcp add --scope user fileatlas -- '/Applications/FileAtlas.app/Contents/MacOS/FileAtlas' mcp
```

```bash
codex mcp add fileatlas -- '/Applications/FileAtlas.app/Contents/MacOS/FileAtlas' mcp
```

```bash
agy mcp add fileatlas '/Applications/FileAtlas.app/Contents/MacOS/FileAtlas' mcp
```

### Claude Desktop

Öffne **Einstellungen → Entwickler → Konfiguration bearbeiten** und füge den Eintrag aus **Eintrag kopieren** in `claude_desktop_config.json` ein:

```json
{
  "mcpServers": {
    "fileatlas": {
      "command": "/Applications/FileAtlas.app/Contents/MacOS/FileAtlas",
      "args": ["mcp"]
    }
  }
}
```

Gibt es `mcpServers` schon, füge nur den Eintrag `fileatlas` hinzu.

### Andere Apps

Die App muss lokale MCP-Server über **stdio** starten können. Trage dort ein:

| Feld | Wert |
| --- | --- |
| Name | `fileatlas` |
| Typ | `stdio` |
| Befehl | `/Applications/FileAtlas.app/Contents/MacOS/FileAtlas` |
| Argumente | `mcp` |

Viele Apps verwenden dasselbe JSON-Format wie Claude Desktop. Wo die Datei liegt und ob der äußere Name abweicht, steht in der Anleitung der jeweiligen App. Reine Web- und Handy-Apps können FileAtlas nicht starten.

Starte die App oder Sitzung danach neu.

## 2. Fragen stellen

Zum Beispiel:

- „Welche Ordner hat FileAtlas gescannt?“
- „Zeig mir die größten doppelten Dateien in Downloads.“
- „Welche Ordner belegen am meisten Platz?“
- „Was hat sich in Dokumente seit dem vorigen Scan geändert?“

Nutzt die KI FileAtlas nicht von selbst, schreib „mit FileAtlas“ dazu.

| Werkzeug | Aufgabe |
| --- | --- |
| `list_scans` | gescannte Ordner und Datum der Scans |
| `find_duplicates` | doppelte Dateien und möglicher Platzgewinn |
| `storage_usage` | größte Dateien, Ordner oder Dateitypen |
| `folder_changes` | neue, entfernte und geänderte Einträge zwischen zwei Scans |

## Gut zu wissen

- Die Antworten zeigen den Stand des letzten Scans. Für aktuelle Ergebnisse scanne den Ordner in FileAtlas neu.
- DMG-, ZIP- und PKG-Dateien, Apps und Office-Dateien vergleicht FileAtlas nicht inhaltlich. Sie erscheinen nur als „möglicherweise doppelt“, wenn Größe und Dateityp gleich sind. Prüfe sie, bevor du etwas löschst.
- **Datenschutz:** Datei- und Ordnernamen, Pfade, Größen und Datumsangaben aus den Antworten gehen an die KI-App, die du verwendest, und bei Cloud-Diensten an deren Anbieter. Der Inhalt deiner Dateien wird nicht gelesen.

## Wenn etwas nicht klappt

| Problem | Lösung |
| --- | --- |
| „Keine lesbaren Scans gefunden“ | In FileAtlas einen Ordner scannen und noch einmal fragen. |
| „Für diesen Ordner gibt es erst einen Scan“ | Den Ordner ein zweites Mal scannen. |
| Die KI-App findet `fileatlas` nicht | App neu starten und prüfen, ob FileAtlas noch am selben Ort liegt. Nach dem Verschieben den Befehl neu kopieren. |

## Aktualisieren und entfernen

Nach einem FileAtlas-Update bleibt der Eintrag gültig, solange die App am selben Ort liegt.

Zum Entfernen führst du die Zeile für deine App aus:

```bash
claude mcp remove fileatlas -s user
```

```bash
codex mcp remove fileatlas
```

```bash
agy mcp remove fileatlas
```

In anderen Apps löschst du den Eintrag `fileatlas` von Hand. In Beta-Versionen heißt er `fileatlas-beta`.
