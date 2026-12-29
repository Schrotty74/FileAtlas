# Use FileAtlas with AI agents (MCP)

**English** · [Deutsch](MCP.de.md)

Through its built-in MCP server, you can ask Claude, Codex, Antigravity, and other AI apps about your FileAtlas scans: Which files are duplicates? What takes up the most space? What changed in a folder?

Access is read-only: AI apps cannot use it to delete, move, or change files. macOS also blocks the server from writing files, using the network, or starting other programs.

> **Note:** The published version 1.11.0 does not include the MCP server yet. It will come with a later version.

## Requirements

- A FileAtlas version that has an **AI Agents (MCP)** section in Settings
- At least one folder scanned in FileAtlas. Questions about changes need two scans of the same folder.

The MCP server is built into FileAtlas, so there is nothing else to install. Put `FileAtlas.app` in your **Applications** folder before you add it to an AI app. FileAtlas does not need to be open when you ask.

## 1. Add it to your AI app

In FileAtlas, open **Settings → AI Agents (MCP)**. One click copies the finished command or entry for your AI app.

### Claude Code, Codex, and Antigravity

Click **Copy Command** next to your app, paste the command into Terminal, and press Return. If FileAtlas is in **Applications**, the commands are:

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

Open **Settings → Developer → Edit Config** and paste the entry from **Copy Entry** into `claude_desktop_config.json`:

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

If `mcpServers` already exists, add only the `fileatlas` entry.

### Other apps

The app must be able to start local MCP servers over **stdio**. Enter:

| Field | Value |
| --- | --- |
| Name | `fileatlas` |
| Type | `stdio` |
| Command | `/Applications/FileAtlas.app/Contents/MacOS/FileAtlas` |
| Arguments | `mcp` |

Many apps use the same JSON format as Claude Desktop. Check your app's documentation for the file location and whether it uses a different outer key. Web-only and mobile apps cannot start FileAtlas.

Restart the app or session afterwards.

## 2. Ask questions

For example:

- "Which folders has FileAtlas scanned?"
- "Show me the largest duplicate files in Downloads."
- "Which folders take up the most space?"
- "What changed in Documents since the previous scan?"

If the AI does not use FileAtlas on its own, add "with FileAtlas" to your question. Tool descriptions and error messages are in German, but you can ask in any language your AI app supports.

| Tool | Purpose |
| --- | --- |
| `list_scans` | scanned folders and scan dates |
| `find_duplicates` | duplicate files and reclaimable space |
| `storage_usage` | largest files, folders, or file types |
| `folder_changes` | added, removed, and changed entries between two scans |

## Good to know

- Answers reflect the last scan. For current results, scan the folder again in FileAtlas.
- FileAtlas does not compare the contents of DMG, ZIP, and PKG files, apps, or Office documents. They are only listed as possible duplicates when size and file type match. Check them before you delete anything.
- **Privacy:** File and folder names, paths, sizes, and dates in the answers go to the AI app you use and, for cloud services, to its provider. The contents of your files are not read.

## Troubleshooting

| Problem | Solution |
| --- | --- |
| "Keine lesbaren Scans gefunden" (no readable scans) | Scan a folder in FileAtlas and ask again. |
| "Für diesen Ordner gibt es erst einen Scan" (only one scan so far) | Scan the folder a second time. |
| The AI app cannot find `fileatlas` | Restart the app and check that FileAtlas is still in the same place. If you moved it, copy the command again. |

## Update and remove

After a FileAtlas update, the entry keeps working as long as the app stays in the same place.

To remove it, run the line for your app:

```bash
claude mcp remove fileatlas -s user
```

```bash
codex mcp remove fileatlas
```

```bash
agy mcp remove fileatlas
```

In other apps, delete the `fileatlas` entry by hand. In beta versions it is called `fileatlas-beta`.
