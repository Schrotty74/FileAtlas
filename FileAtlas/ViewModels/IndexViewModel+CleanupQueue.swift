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

    /// Nimmt Dateien heraus, die außerhalb von FileAtlas gelöscht oder verschoben wurden.
    func removeMissingFilesFromCleanupQueue() async {
        guard !cleanupQueue.isEmpty else { return }
        // Gespeicherte Pfade vergleichen: Gelöschte lassen sich auf der Festplatte nicht mehr auflösen.
        let roots = (scanRoots + recentScanRoots).map { root in
            (path: root.path(percentEncoded: false),
             plain: root.pathComponents.joined(separator: "/"),
             resolved: Self.normalizedPath(for: root))
        }
        let candidates = cleanupQueue.map { entry in
            let plain = entry.path.pathComponents.joined(separator: "/")
            let root = roots.first {
                Self.normalizedPath(plain, isInsideNormalizedPath: $0.plain)
                    || Self.normalizedPath(entry.resolvedPath ?? entry.pathKey, isInsideNormalizedPath: $0.resolved)
            }
            return (path: entry.pathKey, root: root?.path)
        }
        let scopedRoots = scanRoots.filter { $0.startAccessingSecurityScopedResource() }
        let missing = await Self.missingPaths(in: candidates)
        scopedRoots.forEach { $0.stopAccessingSecurityScopedResource() }

        guard !missing.isEmpty else { return }
        cleanupQueue.removeAll { missing.contains($0.pathKey) }
    }

    /// Nur sicher gelöschte Dateien. Ist der Ort oder sein Laufwerk nicht erreichbar
    /// oder der Zugriff verweigert, gilt die Datei nicht als gelöscht.
    @concurrent
    private nonisolated static func missingPaths(in candidates: [(path: String, root: String?)]) async -> Set<String> {
        func isMissing(_ path: String) -> Bool {
            var info = stat()
            return lstat(path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
        }
        func exists(_ path: String) -> Bool {
            var info = stat()
            return lstat(path, &info) == 0
        }
        return Set(candidates.filter { candidate in
            guard isMissing(candidate.path) else { return false }
            let folder = candidate.root ?? (candidate.path as NSString).deletingLastPathComponent
            guard exists(folder) else { return false }
            let parts = candidate.path.split(separator: "/")
            return parts.first != "Volumes" || parts.count < 2 || exists("/Volumes/\(parts[1])")
        }.map(\.path))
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
