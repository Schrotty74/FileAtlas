//
//  ScanInsights.swift
//  FileAtlas
//

import Foundation

/// Ein während des Scans übersprungener Pfad.
nonisolated struct ScanFailure: Identifiable, Sendable {
    let id = UUID()
    let path: String
    let reason: String
    /// Der Ordner fehlt, z. B. weil sein Laufwerk nicht angeschlossen ist.
    let isMissing: Bool
}

nonisolated struct ScanChangeSummary: Sendable {
    let diff: SnapshotDiff

    var addedCount: Int { diff.added.count }
    var changedCount: Int { diff.changed.count }
    var removedCount: Int { diff.removed.count }

    var addedBytes: Int64 { diff.added.reduce(0) { $0 + $1.entry.size } }
    var removedBytes: Int64 { diff.removed.reduce(0) { $0 + $1.entry.size } }
    var netBytes: Int64 { addedBytes - removedBytes }
}

nonisolated struct StorageTypeSummary: Identifiable, Sendable {
    let fileExtension: String
    let fileCount: Int
    let totalSize: Int64

    var id: String { fileExtension }
    var displayName: String { fileExtension.isEmpty ? appText("No extension") : fileExtension.uppercased() }
}

/// Kennzahlen der Speicheranalyse, einmal je fertigem Scan berechnet.
nonisolated struct StorageSummary: Sendable {
    let itemCount: Int
    let totalSize: Int64
    let duplicateCount: Int
    let duplicateSize: Int64
    let largestEntries: [FileEntry]
    let types: [StorageTypeSummary]

    init(entries: [FileEntry]) {
        let duplicates = entries.filter(\.isDuplicate)
        let files = entries.filter { !$0.isDirectory }
        itemCount = entries.count
        totalSize = entries.reduce(0) { $0 + $1.size }
        duplicateCount = duplicates.count
        duplicateSize = duplicates.reduce(0) { $0 + $1.size }
        largestEntries = Array(entries.sorted { $0.size > $1.size }.prefix(20))
        types = Array(
            Dictionary(grouping: files) { $0.fileExtension.lowercased() }
                .map { ext, entries in
                    StorageTypeSummary(
                        fileExtension: ext,
                        fileCount: entries.count,
                        totalSize: entries.reduce(0) { $0 + $1.size }
                    )
                }
                .sorted { $0.totalSize > $1.totalSize }
                .prefix(12)
        )
    }

    @concurrent
    static func make(from entries: [FileEntry]) async -> StorageSummary {
        StorageSummary(entries: entries)
    }
}
