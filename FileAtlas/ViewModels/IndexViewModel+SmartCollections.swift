//
//  IndexViewModel+SmartCollections.swift
//  FileAtlas
//
//  Intelligente Sammlungen: verwalten und auswerten.
//

import Foundation

extension IndexViewModel {
    private static let smartCollectionsFilename = "smart-collections.json"

    var activeSmartCollection: SmartCollection? {
        guard let activeSmartCollectionID else { return nil }
        return smartCollections.first { $0.id == activeSmartCollectionID }
    }

    func smartCollectionMatchCount(for collection: SmartCollection) -> Int {
        let now = Date()
        return entriesAcrossIndexedRoots().filter { collection.contains($0, tags: tags(for: $0), now: now) }.count
    }

    var smartCollectionsURL: URL {
        SnapshotStore.appSupportDirectory.appendingPathComponent(Self.smartCollectionsFilename)
    }

    func saveSmartCollection(_ collection: SmartCollection) {
        if let index = smartCollections.firstIndex(where: { $0.id == collection.id }) {
            smartCollections[index] = collection
        } else {
            smartCollections.append(collection)
        }
        persistSmartCollections()
        recomputeDisplayedEntries()
    }

    func deleteSmartCollection(_ collection: SmartCollection) {
        smartCollections.removeAll { $0.id == collection.id }
        if activeSmartCollectionID == collection.id {
            activeSmartCollectionID = nil
        }
        persistSmartCollections()
        recomputeDisplayedEntries()
    }

    func toggleSmartCollection(_ collection: SmartCollection) {
        activeSmartCollectionID = activeSmartCollectionID == collection.id ? nil : collection.id
    }

    func loadSmartCollections() {
        guard let data = try? Data(contentsOf: smartCollectionsURL),
              let loaded = try? JSONDecoder().decode([SmartCollection].self, from: data)
        else { return }
        smartCollections = loaded
    }

    private func persistSmartCollections() {
        guard let data = try? JSONEncoder().encode(smartCollections) else { return }
        try? data.write(to: smartCollectionsURL, options: .atomic)
    }
}
