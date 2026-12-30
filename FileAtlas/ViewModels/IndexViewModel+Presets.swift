//
//  IndexViewModel+Presets.swift
//  FileAtlas
//
//  Filtersets: ein- und ausschalten, speichern, importieren.
//

import Foundation

extension IndexViewModel {
    static let activePresetIDsKey = "FileAtlas.activePresetIDs"
    /// Bis 1.11.0 war nur ein Filterset gleichzeitig aktiv.
    static let legacyActivePresetIDKey = "FileAtlas.activePresetID"

    /// Alle im Ordner wirksamen Filtersets. Ohne Ordner zählen nur die für alle Ordner.
    func activeFilter(for root: URL?) -> CombinedFilter {
        activeFilterSets.filter(for: root, in: presets)
    }

    func isPresetActive(_ preset: FilterPreset) -> Bool {
        activeFilterSets.contains(preset.id)
    }

    func setPreset(_ preset: FilterPreset, active: Bool) {
        if active {
            activeFilterSets.activate(preset.id)
        } else {
            activeFilterSets.deactivate(preset.id)
        }
    }

    /// Ersetzt alle eingeschalteten Filtersets. Unbekannte IDs werden übersprungen.
    func setActivePresets(_ ids: [FilterPreset.ID]) {
        var updated = ActiveFilterSets(ids: ids)
        updated.removeDeleted(in: presets)
        activeFilterSets = updated
    }

    func persistActiveFilterSets() {
        let defaults = UserDefaults.standard
        if restoreActiveFilterOnLaunch {
            defaults.set(activeFilterSets.ids.map(\.uuidString), forKey: Self.activePresetIDsKey)
        } else {
            defaults.removeObject(forKey: Self.activePresetIDsKey)
        }
        defaults.removeObject(forKey: Self.legacyActivePresetIDKey)
    }

    func savePreset(_ preset: FilterPreset) {
        if let idx = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[idx] = preset
        } else {
            presets.append(preset)
        }
        activeFilterSets.removeDeleted(in: presets)
        persistPresets()
    }

    func deletePreset(_ preset: FilterPreset) {
        presets.removeAll { $0.id == preset.id }
        activeFilterSets.deactivate(preset.id)
        persistPresets()
    }

    var presetsURL: URL {
        SnapshotStore.appSupportDirectory.appendingPathComponent("presets.json")
    }

    func loadPresets() {
        if let data = try? Data(contentsOf: presetsURL),
           let saved = try? JSONDecoder().decode([FilterPreset].self, from: data),
           !saved.isEmpty {
            presets = saved
        } else {
            presets = FilterPreset.bundled
            persistPresets()
        }
    }

    private func persistPresets() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        try? data.write(to: presetsURL, options: .atomic)
    }

    /// Ergänzt Filtersets. Eines mit gleicher ID oder gleichem Namen wird ersetzt.
    func mergePresets(_ imported: [FilterPreset]) throws {
        var merged = presets
        var newActive = activeFilterSets
        for preset in imported {
            if let index = Self.matchingPresetIndex(for: preset, in: merged) {
                newActive.replace(merged[index].id, with: preset.id)
                merged[index] = preset
            } else {
                merged.append(preset)
            }
        }
        try JSONEncoder().encode(merged).write(to: presetsURL, options: .atomic)
        presets = merged
        newActive.removeDeleted(in: merged)
        activeFilterSets = newActive
    }

    /// Namen der vorhandenen Filtersets, die ein Import ersetzen würde.
    func presetNamesReplaced(by imported: [FilterPreset]) -> [String] {
        imported.compactMap { Self.matchingPresetIndex(for: $0, in: presets).map { presets[$0].name } }
    }

    private static func matchingPresetIndex(for preset: FilterPreset, in presets: [FilterPreset]) -> Int? {
        presets.firstIndex { $0.id == preset.id }
            ?? presets.firstIndex { $0.name.caseInsensitiveCompare(preset.name) == .orderedSame }
    }
}
