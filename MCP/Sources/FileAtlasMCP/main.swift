//
//  main.swift
//  FileAtlas MCP
//

import Darwin
import WriteLock

// Zusätzliche Sperre durch macOS: Der Prozess kann ab hier keine Datei mehr
// schreiben, löschen oder verschieben. Ohne diese Sperre startet er nicht.
guard enable_write_lock() == 0 else {
    fputs("Schreibsperre nicht aktivierbar, FileAtlas-MCP wird beendet.\n", stderr)
    exit(1)
}

Server().run()
