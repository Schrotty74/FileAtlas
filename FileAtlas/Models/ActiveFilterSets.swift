//
//  ActiveFilterSets.swift
//  FileAtlas
//
//  Eingeschaltete Filtersets. Gelten mehrere für denselben Ordner, ergänzen sie sich.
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

    mutating func activate(_ id: FilterPreset.ID) {
        ids.removeAll { $0 == id }
        ids.append(id)
    }

    mutating func deactivate(_ id: FilterPreset.ID) {
        ids.removeAll { $0 == id }
    }

    /// Behält den Platz, wenn ein Import ein Filterset unter neuer ID ersetzt.
    mutating func replace(_ oldID: FilterPreset.ID, with newID: FilterPreset.ID) {
        guard oldID != newID, let index = ids.firstIndex(of: oldID) else { return }
        ids[index] = newID
    }

    /// Entfernt doppelte und gelöschte Filtersets.
    mutating func removeDeleted(in presets: [FilterPreset]) {
        var seen: Set<FilterPreset.ID> = []
        ids = ids.filter { id in presets.contains { $0.id == id } && seen.insert(id).inserted }
    }

    /// Die im Ordner wirksamen Filtersets. Ohne Ordner zählen nur die für alle Ordner.
    func filter(for root: URL?, in presets: [FilterPreset]) -> CombinedFilter {
        CombinedFilter(presets: ids.compactMap { id in presets.first { $0.id == id } }.filter { preset in
            root.map(preset.applies(to:)) ?? preset.appliesToAllFolders
        })
    }
}

/// Mehrere Filtersets zusammen: Eine Datei muss zu einem der Filtersets passen, die
/// Endungen auswählen. Filtersets ohne solche Auswahl blenden nur aus und gelten immer.
nonisolated struct CombinedFilter: Equatable, Sendable {
    let presets: [FilterPreset]
    private let selecting: [FilterPreset]
    private let hiding: [FilterPreset]

    init(presets: [FilterPreset]) {
        self.presets = presets
        selecting = presets.filter(\.selectsExtensions)
        hiding = presets.filter { !$0.selectsExtensions }
    }

    var isEmpty: Bool { presets.isEmpty }
    var name: String { presets.map(\.name).joined(separator: ", ") }

    func allows(_ entry: FileEntry) -> Bool {
        hiding.allSatisfy { $0.allows(entry) }
            && (selecting.isEmpty || selecting.contains { $0.allows(entry) })
    }
}
