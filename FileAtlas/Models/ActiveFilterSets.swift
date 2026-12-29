//
//  ActiveFilterSets.swift
//  FileAtlas
//
//  Eingeschaltete Filtersets. Je Ordner wirkt höchstens eines: das zuletzt
//  eingeschaltete, das auf den Ordner begrenzt ist, sonst das zuletzt
//  eingeschaltete für alle Ordner.
//

import Foundation

nonisolated struct ActiveFilterSets: Equatable, Sendable {
    /// In der Reihenfolge des Einschaltens.
    private(set) var ids: [FilterPreset.ID]

    init(ids: [FilterPreset.ID] = []) {
        self.ids = ids
    }

    func contains(_ id: FilterPreset.ID) -> Bool {
        ids.contains(id)
    }

    mutating func activate(_ id: FilterPreset.ID, in presets: [FilterPreset]) {
        ids.removeAll { $0 == id }
        ids.append(id)
        removeReplaced(in: presets)
    }

    mutating func deactivate(_ id: FilterPreset.ID) {
        ids.removeAll { $0 == id }
    }

    /// Behält den Platz, wenn ein Import ein Filterset unter neuer ID ersetzt.
    mutating func replace(_ oldID: FilterPreset.ID, with newID: FilterPreset.ID) {
        guard oldID != newID, let index = ids.firstIndex(of: oldID) else { return }
        ids[index] = newID
    }

    /// Entfernt gelöschte Filtersets und solche, die in keinem Ordner mehr wirken,
    /// weil später eingeschaltete sie überall ersetzen.
    mutating func removeReplaced(in presets: [FilterPreset]) {
        var kept: [FilterPreset.ID] = []
        var hasSetForAllFolders = false
        var coveredFolders: Set<String> = []

        for id in ids.reversed() where !kept.contains(id) {
            guard let preset = presets.first(where: { $0.id == id }) else { continue }
            if preset.appliesToAllFolders {
                guard !hasSetForAllFolders else { continue }
                hasSetForAllFolders = true
            } else {
                let folders = preset.normalizedScopedFolders
                guard folders.isEmpty || !folders.isSubset(of: coveredFolders) else { continue }
                coveredFolders.formUnion(folders)
            }
            kept.append(id)
        }
        ids = kept.reversed()
    }

    /// Das wirksame Filterset. Ohne Ordner zählen nur Filtersets für alle Ordner.
    func preset(for root: URL?, in presets: [FilterPreset]) -> FilterPreset? {
        let active = ids.reversed().compactMap { id in presets.first { $0.id == id } }
        if let root, let scoped = active.first(where: { !$0.appliesToAllFolders && $0.applies(to: root) }) {
            return scoped
        }
        return active.first { $0.appliesToAllFolders }
    }
}
