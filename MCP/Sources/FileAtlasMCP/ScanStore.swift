//
//  ScanStore.swift
//  FileAtlas MCP
//
//  Liest die gespeicherten FileAtlas-Scans. Bewusst eigener Lader statt
//  `SnapshotStore`: Jener legt Ordner an und kann Snapshots löschen.
//

import Foundation

struct ToolError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// Ein Eintrag aus einem Scan. Feldnamen wie `FileEntry` in der App.
struct Entry: Decodable {
    let path: String
    let size: Int64
    let modified: Date
    let fileExtension: String
    let isDirectory: Bool
    let duplicateGroupID: UUID?

    private enum CodingKeys: String, CodingKey {
        case path, size, modified, fileExtension, isDirectory, duplicateGroupID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = normalized(try c.decode(URL.self, forKey: .path).path(percentEncoded: false))
        size = try c.decode(Int64.self, forKey: .size)
        modified = try c.decode(Date.self, forKey: .modified)
        fileExtension = try c.decode(String.self, forKey: .fileExtension).lowercased()
        isDirectory = try c.decode(Bool.self, forKey: .isDirectory)
        duplicateGroupID = try c.decodeIfPresent(UUID.self, forKey: .duplicateGroupID)
    }
}

struct Scan: Decodable {
    let id: UUID
    let date: Date
    let roots: [String]
    let entries: [Entry]
    let source: String

    private enum CodingKeys: String, CodingKey {
        case id, date, rootPaths, entries, source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        roots = try c.decode([String].self, forKey: .rootPaths).map(normalized).sorted()
        entries = try c.decode([Entry].self, forKey: .entries)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "manual"
    }
}

struct ScanStore {
    let directory: URL

    init() {
        // Die Umgebungsvariable dient nur Prüfungen mit künstlichen Daten.
        if let override = ProcessInfo.processInfo.environment["FILEATLAS_DATA_DIR"] {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            directory = URL.homeDirectory.appending(path: "Library/Application Support/FileAtlas")
        }
    }

    /// Alle lesbaren Scans, neueste zuerst, und die Namen unlesbarer Dateien.
    func load() throws -> (scans: [Scan], unreadable: [String]) {
        let folder = directory.appending(path: "snapshots")
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "json" }
        } catch {
            throw ToolError("Scan-Ordner nicht lesbar (\(folder.path(percentEncoded: false))): \(error.localizedDescription)")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var scans: [Scan] = []
        var unreadable: [String] = []
        for file in files {
            do {
                scans.append(try decoder.decode(Scan.self, from: Data(contentsOf: file)))
            } catch {
                unreadable.append(file.lastPathComponent)
            }
        }
        guard !scans.isEmpty else {
            throw ToolError("Keine lesbaren Scans gefunden. Bitte zuerst in FileAtlas einen Ordner scannen.")
        }
        return (scans.sorted { $0.date > $1.date }, unreadable)
    }
}

func normalized(_ path: String) -> String {
    var result = path
    while result.count > 1 && result.hasSuffix("/") { result.removeLast() }
    return result
}

func isInside(_ path: String, _ folder: String) -> Bool {
    path == folder || folder == "/" || path.hasPrefix(folder + "/")
}
