# FileAtlas mit KI-Agenten nutzen (MCP)

[English](README.md) · **Deutsch**

Mit `fileatlas-mcp` kannst du Claude, Codex, Antigravity und andere KI-Apps nach deinen FileAtlas-Scans fragen: Welche Dateien sind doppelt? Was belegt den meisten Platz? Was hat sich in einem Ordner geändert?

Das Programm liest nur. Es kann keine Dateien löschen, verschieben oder ändern. Beim Start sperrt es sich zusätzlich über macOS das Schreiben, den Netzwerkzugriff und den Start anderer Programme.

## Voraussetzungen

- macOS mit Xcode und Swift 6
- FileAtlas als normale Version. Scans aus Beta- und Entwicklungsversionen werden nicht gelesen.
- mindestens ein Ordner, den du in FileAtlas gescannt hast. Für Fragen nach Änderungen sind zwei Scans desselben Ordners nötig.

FileAtlas muss bei der Abfrage nicht geöffnet sein.

## 1. Programm installieren

Im Terminal:

```bash
git clone https://github.com/Schrotty74/FileAtlas.git
cd FileAtlas
swift build -c release --package-path MCP
mkdir -p ~/.local/bin
install -m 755 MCP/.build/release/fileatlas-mcp ~/.local/bin/
```

Kurzer Test:

```bash
echo '{"jsonrpc":"2.0","id":1,"method":"ping"}' | ~/.local/bin/fileatlas-mcp
```

Die Antwort muss `{"id":1,"jsonrpc":"2.0","result":{}}` lauten.

## 2. In der KI-App eintragen

### Claude Code

```bash
claude mcp add --scope user fileatlas -- ~/.local/bin/fileatlas-mcp
```

### Codex

```bash
codex mcp add fileatlas -- ~/.local/bin/fileatlas-mcp
```

### Antigravity

```bash
agy mcp add fileatlas ~/.local/bin/fileatlas-mcp
```

### Claude Desktop

Öffne **Einstellungen → Entwickler → Konfiguration bearbeiten** und ergänze in `claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "fileatlas": {
      "command": "/Users/DEIN-NAME/.local/bin/fileatlas-mcp",
      "args": []
    }
  }
}
```

Ersetze `DEIN-NAME` durch deinen Benutzernamen auf dem Mac. Die Kurzform `~` funktioniert in dieser Datei nicht. Gibt es `mcpServers` schon, füge nur den Eintrag `fileatlas` hinzu.

### Andere Apps

Die App muss lokale MCP-Server über **stdio** starten können. Trage dort ein:

| Feld | Wert |
| --- | --- |
| Name | `fileatlas` |
| Typ | `stdio` |
| Befehl | `/Users/DEIN-NAME/.local/bin/fileatlas-mcp` |
| Argumente | keine |

Viele Apps verwenden dasselbe JSON-Format wie Claude Desktop. Wo die Datei liegt und ob der äußere Name abweicht, steht in der Anleitung der jeweiligen App. Reine Web- und Handy-Apps können das lokale Programm nicht starten.

Starte die App oder Sitzung danach neu.

## 3. Fragen stellen

Zum Beispiel:

- „Welche Ordner hat FileAtlas gescannt?“
- „Zeig mir die größten doppelten Dateien in Downloads.“
- „Welche Ordner belegen am meisten Platz?“
- „Was hat sich in Dokumente seit dem vorigen Scan geändert?“

Nutzt die KI das Programm nicht von selbst, schreib „mit FileAtlas“ dazu.

| Werkzeug | Aufgabe |
| --- | --- |
| `list_scans` | gescannte Ordner und Datum der Scans |
| `find_duplicates` | doppelte Dateien und möglicher Platzgewinn |
| `storage_usage` | größte Dateien, Ordner oder Dateitypen |
| `folder_changes` | neue, entfernte und geänderte Einträge zwischen zwei Scans |

## Gut zu wissen

- Die Antworten zeigen den Stand des letzten Scans. Für aktuelle Ergebnisse scanne den Ordner in FileAtlas neu.
- DMG-, ZIP- und PKG-Dateien, Apps und Office-Dateien vergleicht FileAtlas nicht inhaltlich. Sie erscheinen nur als „möglicherweise doppelt“, wenn Größe und Dateityp gleich sind. Prüfe sie, bevor du etwas löschst.
- **Datenschutz:** Datei- und Ordnernamen, Pfade, Größen und Datumsangaben aus den Antworten gehen an die KI-App, die du verwendest, und bei Cloud-Diensten an deren Anbieter. Den Inhalt deiner Dateien liest das Programm nicht.

## Wenn etwas nicht klappt

| Problem | Lösung |
| --- | --- |
| „Keine lesbaren Scans gefunden“ oder „Scan-Ordner nicht lesbar“ | In FileAtlas einen Ordner scannen und noch einmal fragen. |
| „Für diesen Ordner gibt es erst einen Scan“ | Den Ordner ein zweites Mal scannen. |
| Die KI-App findet `fileatlas` nicht | App neu starten und den vollständigen Pfad zum Programm prüfen. |

## Aktualisieren und entfernen

Zum Aktualisieren im Ordner `FileAtlas` zuerst `git pull` ausführen, dann die letzten drei Befehle aus Schritt 1 wiederholen.

Zum Entfernen:

```bash
claude mcp remove fileatlas -s user
codex mcp remove fileatlas
agy mcp remove fileatlas
rm ~/.local/bin/fileatlas-mcp
```

Führe nur die Zeilen für Apps aus, in denen du den Server eingetragen hast. In anderen Apps löschst du den Eintrag `fileatlas` von Hand.
