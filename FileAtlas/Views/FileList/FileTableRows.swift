//
//  FileTableRows.swift
//  FileAtlas
//
//  Zeilen der Dateitabelle. Mittelgroße Listen behalten sie beim Sortieren.
//

import Foundation

nonisolated struct FileTableRow: Identifiable, Sendable {
    enum ID: Hashable, Sendable {
        case entry(FileEntry.ID)
        case position(Int)
    }

    let id: ID
    let entry: FileEntry
}

/// Normalerweise erkennt SwiftUI Zeilen an der Datei, damit Änderungen animiert werden.
/// Mittelgroße Listen zählen sie nur durch (`keepsRowsWhenSorting`): Beim Sortieren wechselt
/// dann bloß der Inhalt der sichtbaren Zeilen, statt dass die Tabelle neu aufgebaut wird.
nonisolated struct FileTableRows: RandomAccessCollection, Sendable {
    let entries: [FileEntry]
    let usesPositions: Bool

    var startIndex: Int { entries.startIndex }
    var endIndex: Int { entries.endIndex }

    subscript(position: Int) -> FileTableRow {
        let entry = entries[position]
        return FileTableRow(id: usesPositions ? .position(position) : .entry(entry.id), entry: entry)
    }

    func rowIDs(for selection: Set<FileEntry.ID>) -> Set<FileTableRow.ID> {
        guard usesPositions else { return Set(selection.map(FileTableRow.ID.entry)) }
        return Set(positions(of: selection).map(FileTableRow.ID.position))
    }

    func positions(of selection: Set<FileEntry.ID>) -> IndexSet {
        guard !selection.isEmpty else { return [] }
        return IndexSet(entries.indices.lazy.filter { selection.contains(entries[$0].id) })
    }

    func entryIDs(for rowIDs: Set<FileTableRow.ID>) -> Set<FileEntry.ID> {
        Set(rowIDs.compactMap { rowID in
            switch rowID {
            case .entry(let id): id
            case .position(let position): entries.indices.contains(position) ? entries[position].id : nil
            }
        })
    }
}
