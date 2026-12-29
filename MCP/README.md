# Use FileAtlas with AI agents (MCP)

**English** · [Deutsch](README.de.md)

With `fileatlas-mcp`, you can ask Claude, Codex, Antigravity, and other AI apps about your FileAtlas scans: Which files are duplicates? What takes up the most space? What changed in a folder?

The program is read-only. It cannot delete, move, or change files. At launch it also has macOS block its own file writes, network access, and ability to start other programs.

## Requirements

- macOS with Xcode and Swift 6
- The regular FileAtlas release. Scans from beta and development builds are not read.
- At least one folder scanned in FileAtlas. Questions about changes need two scans of the same folder.

FileAtlas does not need to be open when you ask.

## 1. Install the program

In Terminal:

```bash
git clone https://github.com/Schrotty74/FileAtlas.git
cd FileAtlas
swift build -c release --package-path MCP
mkdir -p ~/.local/bin
install -m 755 MCP/.build/release/fileatlas-mcp ~/.local/bin/
```

Quick test:

```bash
echo '{"jsonrpc":"2.0","id":1,"method":"ping"}' | ~/.local/bin/fileatlas-mcp
```

The reply must be `{"id":1,"jsonrpc":"2.0","result":{}}`.

## 2. Add it to your AI app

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

Open **Settings → Developer → Edit Config** and add this to `claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "fileatlas": {
      "command": "/Users/YOUR-NAME/.local/bin/fileatlas-mcp",
      "args": []
    }
  }
}
```

Replace `YOUR-NAME` with your Mac user name. The `~` shortcut does not work in this file. If `mcpServers` already exists, add only the `fileatlas` entry.

### Other apps

The app must be able to start local MCP servers over **stdio**. Enter:

| Field | Value |
| --- | --- |
| Name | `fileatlas` |
| Type | `stdio` |
| Command | `/Users/YOUR-NAME/.local/bin/fileatlas-mcp` |
| Arguments | none |

Many apps use the same JSON format as Claude Desktop. Check your app's documentation for the file location and whether it uses a different outer key. Web-only and mobile apps cannot start the local program.

Restart the app or session afterwards.

## 3. Ask questions

For example:

- "Which folders has FileAtlas scanned?"
- "Show me the largest duplicate files in Downloads."
- "Which folders take up the most space?"
- "What changed in Documents since the previous scan?"

If the AI does not use the program on its own, add "with FileAtlas" to your question. Tool descriptions and error messages are in German, but you can ask in any language your AI app supports.

| Tool | Purpose |
| --- | --- |
| `list_scans` | scanned folders and scan dates |
| `find_duplicates` | duplicate files and reclaimable space |
| `storage_usage` | largest files, folders, or file types |
| `folder_changes` | added, removed, and changed entries between two scans |

## Good to know

- Answers reflect the last scan. For current results, scan the folder again in FileAtlas.
- FileAtlas does not compare the contents of DMG, ZIP, and PKG files, apps, or Office documents. They are only listed as possible duplicates when size and file type match. Check them before you delete anything.
- **Privacy:** File and folder names, paths, sizes, and dates in the answers go to the AI app you use and, for cloud services, to its provider. The program does not read the contents of your files.

## Troubleshooting

| Problem | Solution |
| --- | --- |
| "Keine lesbaren Scans gefunden" (no readable scans) or "Scan-Ordner nicht lesbar" (scan folder not readable) | Scan a folder in FileAtlas and ask again. |
| "Für diesen Ordner gibt es erst einen Scan" (only one scan so far) | Scan the folder a second time. |
| The AI app cannot find `fileatlas` | Restart the app and check the full path to the program. |

## Update and remove

To update, run `git pull` in the `FileAtlas` folder, then repeat the last three commands from step 1.

To remove:

```bash
claude mcp remove fileatlas -s user
codex mcp remove fileatlas
agy mcp remove fileatlas
rm ~/.local/bin/fileatlas-mcp
```

Run only the lines for apps where you added the server. In other apps, delete the `fileatlas` entry by hand.
