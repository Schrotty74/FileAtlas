//
//  IndexViewModel+CleanupQueue.swift
//  FileAtlas
//
//  Aufräumwarteschlange: Dateien vormerken und in den Papierkorb legen.
//

import Foundation

extension IndexViewModel {
    func addToCleanupQueue(_ entry: FileEntry) {
        guard !cleanupQueue.contains(where: { $0.pathKey == entry.pathKey }) else { return }
        cleanupQueue.append(entry)
    }

    func removeFromCleanupQueue(_ entry: FileEntry) {
        cleanupQueue.removeAll { $0.pathKey == entry.pathKey }
    }

    func clearCleanupQueue() {
        cleanupQueue.removeAll()
    }

    func isInCleanupQueue(_ entry: FileEntry) -> Bool {
        cleanupQueue.contains { $0.pathKey == entry.pathKey }
    }

    @discardableResult
    func queueDuplicateSiblings(keeping entry: FileEntry) -> Int {
        guard let groupID = entry.duplicateGroupID else { return 0 }
        let siblings = entriesAcrossIndexedRoots().filter {
            $0.duplicateGroupID == groupID && $0.id != entry.id
        }
        for sibling in siblings { addToCleanupQueue(sibling) }
        return siblings.count
    }

    func moveCleanupQueueToTrash() {
        let queuedEntries = cleanupQueue
        var movedPaths = Set<String>()
        var failures = 0

        for entry in queuedEntries {
            let accessRoot = securityScopedAccessRoot(for: entry.path)
            let didStartAccess = accessRoot.startAccessingSecurityScopedResource()

            do {
                try FileManager.default.trashItem(at: entry.path, resultingItemURL: nil)
                movedPaths.insert(entry.pathKey)
            } catch {
                failures += 1
            }

            if didStartAccess {
                accessRoot.stopAccessingSecurityScopedResource()
            }
        }

        cleanupQueue.removeAll { movedPaths.contains($0.pathKey) }
        removeIndexedEntries(at: movedPaths)
        let moved = movedPaths.count
        cleanupResultMessage = failures == 0
            ? "Moved \(moved) item(s) to Trash."
            : "Moved \(moved) item(s) to Trash. \(failures) item(s) could not be moved."
    }
}
