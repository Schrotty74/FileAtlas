//
//  MCPScanLoader.swift
//  FileAtlas
//
//  Lädt gespeicherte Snapshots für den MCP-Server, ohne etwas anzulegen.
//

import Foundation

nonisolated struct MCPToolError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

nonisolated enum MCPPath {
    static func normalized(_ path: String) -> String {
        var result = path
        while result.count > 1 && result.hasSuffix("/") { result.removeLast() }
        return result
    }

    static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || folder == "/" || path.hasPrefix(folder + "/")
    }
}

/// `FileEntry` mit fertig aufbereitetem Pfad, den die Abfragen sehr oft vergleichen.
nonisolated struct MCPEntry {
    let path: String
    let size: Int64
    let modified: Date
    let fileExtension: String
    let isDirectory: Bool
    let duplicateGroupID: UUID?

    init(_ entry: FileEntry) {
        path = MCPPath.normalized(entry.pathKey)
        size = entry.size
        modified = entry.modified
        fileExtension = entry.fileExtension.lowercased()
        isDirectory = entry.isDirectory
        duplicateGroupID = entry.duplicateGroupID
    }
}

nonisolated struct MCPScan {
    let id: UUID
    let date: Date
    let roots: [String]
    let entries: [MCPEntry]
    let source: String

    init(_ snapshot: Snapshot) {
        id = snapshot.id
        date = snapshot.date
        roots = snapshot.rootPaths.map(MCPPath.normalized).sorted()
        entries = snapshot.entries.map(MCPEntry.init)
        source = snapshot.source.rawValue
    }
}

nonisolated struct MCPScanLoader {
    let directory: URL

    /// Bewusst nicht `SnapshotStore.snapshotsDirectory`: Das legt fehlende Ordner an.
    init(directory: URL = URL.applicationSupportDirectory
        .appending(path: SnapshotStore.storageChannel.applicationSupportFolderName)
        .appending(path: "snapshots")) {
        self.directory = directory
    }

    /// Alle lesbaren Scans, neueste zuerst, und die Namen unlesbarer Dateien.
    func load() throws -> (scans: [MCPScan], unreadable: [String]) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var scans: [MCPScan] = []
        var unreadable: [String] = []
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            do {
                scans.append(MCPScan(try decoder.decode(Snapshot.self, from: Data(contentsOf: file))))
            } catch {
                unreadable.append(file.lastPathComponent)
            }
        }
        guard !scans.isEmpty else {
            throw MCPToolError("Keine lesbaren Scans gefunden. Bitte zuerst in FileAtlas einen Ordner scannen.")
        }
        return (scans.sorted { $0.date > $1.date }, unreadable)
    }
}
