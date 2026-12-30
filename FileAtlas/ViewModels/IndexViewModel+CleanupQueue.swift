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

    /// Ob der Pfad selbst oder ein Ordner darüber in `paths` steht.
    static func isPath(_ path: String, coveredBy paths: Set<String>) -> Bool {
        var current = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        while !current.isEmpty {
            if paths.contains(current) || paths.contains(current + "/") { return true }
            guard let separator = current.lastIndex(of: "/") else { return false }
            current = String(current[..<separator])
        }
        return false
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
        // Ordner vor ihrem Inhalt: Was darin liegt, wandert mit in den Papierkorb.
        let queuedEntries = cleanupQueue.sorted { $0.pathKey.count < $1.pathKey.count }
        var movedPaths = Set<String>()
        var failures = 0

        for entry in queuedEntries {
            guard !Self.isPath(entry.pathKey, coveredBy: movedPaths) else {
                movedPaths.insert(entry.pathKey)
                continue
            }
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
            ? String(format: appText("Moved %lld item(s) to Trash."), moved)
            : String(format: appText("Moved %lld item(s) to Trash. %lld item(s) could not be moved."), moved, failures)
    }
}
