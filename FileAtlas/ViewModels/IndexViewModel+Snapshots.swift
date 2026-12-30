//
//  IndexViewModel+Snapshots.swift
//  FileAtlas
//
//  Gespeicherte Scans sichern und vergleichen.
//

import Foundation

extension IndexViewModel {
    func saveSnapshot() {
        let snapshot = Snapshot(
            date: Date(),
            rootPaths: snapshotRootsForCurrentEntries().map { $0.path(percentEncoded: false) },
            entries: entries
        )
        _ = try? snapshotStore.save(snapshot)
    }

    func availableSnapshots() -> [Snapshot] {
        snapshotStore.loadAll()
    }

    func deleteSnapshot(_ snapshot: Snapshot) {
        try? snapshotStore.delete(snapshot)
        if currentDiff != nil {
            currentDiff = nil
        }
    }

    func compare(with snapshot: Snapshot) {
        currentDiff = snapshotStore.diff(current: entries, baseline: snapshot)
    }

    func clearDiff() {
        currentDiff = nil
    }

    func showLatestScanChanges() {
        guard let latestScanSummary else { return }
        currentDiff = latestScanSummary.diff
    }

    func dismissLatestScanSummary() {
        latestScanSummary = nil
    }

    func latestAutomaticSnapshots(for roots: [URL]) -> [String: Snapshot] {
        let snapshots = snapshotStore.loadAll()
        return Dictionary(uniqueKeysWithValues: roots.compactMap { root in
            guard let snapshot = SnapshotStore.latestAutomaticSnapshot(for: root, from: snapshots) else {
                return nil
            }
            return (Self.normalizedPath(for: root), snapshot)
        })
    }

    private func snapshotRootsForCurrentEntries() -> [URL] {
        selectedScanRoot.map { [$0] } ?? scanRoots
    }

    func saveAutomaticSnapshots(entries: [FileEntry], roots: [URL], baselines: [String: Snapshot]) {
        var diffs: [SnapshotDiff] = []

        for root in roots {
            let rootEntries = entries.filter { Self.isPath($0.path, inside: root) }
            let rootKey = Self.normalizedPath(for: root)
            let snapshot = Snapshot(
                date: Date(),
                rootPaths: [root.path(percentEncoded: false)],
                entries: rootEntries,
                source: .automatic
            )

            guard (try? snapshotStore.save(snapshot)) != nil,
                  let baseline = baselines[rootKey]
            else { continue }
            diffs.append(snapshotStore.diff(current: rootEntries, baseline: baseline))
        }

        guard diffs.count == roots.count else { return }
        latestScanSummary = ScanChangeSummary(
            diff: SnapshotDiff(
                added: diffs.flatMap(\.added).sorted { $0.entry.name < $1.entry.name },
                removed: diffs.flatMap(\.removed).sorted { $0.entry.name < $1.entry.name },
                changed: diffs.flatMap(\.changed).sorted { $0.entry.name < $1.entry.name }
            )
        )
    }
}
