import Foundation
import Testing
@testable import FileAtlas

@MainActor
@Suite(.serialized)
struct IndexViewModelTests {
    @Test
    func hugeSizeSearchDoesNotOverflow() {
        #expect(SizeQuery.parse("> 99999999 TB")?.bytes == .max)
        #expect(SizeQuery.parse("< " + String(repeating: "9", count: 400))?.bytes == .max)
        #expect(SizeQuery.parse("> 1,5 KB")?.bytes == 1500)
        // Die Liste zeigt diese Datei mit 21 MB.
        #expect(SizeQuery.parse("> 20 MB")?.matches(20_971_520) == true)
        #expect(SizeQuery.parse("< 1 GB")?.matches(1_000_000_000) == false)
    }

    @Test
    func rescanWithSameFileCountRefreshesLocationSize() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.bin")
        let vm = IndexViewModel()

        try Data(count: 10).write(to: file)
        try await scan(root, with: vm)
        #expect(vm.locationStats(for: root)?.totalSize == 10)

        try Data(count: 25).write(to: file)
        try await scan(root, with: vm)
        #expect(vm.locationStats(for: root)?.totalSize == 25)
    }

    @Test
    func foldersAreNotCountedAsFiles() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("RAW", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1).write(to: folder.appendingPathComponent("b.dng"))
        // Apps sind für macOS Ordner, in der Liste aber ein einzelner Eintrag.
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Sample.app"), withIntermediateDirectories: true)
        let vm = IndexViewModel()
        vm.setActivePresets([])

        try await scan(root, with: vm)
        #expect(vm.entries.count == 3)
        #expect(vm.fileCount == 2)
        #expect(vm.matchCount == 2)
        #expect(vm.scanProgressCount == 2)
        #expect(vm.locationStats(for: root)?.totalCount == 2)
        #expect(vm.locationStats(for: folder)?.totalCount == 1)
    }

    @Test
    func folderContentsAreFoundInEveryLocation() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let sub = first.appendingPathComponent("Fotos/RAW", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(count: 10).write(to: first.appendingPathComponent("Fotos/a.jpg"))
        try Data(count: 5).write(to: sub.appendingPathComponent("b.dng"))
        // Gleicher Namensanfang, aber nicht im Ordner.
        try Data(count: 1).write(to: first.appendingPathComponent("Fotos.zip"))
        try Data(count: 1).write(to: second.appendingPathComponent("c.txt"))
        let vm = IndexViewModel()
        vm.setActivePresets([])

        try await scan(first, with: vm)
        let folder = try #require(vm.entries.first { $0.name == "Fotos" })
        #expect(Set(vm.contents(of: folder).map(\.name)) == ["a.jpg", "RAW", "b.dng"])

        try await scan(second, with: vm)
        #expect(!vm.entries.contains { $0.id == folder.id })
        #expect(vm.contents(of: folder).reduce(0) { $0 + $1.size } == 15)
    }

    @Test
    func filesInsideASelectedFolderAreLeftOut() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sub = root.appendingPathComponent("Fotos/RAW", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(count: 1).write(to: sub.appendingPathComponent("b.dng"))
        try Data(count: 1).write(to: root.appendingPathComponent("Fotos.zip"))
        let vm = IndexViewModel()
        vm.setActivePresets([])

        try await scan(root, with: vm)
        vm.selection = Set(vm.entries.map(\.id))
        let folder = try #require(vm.entries.first { $0.name == "Fotos" })
        #expect(Set(vm.backupEntries(fallback: folder).map(\.name)) == ["Fotos", "Fotos.zip"])
        #expect(Set(vm.batchRenameEntries(fallback: folder).map(\.name)) == ["Fotos", "Fotos.zip"])
        #expect(Set(vm.selectedBatchRenameEntries.map(\.name)) == ["Fotos", "Fotos.zip"])
    }

    @Test
    func collectionCountsFilesOfAllLocations() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        try Data(count: 1).write(to: first.appendingPathComponent("a.mp4"))
        try Data(count: 1).write(to: first.appendingPathComponent("b.txt"))
        try Data(count: 1).write(to: second.appendingPathComponent("c.mp4"))
        let vm = IndexViewModel()
        vm.setActivePresets([])
        let collection = SmartCollection(name: "Videos", extensions: ["mp4"])
        vm.smartCollections = [collection]

        try await scan(first, with: vm)
        try await scan(second, with: vm)
        #expect(vm.fileCount == 1)
        vm.activeSmartCollectionID = collection.id
        vm.recomputeDisplayedEntries()
        #expect(vm.matchCount == 2)
        #expect(vm.fileCount == 3)
        vm.activeSmartCollectionID = nil
        vm.recomputeDisplayedEntries()
        #expect(vm.fileCount == 1)
    }

    @Test
    func removedLocationIsNoLongerMonitored() async throws {
        let kept = try temporaryDirectory()
        let removed = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: kept)
            try? FileManager.default.removeItem(at: removed)
        }
        let vm = IndexViewModel()
        vm.rescansOnFolderChange = true
        defer { UserDefaults.standard.removeObject(forKey: "FileAtlas.rescansOnFolderChange") }
        vm.scanRoots = [kept, removed]
        try await scan(kept, with: vm)
        #expect(vm.folderMonitor?.roots == [kept, removed])

        vm.removeRoot(removed)
        #expect(vm.folderMonitor?.roots == [kept])

        vm.removeRoot(kept)
        #expect(vm.folderMonitor == nil)
    }

    @Test
    func manualUpdateCheckShowsDismissedUpdateAgain() throws {
        let vm = IndexViewModel()
        let url = try #require(URL(string: "https://example.com/release"))
        vm.updateCachedRelease(tag: "v999.0", releaseURL: url)
        vm.dismissAvailableUpdate()

        vm.updateCachedRelease(tag: "v999.0", releaseURL: url)
        #expect(vm.availableUpdate == nil)

        vm.updateCachedRelease(tag: "v999.0", releaseURL: url, includingDismissed: true)
        #expect(vm.availableUpdate?.versionTag == "v999.0")
    }

    @Test
    func scanCancelledAtTheEndIsNotStored() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.bin", "b.bin"] {
            try Data(repeating: 7, count: 64).write(to: root.appendingPathComponent(name))
        }
        let vm = IndexViewModel()
        vm.startScan(roots: [root])
        for _ in 0..<1_000_000 where vm.entries.count < 2 { await Task.yield() }
        try #require(vm.isScanning && vm.entries.count == 2)

        // Der Main Actor bleibt belegt, bis der fertige Scan auf ihn wartet.
        blockMainActor(seconds: 1)
        vm.cancelScan()
        try await Task.sleep(for: .milliseconds(300))

        // Duplikate werden erst beim Speichern des fertigen Scans markiert.
        #expect(vm.entries.allSatisfy { !$0.isDuplicate })
        #expect(!vm.isScanning)
    }

    @Test
    func missingLocationIsNotReportedAsMissingPermission() async throws {
        // macOS kürzt „/private/var“ nur, solange der Ordner existiert.
        let canonicalPath = try temporaryDirectory().path(percentEncoded: false)
        let root = URL(fileURLWithPath: canonicalPath.replacingOccurrences(of: "/private/var/", with: "/var/"), isDirectory: true)
        try Data(count: 1).write(to: root.appendingPathComponent("a.bin"))
        let vm = IndexViewModel()
        try await scan(root, with: vm)

        try FileManager.default.removeItem(at: root)
        try await scan(root, with: vm)

        #expect(vm.entries.map(\.name) == ["a.bin"])
        #expect(vm.scanErrors.map(\.isMissing) == [true])
    }

    @Test
    func rescanAfterRenameKeepsTheSelectedLocation() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        try Data(count: 1).write(to: first.appendingPathComponent("first.bin"))
        try Data(count: 1).write(to: second.appendingPathComponent("second.bin"))
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.scanRoots = [first, second]
        vm.startScan()
        try await finishScan(vm)
        vm.selectOrScanRoot(first)

        // Nur der betroffene Ort wird gescannt, diese Datei bleibt deshalb vorerst unbekannt.
        try Data(count: 1).write(to: second.appendingPathComponent("later.bin"))
        let entry = try #require(vm.displayedEntries.first)
        let result = await vm.applyBatchRename(
            [BatchRenamePlan(source: entry.path, destination: first.appendingPathComponent("renamed.bin"))])
        try await finishScan(vm)

        #expect(result.failures.isEmpty)
        #expect(vm.selectedScanRoot == first)
        #expect(vm.displayedEntries.map(\.name) == ["renamed.bin"])
        #expect(Set(vm.entries.map(\.name)) == ["renamed.bin", "second.bin"])

        // Ein ausdrücklicher Scan aller Orte zeigt weiterhin alle.
        vm.startScan()
        try await finishScan(vm)
        #expect(vm.displayedEntries.count == 3)

        // Auch aus der Ansicht aller Orte heraus bleiben die übrigen sichtbar.
        try Data(count: 1).write(to: second.appendingPathComponent("latest.bin"))
        _ = await vm.applyBatchRename([BatchRenamePlan(
            source: first.appendingPathComponent("renamed.bin"),
            destination: first.appendingPathComponent("again.bin")
        )])
        try await finishScan(vm)
        #expect(vm.selectedScanRoot == nil)
        #expect(Set(vm.displayedEntries.map(\.name)) == ["again.bin", "second.bin", "later.bin"])
    }

    @Test
    func renameInAnUnsavedLocationShowsTheNewName() async throws {
        let saved = try temporaryDirectory()
        let quickAccess = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: saved)
            try? FileManager.default.removeItem(at: quickAccess)
        }
        try Data(count: 1).write(to: saved.appendingPathComponent("saved.bin"))
        let file = quickAccess.appendingPathComponent("old.bin")
        try Data(count: 1).write(to: file)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.scanRoots = [saved]
        try await scan(saved, with: vm)
        try await scan(quickAccess, with: vm)

        _ = await vm.applyBatchRename(
            [BatchRenamePlan(source: file, destination: quickAccess.appendingPathComponent("new.bin"))])
        try await finishScan(vm)
        #expect(vm.selectedScanRoot == quickAccess)
        #expect(vm.displayedEntries.map(\.name) == ["new.bin"])

        // Aus einem anderen Ort heraus, z. B. nach einer Suche in allen Ordnern.
        vm.selectOrScanRoot(saved)
        _ = await vm.applyBatchRename([BatchRenamePlan(
            source: quickAccess.appendingPathComponent("new.bin"),
            destination: quickAccess.appendingPathComponent("newer.bin")
        )])
        try await finishScan(vm)
        #expect(vm.selectedScanRoot == saved)
        #expect(Set(vm.entries.map(\.name)) == ["newer.bin", "saved.bin"])
    }

    @Test
    func renameInAnOpenedSubfolderLeavesNoOldName() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sub = root.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let file = sub.appendingPathComponent("old.bin")
        try Data(count: 1).write(to: file)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.scanRoots = [root]
        vm.startScan()
        try await finishScan(vm)
        vm.selectOrScanRoot(sub)

        _ = await vm.applyBatchRename(
            [BatchRenamePlan(source: file, destination: sub.appendingPathComponent("new.bin"))])
        try await finishScan(vm)
        #expect(vm.selectedScanRoot == sub)
        #expect(Set(vm.entriesAcrossIndexedRoots().map(\.name)) == ["Sub", "new.bin"])
    }

    @Test(arguments: ["/Demo/Filme", "/Demo/Filme/"])
    func collectionFindsFilesInItsLocation(path: String) {
        func file(_ path: String) -> FileEntry {
            let url = URL(fileURLWithPath: path)
            return FileEntry(
                name: url.lastPathComponent, path: url, size: 1, created: .distantPast,
                modified: .distantPast, fileExtension: url.pathExtension, isDirectory: false)
        }
        let collection = SmartCollection(name: "Filme", scopedFolderPaths: [path])
        #expect(collection.contains(file("/Demo/Filme/Sub/a.mp4")))
        #expect(!collection.contains(file("/Demo/Filme 2/a.mp4")))
    }

    @Test
    func duplicateBadgesAreHiddenUnlessSwitchedOn() {
        let key = "FileAtlas.showsDuplicateBadges"
        let stored = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(stored, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)

        let vm = IndexViewModel()
        #expect(!vm.showsDuplicateBadges)

        vm.showsDuplicateBadges = true
        #expect(IndexViewModel().showsDuplicateBadges)
    }

    @Test
    func foldersAreOnlyWatchedWhenTheSettingIsOn() async throws {
        let key = "FileAtlas.rescansOnFolderChange"
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(count: 1).write(to: root.appendingPathComponent("a.bin"))
        let vm = IndexViewModel()
        #expect(!vm.rescansOnFolderChange)
        vm.scanRoots = [root]
        vm.startScan()
        try await finishScan(vm)
        #expect(vm.folderMonitor == nil)

        vm.rescansOnFolderChange = true
        #expect(vm.folderMonitor != nil)
        #expect(IndexViewModel().rescansOnFolderChange)

        vm.rescansOnFolderChange = false
        #expect(vm.folderMonitor == nil)
    }

    @Test
    func removedLocationDisappearsFromTheList() async throws {
        let kept = try temporaryDirectory()
        let removed = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: kept)
            try? FileManager.default.removeItem(at: removed)
        }
        try Data(count: 1).write(to: kept.appendingPathComponent("kept.bin"))
        try Data(count: 1).write(to: removed.appendingPathComponent("removed.bin"))
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.scanRoots = [kept, removed]
        vm.startScan()
        try await finishScan(vm)
        #expect(vm.entries.count == 2)
        #expect(vm.displayedEntries.count == 2)

        vm.removeRoot(removed)
        #expect(vm.displayedEntries.map(\.name) == ["kept.bin"])
    }

    @Test
    func removingTheShownLocationShowsTheOtherScannedOnes() async throws {
        let kept = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: kept) }
        // Nicht im temporären Ordner: Dessen Pfad ändert sich für macOS, sobald die Dateien fehlen.
        let removed = URL.cachesDirectory
            .appendingPathComponent("FileAtlasTests-ViewModel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: removed, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: removed) }
        try Data(count: 1).write(to: kept.appendingPathComponent("kept.bin"))
        try Data(count: 1).write(to: removed.appendingPathComponent("removed.bin"))
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.scanRoots = [kept, removed]
        vm.startScan()
        try await finishScan(vm)

        // Der Ordner fehlt und nur er wird neu gescannt, wie nach dem Auswerfen eines Laufwerks.
        try FileManager.default.removeItem(at: removed)
        vm.startScan(roots: [removed])
        try await finishScan(vm)
        #expect(vm.displayedEntries.map(\.name) == ["removed.bin"])
        #expect(vm.scanErrors.count == 1)

        vm.removeRoot(removed)
        #expect(vm.displayedEntries.map(\.name) == ["kept.bin"])
        #expect(vm.scanErrors.isEmpty)
    }

    @Test
    func unreachableLocationKeepsItsLastState() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(count: 1).write(to: root.appendingPathComponent("a.bin"))
        let vm = IndexViewModel()
        try await scan(root, with: vm)

        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: root.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path) }
        try await scan(root, with: vm)

        #expect(vm.entries.map(\.name) == ["a.bin"])
        #expect(vm.scanErrors.map(\.isMissing) == [false])
        let saved = SnapshotStore.latestSnapshot(for: root, from: vm.availableSnapshots())
        #expect(saved?.entries.count == 1)
    }

    @Test
    func manualSnapshotAndComparisonStayWithinTheSelectedLocation() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        try Data(count: 1).write(to: first.appendingPathComponent("first.bin"))
        try Data(count: 1).write(to: second.appendingPathComponent("second.bin"))
        let vm = IndexViewModel()
        try await scan(first, with: vm)
        try await scan(second, with: vm)
        vm.selectOrScanRoot(first)

        vm.saveSnapshot()
        let snapshot = try #require(vm.availableSnapshots().first {
            $0.source == .manual && $0.rootPaths == [first.path(percentEncoded: false)]
        })
        defer { vm.deleteSnapshot(snapshot) }
        #expect(snapshot.entries.map(\.name) == ["first.bin"])

        vm.compare(with: snapshot)
        let diff = try #require(vm.currentDiff)
        #expect(diff.added.isEmpty && diff.removed.isEmpty && diff.changed.isEmpty)
    }

    @Test
    func trashedFolderTakesItsContentsOutOfTheIndex() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1).write(to: folder.appendingPathComponent("inside.bin"))
        try Data(count: 1).write(to: root.appendingPathComponent("folder-next.bin"))
        let vm = IndexViewModel()
        try await scan(root, with: vm)
        let entry = try #require(vm.entries.first { $0.isDirectory })

        vm.removeIndexedEntries(at: [entry.pathKey])
        #expect(vm.entries.map(\.name) == ["folder-next.bin"])
    }

    @Test
    func searchInAllFoldersUsesTheFilterOfEachLocation() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        for root in [first, second] {
            try Data(count: 1).write(to: root.appendingPathComponent("item.jpg"))
            try Data(count: 1).write(to: root.appendingPathComponent("item.pdf"))
        }
        let vm = IndexViewModel()
        try await scan(second, with: vm)
        try await scan(first, with: vm)
        let preset = FilterPreset(
            name: "Test", includedExtensions: ["jpg"], appliesToAllFolders: false, scopedFolderPaths: [first.path(percentEncoded: false)])
        vm.savePreset(preset)
        defer { vm.deletePreset(preset) }
        vm.setActivePresets([preset.id])
        vm.searchAllFolders = true
        vm.searchText = "item"
        try await Task.sleep(for: .seconds(1))

        let shown = vm.displayedEntries
        #expect(shown.filter { $0.path.path.hasPrefix(first.path) }.map(\.name) == ["item.jpg"])
        #expect(shown.filter { $0.path.path.hasPrefix(second.path) }.count == 2)
    }

    @Test
    func endDateIncludesTheWholeDay() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("late.bin")
        try Data(count: 1).write(to: file)
        let morning = try #require(Calendar.current.date(from: DateComponents(year: 2025, month: 3, day: 5, hour: 9)))
        try FileManager.default.setAttributes([.modificationDate: morning.addingTimeInterval(12 * 3600)], ofItemAtPath: file.path)
        let vm = IndexViewModel()
        vm.setActivePresets([])
        try await scan(root, with: vm)

        vm.dateTo = morning
        #expect(vm.displayedEntries.count == 1)
        vm.dateTo = morning.addingTimeInterval(-24 * 3600)
        #expect(vm.displayedEntries.isEmpty)
        #expect(vm.hasActiveDisplayFilter)

        vm.clearDisplayFilters()
        #expect(vm.displayedEntries.count == 1)
        #expect(!vm.hasActiveDisplayFilter)
    }

    @Test
    func chosenListLayoutIsRestored() {
        let original = UIState().fileListViewMode
        let state = UIState()
        state.fileListViewMode = .table
        #expect(UIState().fileListViewMode == .table)
        state.fileListViewMode = original
    }

    @Test
    func folderComparisonFindsCommonFiles() throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        try Data(count: 1).write(to: first.appendingPathComponent("both.bin"))
        try Data(count: 1).write(to: second.appendingPathComponent("both.bin"))
        try Data(count: 1).write(to: second.appendingPathComponent("extra.bin"))

        let rows = FolderCompareRow.compare(first, second, ignoredFolderPrefixes: [])
        #expect(rows.map(\.relativePath) == ["both.bin", "extra.bin"])
        #expect(rows.map(\.status) == [.both, .onlyB])
    }

    @Test
    func ruleMatchesOfOtherLocationsSurviveASingleScan() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        try Data(count: 1).write(to: first.appendingPathComponent("match.iso"))
        try Data(count: 1).write(to: second.appendingPathComponent("other.txt"))
        let vm = IndexViewModel()
        vm.alertRules = [AlertRule(name: "ISO", extensions: ["iso"], action: .addToCleanupQueue)]

        try await scan(first, with: vm)
        #expect(vm.showsAlertRuleBanner)
        #expect(vm.cleanupQueue.map(\.name) == ["match.iso"])
        vm.clearCleanupQueue()
        try await scan(second, with: vm)
        #expect(vm.alertRuleMatchCount == 1)
        #expect(vm.showsAlertRuleBanner)
        // Was der Nutzer aus der Warteschlange genommen hat, kommt durch einen anderen Ort nicht zurück.
        #expect(vm.cleanupQueue.isEmpty)

        vm.dismissAlertRuleBanner()
        try await scan(second, with: vm)
        #expect(!vm.showsAlertRuleBanner)

        vm.latestAlertRuleMatches = []
        vm.evaluateAlertRulesNow()
        #expect(vm.alertRuleMatchCount == 1)
    }

    @Test(arguments: [true, false])
    func cleanupQueueDropsFilesDeletedOutsideTheApp(isSavedLocation: Bool) async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Ordner", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for path in ["bleibt.bin", "weg.bin", "Ordner/auch weg.bin"] {
            try Data(count: 1).write(to: root.appendingPathComponent(path))
        }
        let vm = IndexViewModel()
        // Ohne gespeicherten Ort steht der Ordner nur im Schnellzugriff.
        if isSavedLocation { vm.scanRoots = [root] } else { vm.addRecentScanRoot(root) }
        defer { vm.removeRecentScanRoot(root) }
        try await scan(root, with: vm)
        for entry in vm.entries where !entry.isDirectory { vm.addToCleanupQueue(entry) }
        try #require(vm.cleanupQueue.count == 3)

        try FileManager.default.removeItem(at: root.appendingPathComponent("weg.bin"))
        try FileManager.default.removeItem(at: folder)
        await vm.removeMissingFilesFromCleanupQueue()
        #expect(vm.cleanupQueue.map(\.name) == ["bleibt.bin"])
    }

    @Test
    func cleanupQueueKeepsFilesOfAnUnreachableLocation() async throws {
        let root = try temporaryDirectory()
        let moved = root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-weg")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: moved)
        }
        try Data(count: 1).write(to: root.appendingPathComponent("a.bin"))
        let vm = IndexViewModel()
        vm.scanRoots = [root]
        try await scan(root, with: vm)
        for entry in vm.entries { vm.addToCleanupQueue(entry) }

        // Wie ein abgezogenes Laufwerk: Der ganze Ort fehlt.
        try FileManager.default.moveItem(at: root, to: moved)
        await vm.removeMissingFilesFromCleanupQueue()
        #expect(vm.cleanupQueue.map(\.name) == ["a.bin"])
    }

    @Test
    func addedLocationIsWatchedWithoutAScan() throws {
        let root = try temporaryDirectory()
        let key = "FileAtlas.rescansOnFolderChange"
        let bookmarks = UserDefaults.standard.object(forKey: SavedLocationStore.key)
        defer {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.set(bookmarks, forKey: SavedLocationStore.key)
        }
        UserDefaults.standard.set(true, forKey: key)
        let vm = IndexViewModel()
        #expect(vm.addSavedLocations([root.path(percentEncoded: false)]).isEmpty)
        #expect(vm.folderMonitor?.roots.contains { $0.path == root.path } == true)

        // Nach einem Neustart gilt das ohne vorherigen Scan.
        let restarted = IndexViewModel()
        try #require(!restarted.scanRoots.isEmpty)
        #expect(restarted.folderMonitor?.roots == restarted.scanRoots)
    }

    @Test
    func cancelledRescanShowsTheLastState() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        try Data(count: 1).write(to: first.appendingPathComponent("first.bin"))
        try Data(count: 1).write(to: second.appendingPathComponent("second.bin"))
        let vm = IndexViewModel()
        vm.setActivePresets([])
        vm.scanRoots = [first, second]
        vm.startScan()
        try await finishScan(vm)

        vm.startScan(roots: [first], keepsSelectedLocation: true)
        #expect(vm.entries.isEmpty)
        vm.cancelScan()
        #expect(!vm.isScanning)
        #expect(Set(vm.displayedEntries.map(\.name)) == ["first.bin", "second.bin"])
        try await Task.sleep(for: .milliseconds(200))
        #expect(vm.entries.count == 2)
    }

    @Test
    func cancellingStopsTheRemainingLaunchScans() async throws {
        let roots = [try temporaryDirectory(), try temporaryDirectory()]
        defer { roots.forEach { try? FileManager.default.removeItem(at: $0) } }
        let vm = IndexViewModel()
        let mode = vm.autoScanOnLaunchMode
        defer { vm.autoScanOnLaunchMode = mode }
        vm.autoScanOnLaunchMode = .allSavedAndRecent
        vm.scanRoots = roots
        vm.startAutoScanOnLaunchIfNeeded()
        for _ in 0..<1_000 where !vm.isScanning { await Task.yield() }
        try #require(vm.isScanning)

        vm.cancelScan()
        try await Task.sleep(for: .milliseconds(600))
        #expect(!vm.isScanning)
        #expect(vm.selectedScanRoot == roots[0])
        #expect(vm.autoScanLaunchMessage == nil)
    }

    @Test
    func renamingDuringAScanShowsTheNewName() async throws {
        let first = try temporaryDirectory()
        let second = try temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let file = first.appendingPathComponent("old.bin")
        try Data(count: 1).write(to: file)
        try Data(count: 1).write(to: second.appendingPathComponent("second.bin"))
        let vm = IndexViewModel()
        vm.scanRoots = [first, second]
        vm.startScan()
        let result = await vm.applyBatchRename(
            [BatchRenamePlan(source: file, destination: first.appendingPathComponent("new.bin"))])
        try await finishScan(vm)

        #expect(result.failures.isEmpty)
        #expect(Set(vm.entries.map(\.name)) == ["new.bin", "second.bin"])
    }

    private func finishScan(_ vm: IndexViewModel) async throws {
        for _ in 0..<500 where vm.isScanning { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!vm.isScanning)
    }

    private func blockMainActor(seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func scan(_ root: URL, with vm: IndexViewModel) async throws {
        vm.startScan(roots: [root])
        try await finishScan(vm)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileAtlasTests-ViewModel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let path = try #require(url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
