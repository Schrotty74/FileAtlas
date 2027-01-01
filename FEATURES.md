# FileAtlas – Feature overview

**[Deutsch](FEATURES.de.md)**

This page lists the stable features in detail. For installation and everyday use, see the [English user manual (PDF)](output/pdf/FileAtlas-Manual-EN.pdf) or [German user manual (PDF)](output/pdf/FileAtlas-Handbuch.pdf).

## Indexing and navigation

- Recursively indexes multiple selected folders with live scan progress.
- Can rescan automatically when files change. This is off by default and can be turned on in the scan settings.
- Rescans the selected location from the toolbar or the menu, or all locations from the scan settings. You can cancel a running scan. Afterwards, FileAtlas shows how many folders were unavailable or skipped for lack of permission.
- Keeps access to selected folders across app restarts with security-scoped bookmarks.
- Supports reorderable Name, Type, Status, Tags, Size, and Modified columns, sortable by Name, Type, Size, and Modified, plus Compact, Normal, and Large row heights.
- Offers a compact list view and a table view, QuickLook with the Space bar, and an inline detail preview.
- Searches names, extensions, and sizes, including queries such as `> 10 MB` and `< 500 KB`.
- Searches the selected location or, with **Search all folders**, every saved location.
- Filters by modified date or tag, or shows only duplicates.
- Saves include/exclude filter sets, supports ignored folders, bundle recognition, extension whitelists, and subfolder expansion without blocking the interface.
- Keeps several filter sets active at once, such as a different one for each folder. Filter sets for the same folder add to each other: one for videos and one for images show both. Filter sets that only hide files or limit their size always apply.
- Provides manually managed quick access to the five most recently scanned folders.
- Shows saved locations as a folder tree in the sidebar, with the number of files and the size of each folder.
- Opens files, shows them in Finder, or copies their path from the context menu.

## Analysis and comparison

- Detects duplicates through size grouping and SHA-256 content hashing. Comparisons stay within each saved location by default; cross-location comparison is optional. On Mac-formatted volumes (APFS and Mac OS Extended), later scans read only new and changed files; on others, such as exFAT, files are read again every time. The yellow label in the list can be turned on.
- Keeps the two newest automatic JSON snapshots per location, compares the latest one with the current scan, and summarizes what changed after a subsequent scan. Manually saved snapshots remain available separately.
- Compares two folders directly and shows which files are in both or in only one of them. It compares names and paths, not file contents.
- Opens a separate, resizable Storage Analysis window with a file-type map, the largest indexed items, duplicate space, and health indicators for unavailable locations, missing backup destinations, and due backups.
- Groups visually similar local images with Apple's on-device Vision feature prints on a bounded set of up to 250 images. Images are never uploaded.

## Organization and automation

- Adds predefined or custom color-coded tags, including extension-based tagging across all saved locations.
- Provides Smart Collections for file type, size, recent changes, duplicates, maximum size, tags, locations, and excluded file types.
- Provides rules for file type, minimum size, and file age, with scan-time notifications and an optional addition to the cleanup queue.
- Runs all rules on the current scan whenever you choose **Run Rules Now** in the settings.
- Uses a reviewable cleanup queue; selected items move to the macOS Trash only after confirmation.
- Keeps one copy of a duplicate file and adds the others to the cleanup queue with a single command in the context menu.
- Renames batches safely with a preview, prefix, suffix, optional sequential numbering, collision checks, and explicit confirmation.
- Shows unavailable saved locations when a drive or folder cannot currently be reached. Locations missing at launch stay saved and reappear when FileAtlas finds them at a later launch.

## Backups and restore

- Creates index backups as JSON metadata exports, full ZIP backups, incremental ZIP backups after an initial full backup, or ZIP backups of selected files and folders.
- Backs up a single folder straight from its context menu in the sidebar.
- Supports optional ZIP compression, AES-256 encryption with passwords stored in Keychain, and optional SHA-256 manifests.
- Inspects archive contents, validates ZIP structure and optional SHA-256 manifest contents, and restores selected archived entries. It asks before replacing existing files. Password-protected archives have to be unpacked with an app that supports AES-encrypted ZIP files, such as Keka.
- Schedules backups per location as Off, Daily, or Weekly. Due backups run only while FileAtlas is open or when it starts; the app is not a background daemon.
- Keeps per-location backup history and can retain the last 3, 5, or 10 FileAtlas archives, or keep all archives.

## Export, interface, and preferences

- Exports scan data as Excel (`.xlsx`), PDF, or CSV. CSV uses UTF-8 with BOM and semicolon separation; XLSX is generated without an external library.
- Exports all entries or only the visible ones. Snapshot comparisons can be exported in the same three formats.
- Shows app bundle metadata including name, version, developer, and bundle identifier in the detail panel.
- Offers independent Light, Dark, and System appearance modes, plus Midnight Teal, Retro, Graphite Lime, Autumn, Winter, and Glass themes.
- The Glass theme uses a full-window translucent AppKit background; the sidebar does not add a separate material layer.
- A Transparency slider for the Glass theme (Settings > Appearance) ranges from clear to opaque and shows the value as a percentage. It has no effect while Reduce transparency is on in macOS.
- Buttons use the system's glass style in every theme, with the additional effects of macOS 27 and later.
- Provides optional tooltips, a Reduce Motion preference that respects macOS accessibility settings, and an optional scan on app launch.
- Uses the system language by default and offers English and German. The DACH language rule selects German for `de_AT`, `de_DE`, and `de_CH`.
- Includes a Settings window with sidebar navigation, appearance controls, cache clearing, generic-icon fallback, and an Info & Contact section.
- Copies settings, filter sets, locations, and scans between the final and beta versions on the same Mac.
- Backs up all settings to a JSON file and imports them again. The file contains folder paths, but no files, scans, backup history, or passwords.
- Backs up all filter sets or a single one separately. Importing them keeps your other filter sets.

## AI agents (MCP)

- Includes an MCP server that lets Claude, Codex, Antigravity, and other AI apps answer questions about saved scans: scanned folders, duplicates, storage use, and changes between two scans.
- Allows read-only access. macOS blocks the server from writing files, using the network, or starting other programs.
- Copies finished setup commands from **Settings → AI Agents (MCP)**. FileAtlas does not change the settings of other apps and does not need to be open when you ask.
- Passes file and folder names, paths, sizes, and dates to the AI app you use and, for cloud services, to its provider. File contents are not read. See the [MCP guide](MCP.md) for setup and examples.

## Privacy and safety

- Uses Apple frameworks only and has no third-party dependencies.
- Stores scan data and preferences locally on the Mac.
- Optional startup update checks can be enabled for Final-only or Beta-and-Final GitHub Releases; a visible in-app notice opens an available release only after a click.
- When a filter set is active, location rows show matching files out of the complete indexed total and identify the applied filter.
- Restore last cached folders immediately shows the most recently saved local index on launch without an automatic rescan. Active filter sets can optionally be restored after relaunch too.
- Offers the manual and AI help at any time through the AI symbol (sparkles) at the top left and the Help menu.
- Shows the start screen only when no saved locations, recents, or indexed entries exist. The AI-help buttons copy a fixed, data-minimal prompt with a public manual link and open the selected service only after a click; local file data is never sent automatically.
- Does not publish or require private data, API keys, certificates, accounts, analytics, or cloud sync.
