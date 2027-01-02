//
//  IndexViewModel.swift
//  FileAtlas
//
//  Haupt-ViewModel: Scan-Steuerung, Suche, Filter, Sortierung, Presets,
//  Snapshots und Export-Anbindung.
//

import SwiftUI
import AppKit

struct LocationStats: Sendable {
    let visibleCount: Int
    let totalCount: Int
    let totalSize: Int64
    let isFiltered: Bool
}

private struct CachedLocationStats {
    let values: LocationStats
    let entryCount: Int
    let filter: CombinedFilter
}

@Observable
@MainActor
final class IndexViewModel {

    // MARK: - Index-Zustand

    private(set) var entries: [FileEntry] = [] {
        didSet {
            // Gleiche Dateianzahl heißt nicht gleicher Inhalt.
            if !cachedLocationStats.isEmpty { cachedLocationStats = [:] }
            entriesRevision &+= 1
            guard !isUpdatingSelectionEntries else { return }
            recomputeDisplayedEntries()
        }
    }
    private(set) var displayedEntries: [FileEntry] = [] {
        didSet {
            displayedEntriesRevision &+= 1
            entriesBeingSorted = nil
        }
    }
    /// Zählen Änderungen mit. Ansichten müssen dafür nicht die ganze Liste vergleichen.
    private(set) var entriesRevision = 0
    private(set) var displayedEntriesRevision = 0
    /// Ändert sich, wenn die Liste weitgehend anders ist und wieder oben beginnen soll.
    /// Außer bei `keepsRowsWhenSorting` wird sie dann neu aufgebaut statt zeilenweise angepasst.
    private(set) var displayedListID = 0
    /// Während eines Scans gefundene Treffer, die erst am Ende als Zeilen erscheinen.
    private(set) var withheldScanCount = 0
    private(set) var withheldFileCount = 0
    /// Alle Dateien, aus denen die Liste ausgewählt wurde, wenn sie über alle Orte geht.
    private var allLocationsFileCount: Int?
    private(set) var withheldScanSize: Int64 = 0
    var displaysLargeList: Bool { displayedEntries.count > Self.largeListThreshold }
    /// Mittelgroße Listen behalten beim Sortieren ihre Tabelle, das spart etwa die halbe Zeit je Klick.
    /// Bei sehr vielen Zeilen ist ein Neuaufbau schneller.
    var keepsRowsWhenSorting: Bool { displaysLargeList && displayedEntries.count <= 10_000 }
    /// So viele `entries` sind in `displayedEntries` schon berücksichtigt.
    @ObservationIgnored private var displayedSourceCount = 0
    /// Ein neuer Scan wartet, bis der vorige seine Snapshots fertig gespeichert hat.
    @ObservationIgnored private var latestScanWork: Task<Void, Never>?
    /// Reihenfolge der Liste vor dem Scan. Ein Abbruch muss dann nicht neu sortieren.
    @ObservationIgnored private var displayOrderBeforeScan: [FileEntry.ID] = []
    var scanRoots: [URL] = []
    private(set) var selectedScanRoot: URL? = nil {
        didSet {
            guard !isUpdatingSelectionEntries else { return }
            recomputeDisplayedEntries()
        }
    }
    private var indexedEntriesByRootPath: [String: [FileEntry]] = [:]
    private var isUpdatingSelectionEntries = false
    private var cachedLocationStats: [String: CachedLocationStats] = [:]

    // Scan-Fortschritt
    private(set) var isScanning = false
    private(set) var scanProgressCount = 0
    private(set) var currentScanPath = ""
    private(set) var scanErrors: [ScanFailure] = []

    // MARK: - Suche / Filter / Sortierung

    var searchText = "" {
        didSet { scheduleSearchRecompute() }
    }
    var searchAllFolders = false {
        didSet { recomputeDisplayedEntries() }
    }
    private(set) var sortField: SortField = .name
    private(set) var sortDirection: SortDirection = .ascending
    @ObservationIgnored private var sortTask: Task<Void, Never>?
    /// Inhalt der Liste, der gerade im Hintergrund sortiert wird und noch nicht zu sehen ist.
    @ObservationIgnored private var entriesBeingSorted: [FileEntry]?
    var showOnlyDuplicates = false {
        didSet { recomputeDisplayedEntries() }
    }
    var dateFrom: Date? = nil {
        didSet { recomputeDisplayedEntries() }
    }
    var dateTo: Date? = nil {
        didSet { recomputeDisplayedEntries() }
    }
    var selectedTagFilter: FileTag? = nil {
        didSet { recomputeDisplayedEntries() }
    }

    var rowDensity: FileRowDensity {
        didSet { UserDefaults.standard.set(rowDensity.rawValue, forKey: Self.rowDensityKey) }
    }
    var iconDisplayMode: IconDisplayMode {
        didSet { UserDefaults.standard.set(iconDisplayMode.rawValue, forKey: Self.iconDisplayModeKey) }
    }
    var autoScanOnLaunchMode: AutoScanOnLaunchMode {
        didSet { UserDefaults.standard.set(autoScanOnLaunchMode.rawValue, forKey: Self.autoScanOnLaunchModeKey) }
    }
    /// Standard aus: Gescannt wird nur auf Wunsch oder beim Start.
    var rescansOnFolderChange: Bool {
        didSet {
            UserDefaults.standard.set(rescansOnFolderChange, forKey: Self.rescansOnFolderChangeKey)
            restartFolderMonitor()
        }
    }
    /// Standard: Duplikate nur innerhalb desselben gespeicherten Orts vergleichen.
    var compareDuplicatesAcrossLocations: Bool {
        didSet { UserDefaults.standard.set(compareDuplicatesAcrossLocations, forKey: Self.compareDuplicatesAcrossLocationsKey) }
    }
    /// Standard aus. Nur die Anzeige: Gesucht wird nach jedem Scan, auch für „Nur Duplikate“.
    var showsDuplicateBadges: Bool {
        didSet { UserDefaults.standard.set(showsDuplicateBadges, forKey: Self.showsDuplicateBadgesKey) }
    }
    var automaticUpdateChecksEnabled: Bool {
        didSet { UserDefaults.standard.set(automaticUpdateChecksEnabled, forKey: Self.automaticUpdateChecksEnabledKey) }
    }
    var updateReleaseChannel: UpdateReleaseChannel {
        didSet {
            UserDefaults.standard.set(updateReleaseChannel.rawValue, forKey: Self.updateReleaseChannelKey)
            availableUpdate = nil
            updateCheckStatusMessage = nil
        }
    }

    private(set) var recentScanRoots: [URL] = []

    /// Die Erststart-Hilfe wird nur angezeigt, solange noch kein lokaler
    /// Katalog oder Schnellzugriffs-Ort in FileAtlas hinterlegt ist.
    var hasUserContent: Bool {
        !scanRoots.isEmpty
            || !recentScanRoots.isEmpty
            || !entries.isEmpty
            || indexedEntriesByRootPath.values.contains { !$0.isEmpty }
    }

    var extensionTags: [String: Set<FileTag>] = [:] {
        didSet { recomputeDisplayedEntries() }
    }
    var customTags: [FileTag] = []
    private(set) var lastAutoRescanMessage: String? = nil
    private(set) var autoScanLaunchMessage: String? = nil
    var availableUpdate: AvailableUpdate? = nil
    var isCheckingForUpdates = false
    var updateCheckStatusMessage: String? = nil

    var knownFilterScopeFolders: [URL] {
        var folders = scanRoots + recentScanRoots
        var seen = Set<String>()
        folders.removeAll { url in
            !seen.insert(Self.normalizedPath(for: url)).inserted
        }
        return folders
    }

    // MARK: - Presets

    var presets: [FilterPreset] = [] {
        didSet { recomputeDisplayedEntries() }
    }
    var activeFilterSets = ActiveFilterSets() {
        didSet {
            guard activeFilterSets != oldValue else { return }
            persistActiveFilterSets()
            recomputeDisplayedEntries()
        }
    }

    var restoreActiveFilterOnLaunch: Bool {
        didSet {
            UserDefaults.standard.set(restoreActiveFilterOnLaunch, forKey: Self.restoreActiveFilterOnLaunchKey)
            persistActiveFilterSets()
        }
    }

    // MARK: - Intelligente Sammlungen

    var smartCollections: [SmartCollection] = []
    var activeSmartCollectionID: SmartCollection.ID? = nil {
        didSet { recomputeDisplayedEntries() }
    }

    // MARK: - Übersprungene Ordnernamen

    /// Ordnernamen, die der Scanner als einzelnen Eintrag behandelt (nicht rekursiv).
    var skippedFolderNames: [String] {
        didSet { UserDefaults.standard.set(skippedFolderNames, forKey: Self.skippedFoldersKey) }
    }

    private static let skippedFoldersKey = "FileAtlas.skippedFolders"
    private static let skippedFoldersMigrationKey = "FileAtlas.skippedFoldersMigrationVersion"
    private static let rowDensityKey = "FileAtlas.rowDensity"
    private static let iconDisplayModeKey = "FileAtlas.iconDisplayMode"
    private static let autoScanOnLaunchModeKey = "FileAtlas.autoScanOnLaunchMode"
    private static let rescansOnFolderChangeKey = "FileAtlas.rescansOnFolderChange"
    private static let showsDuplicateBadgesKey = "FileAtlas.showsDuplicateBadges"
    private static let compareDuplicatesAcrossLocationsKey = "FileAtlas.compareDuplicatesAcrossLocations"
    private static let cachedRootPathsOnQuitKey = "FileAtlas.cachedRootPathsOnQuit"
    private static let recentScanRootsKey = "FileAtlas.recentScanRoots"
    private static let automaticUpdateChecksEnabledKey = "FileAtlas.automaticUpdateChecksEnabled"
    private static let updateReleaseChannelKey = "FileAtlas.updateReleaseChannel"
    private static let restoreActiveFilterOnLaunchKey = "FileAtlas.restoreActiveFilterOnLaunch"
    private nonisolated static let searchDebounceDelay: Duration = .milliseconds(150)
    private nonisolated static let scanPublishInterval: Duration = .milliseconds(250)
    private nonisolated static let scanDisplayRefreshInterval: Duration = .seconds(1)
    /// Mehr geänderte Zeilen vergleicht SwiftUI zu langsam, bei 300.000 dauert es Minuten.
    private nonisolated static let largeListThreshold = 2_000
    /// So viele Zeilen zeigt die Liste während eines Scans, danach wieder alle.
    nonisolated static let scanDisplayLimit = 5_000
    /// Nach jeder Aktualisierung bleibt die Oberfläche mindestens so viel länger frei.
    private nonisolated static let scanDisplayPauseFactor = 4
    /// Bei neuen Default-Einträgen erhöhen, damit die Migration erneut läuft.
    private static let skippedFoldersMigrationVersion = 1
    static let defaultSkippedFolders = ["node_modules", ".git", "Firmware", "Cache", "Caches", ".Trashes", "__MACOSX"]

    func addSkippedFolder(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty,
              !skippedFolderNames.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame })
        else { return }
        skippedFolderNames.append(n)
    }

    func removeSkippedFolder(_ name: String) {
        skippedFolderNames.removeAll { $0 == name }
    }

    /// Öffnet einen Finder-Dialog und übernimmt die **Namen** der gewählten Ordner
    /// (nicht den Pfad) in die Ignored-Liste.
    func addSkippedFoldersViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = appText("Add")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            addSkippedFolder(url.lastPathComponent)
        }
    }

    // MARK: - Auswahl

    var selection: Set<FileEntry.ID> = []

    var selectedEntry: FileEntry? {
        guard !selection.isEmpty else { return nil }
        return displayedEntries.first { selection.contains($0.id) }
            ?? displayedEntries.first { $0.id == selection.first }
    }

    func backupEntries(fallback: FileEntry) -> [FileEntry] {
        let selected = displayedEntries.filter { selection.contains($0.id) }
        let candidates = selected.contains(where: { $0.id == fallback.id }) ? selected : [fallback]
        return removingNestedBackupEntries(from: candidates)
    }

    func batchRenameEntries(fallback: FileEntry) -> [FileEntry] {
        let selected = displayedEntries.filter { selection.contains($0.id) }
        let candidates = selected.contains(where: { $0.id == fallback.id }) ? selected : [fallback]
        return removingNestedBackupEntries(from: candidates)
    }

    var selectedBatchRenameEntries: [FileEntry] {
        guard !selection.isEmpty else { return [] }
        return removingNestedBackupEntries(from: displayedEntries.filter { selection.contains($0.id) })
    }

    func applyBatchRename(_ plans: [BatchRenamePlan]) async -> BatchRenameResult {
        guard BatchRenamePlanner.validationError(for: plans) == nil else {
            return BatchRenameExecutor.apply(plans)
        }

        suppressAutoRescanForPreview()
        let accessRoots = Set(plans.map { securityScopedAccessRoot(for: $0.source) })
        let accessedRoots = accessRoots.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for root in accessedRoots {
                root.stopAccessingSecurityScopedResource()
            }
        }

        // Vor dem Umbenennen ermitteln, solange die alten Pfade noch existieren.
        let affectedRoots = rootsToRescan(afterRenaming: plans)
        let result = await Task.detached { BatchRenameExecutor.apply(plans) }.value
        if result.renamedCount > 0 {
            selection = []
            // Ein laufender Scan kann die alten Namen schon gelesen haben und beginnt deshalb neu.
            let interruptedRoots = isScanning ? scanningRoots : []
            stopScan()
            startScan(roots: deduplicatedRoots(interruptedRoots + affectedRoots), keepsSelectedLocation: true)
        }
        return result
    }

    /// Nur die Orte, in denen umbenannt wird. Der Duplikatvergleich über alle Orte braucht alle gespeicherten.
    private func rootsToRescan(afterRenaming plans: [BatchRenamePlan]) -> [URL] {
        func isAffected(_ root: URL) -> Bool {
            plans.contains { Self.isPath($0.source, inside: root) || Self.isPath(root, inside: $0.source) }
        }
        var roots = compareDuplicatesAcrossLocations ? scanRoots : scanRoots.filter(isAffected)
        // Schnellzugriff und geöffnete Unterordner haben einen eigenen Stand mit den alten Namen.
        // Kurze Pfade zuerst: Was in einem neu gescannten Ort liegt, ergibt sich aus diesem.
        for path in indexedEntriesByRootPath.keys.sorted(by: { $0.count < $1.count }) {
            let root = urlForStoredRootPath(path)
            guard !isSavedLocation(root), isAffected(root) else { continue }
            if roots.contains(where: { Self.isPath(root, inside: $0) }) {
                indexedEntriesByRootPath.removeValue(forKey: path)
            } else {
                roots.append(root)
            }
        }
        return roots.isEmpty ? scanRoots : roots
    }

    private func isSavedLocation(_ root: URL) -> Bool {
        scanRoots.contains { sameFilePath($0, root) }
    }

    private func removingNestedBackupEntries(from entries: [FileEntry]) -> [FileEntry] {
        let selectedFolders = Set(entries.filter(\.isDirectory).map(\.pathKey))
        return entries.filter { entry in
            let parent = entry.path.deletingLastPathComponent().path(percentEncoded: false)
            return !Self.isPath(parent, coveredBy: selectedFolders)
        }
    }

    var isSearchAllFoldersActive: Bool {
        searchAllFolders && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Snapshots / Vergleich

    var currentDiff: SnapshotDiff? = nil
    var latestScanSummary: ScanChangeSummary? = nil

    // MARK: - Regeln

    var alertRules: [AlertRule] = []
    var latestAlertRuleMatches: [AlertRuleMatch] = []
    var isAlertRuleBannerDismissed = false

    // MARK: - Aufräumwarteschlange

    var cleanupQueue: [FileEntry] = []
    var cleanupResultMessage: String? = nil

    // MARK: - Abhängigkeiten

    private let engine = IndexEngine()
    let snapshotStore = SnapshotStore()
    private let savedLocationStore = SavedLocationStore()
    private var searchDebounceTask: Task<Void, Never>? = nil
    private var scanTask: Task<Void, Never>? = nil
    private var scanningRoots: [URL] = []
    private var autoScanLaunchTask: Task<Void, Never>? = nil
    private var didStartAutoScanOnLaunch = false
    var didScheduleUpdateCheckOnLaunch = false
    private(set) var folderMonitor: FolderChangeMonitor? = nil
    private var pendingAutoRescanTask: Task<Void, Never>? = nil
    private var suppressAutoRescanUntil: Date? = nil

    // MARK: - Init

    init() {
        let defaults = UserDefaults.standard
        self.rowDensity = defaults.string(forKey: Self.rowDensityKey).flatMap(FileRowDensity.init(rawValue:)) ?? .normal
        self.iconDisplayMode = defaults.string(forKey: Self.iconDisplayModeKey)
            .flatMap(IconDisplayMode.init(rawValue:)) ?? .real
        self.autoScanOnLaunchMode = defaults.string(forKey: Self.autoScanOnLaunchModeKey)
            .flatMap(AutoScanOnLaunchMode.init(rawValue:)) ?? .off
        self.rescansOnFolderChange = defaults.bool(forKey: Self.rescansOnFolderChangeKey)
        self.compareDuplicatesAcrossLocations = defaults.bool(forKey: Self.compareDuplicatesAcrossLocationsKey)
        self.showsDuplicateBadges = defaults.bool(forKey: Self.showsDuplicateBadgesKey)
        self.automaticUpdateChecksEnabled = defaults.object(forKey: Self.automaticUpdateChecksEnabledKey) as? Bool ?? true
        self.updateReleaseChannel = defaults.string(forKey: Self.updateReleaseChannelKey)
            .flatMap(UpdateReleaseChannel.init(rawValue:)) ?? .betaAndFinal
        self.restoreActiveFilterOnLaunch = defaults.object(forKey: Self.restoreActiveFilterOnLaunchKey) as? Bool ?? false

        if let stored = defaults.stringArray(forKey: Self.skippedFoldersKey) {
            // Einmalige Migration: fehlende Default-Einträge ergänzen.
            if defaults.integer(forKey: Self.skippedFoldersMigrationKey) < Self.skippedFoldersMigrationVersion {
                var merged = stored
                for def in Self.defaultSkippedFolders
                where !merged.contains(where: { $0.caseInsensitiveCompare(def) == .orderedSame }) {
                    merged.append(def)
                }
                self.skippedFolderNames = merged
                defaults.set(merged, forKey: Self.skippedFoldersKey)
                defaults.set(Self.skippedFoldersMigrationVersion, forKey: Self.skippedFoldersMigrationKey)
            } else {
                self.skippedFolderNames = stored
            }
        } else {
            // Erstinstallation: Defaults setzen, Migration als erledigt markieren.
            self.skippedFolderNames = Self.defaultSkippedFolders
            defaults.set(Self.skippedFoldersMigrationVersion, forKey: Self.skippedFoldersMigrationKey)
        }

        // Bestehende Liste bereinigen: trimmen, Leereinträge & Duplikate entfernen.
        let cleaned = Self.sanitize(skippedFolderNames)
        if cleaned != skippedFolderNames {
            skippedFolderNames = cleaned                 // löst didSet → persistiert
        }

        if ProcessInfo.processInfo.arguments.contains("-uiTestTagPopover") {
            installTagPopoverTestFixture()
            return
        }

        loadPresets()
        if restoreActiveFilterOnLaunch {
            let savedIDs = defaults.stringArray(forKey: Self.activePresetIDsKey)
                ?? defaults.string(forKey: Self.legacyActivePresetIDKey).map { [$0] }
                ?? []
            setActivePresets(savedIDs.compactMap(FilterPreset.ID.init(uuidString:)))
        }
        restoreSavedLocations()
        restartFolderMonitor()
        loadRecentScanRoots()
        loadCustomTags()
        loadExtensionTags()
        loadAlertRules()
        loadSmartCollections()
        loadCachedUpdateResult()
    }

    private func installTagPopoverTestFixture() {
        let root = URL(fileURLWithPath: "/tmp/FileAtlasUITests", isDirectory: true)
        let now = Date()
        entries = [
            FileEntry(name: "Sample Video.mkv", path: root.appendingPathComponent("Sample Video.mkv"), size: 1_048_576, created: now, modified: now, fileExtension: "mkv", isDirectory: false),
            FileEntry(name: "Sample Folder", path: root.appendingPathComponent("Sample Folder", isDirectory: true), size: 0, created: now, modified: now, fileExtension: "", isDirectory: true),
        ]
    }

    /// Trimmt Einträge, verwirft Leere und entfernt case-insensitive Duplikate.
    private static func sanitize(_ names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in names {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    // MARK: - Abgeleitete Liste (gefiltert + sortiert)

    private func scheduleSearchRecompute() {
        searchDebounceTask?.cancel()
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: Self.searchDebounceDelay)
            guard !Task.isCancelled else { return }
            self?.recomputeDisplayedEntries()
        }
    }

    private var displaysAllIndexedRoots: Bool {
        (searchAllFolders && !searchText.trimmingCharacters(in: .whitespaces).isEmpty)
            || activeSmartCollection != nil
    }

    /// - Parameter presorted: Dieselben Dateien wie `entries`, schon im Hintergrund sortiert.
    ///   Das Sortieren einer sortierten Liste kostet kaum Zeit.
    func recomputeDisplayedEntries(presorted: [FileEntry]? = nil) {
        displayedSourceCount = entries.count
        let coversAllLocations = displaysAllIndexedRoots
        let source = coversAllLocations ? entriesAcrossIndexedRoots() : presorted ?? entries
        allLocationsFileCount = coversAllLocations ? source.count { !$0.isDirectory } : nil
        showEntries(displayFiltered(source)
            .sorted(by: Self.comparator(for: sortField, direction: sortDirection)))
    }

    private func showEntries(_ newEntries: [FileEntry]) {
        if Self.changedRowCount(from: displayedEntries, to: newEntries) > Self.largeListThreshold {
            displayedListID &+= 1
        }
        if withheldScanCount > 0 {
            withheldScanCount = 0
            withheldFileCount = 0
            withheldScanSize = 0
        }
        displayedEntries = newEntries
    }

    /// Zeilen zwischen dem gleichen Anfang und dem gleichen Ende beider Listen.
    nonisolated static func changedRowCount(from old: [FileEntry], to new: [FileEntry]) -> Int {
        let shorter = min(old.count, new.count)
        var start = 0
        while start < shorter, old[start].id == new[start].id { start += 1 }
        var end = 0
        while end < shorter - start, old[old.count - 1 - end].id == new[new.count - 1 - end].id { end += 1 }
        return max(old.count, new.count) - start - end
    }

    /// Hängt während eines Scans nur die neuen Dateien an. Sortiert wird am Ende.
    private func appendNewEntriesToDisplay() {
        // Hier zählt auch der frühere Stand anderer Orte, Anhängen ergäbe doppelte Zeilen.
        guard !displaysAllIndexedRoots, displayedSourceCount <= entries.count else {
            recomputeDisplayedEntries()
            return
        }
        let newEntries = displayFiltered(Array(entries[displayedSourceCount...]))
        displayedSourceCount = entries.count
        let shown = newEntries.prefix(max(0, Self.scanDisplayLimit - displayedEntries.count))
        if !shown.isEmpty { displayedEntries.append(contentsOf: shown) }
        let withheld = newEntries.dropFirst(shown.count)
        if !withheld.isEmpty {
            withheldScanCount += withheld.count
            withheldFileCount += withheld.count { !$0.isDirectory }
            withheldScanSize += withheld.reduce(0) { $0 + $1.size }
        }
    }

    private func displayFiltered(_ source: [FileEntry]) -> [FileEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        let usesAllIndexedRoots = displaysAllIndexedRoots
        var list = source

        if let selectedScanRoot, !usesAllIndexedRoots {
            list = Self.entries(list, inside: [selectedScanRoot])
        }

        if usesAllIndexedRoots {
            list = filteredByOwnLocation(list)
        } else {
            let filter = activeFilter(for: selectedScanRoot)
            if !filter.isEmpty {
                list = list.filter { filter.allows($0) }
            }
        }
        if let collection = activeSmartCollection {
            let now = Date()
            list = list.filter { collection.contains($0, tags: tags(for: $0), now: now) }
        }
        if showOnlyDuplicates {
            list = list.filter { $0.isDuplicate }
        }
        if let selectedTagFilter {
            list = list.filter { tags(for: $0).contains(selectedTagFilter) }
        }

        if !trimmed.isEmpty {
            if let q = SizeQuery.parse(trimmed) {
                list = list.filter { q.matches($0.size) }
            } else {
                let needle = trimmed.lowercased()
                let ext = FilterPreset.normalize(trimmed)
                list = list.filter {
                    $0.name.lowercased().contains(needle)
                        || FilterPreset.normalize($0.fileExtension) == ext
                }
            }
        }

        if let from = dateFrom {
            let start = Calendar.current.startOfDay(for: from)
            list = list.filter { $0.modified >= start }
        }
        if let to = dateTo {
            // Der gewählte Tag zählt ganz.
            let day = Calendar.current.startOfDay(for: to)
            let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? to
            list = list.filter { $0.modified < end }
        }

        return list
    }

    /// Bei Treffern aus allen Orten gelten für jede Datei die Filtersets ihres eigenen Orts.
    private func filteredByOwnLocation(_ list: [FileEntry]) -> [FileEntry] {
        guard !activeFilterSets.ids.isEmpty else { return list }
        let roots = indexedSearchRootPaths()
            .sorted { $0.count > $1.count }
            .map { (path: $0, filter: activeFilter(for: URL(fileURLWithPath: $0, isDirectory: true))) }
        let fallback = activeFilter(for: nil)
        return list.filter { entry in
            let path = entry.locationPath
            let filter = roots.first { Self.normalizedPath(path, isInsideNormalizedPath: $0.path) }?.filter ?? fallback
            return filter.isEmpty || filter.allows(entry)
        }
    }

    func entriesAcrossIndexedRoots() -> [FileEntry] {
        var seen = Set<String>()
        var result: [FileEntry] = []

        for cachedEntries in indexedEntriesByRootPath.values {
            for entry in cachedEntries where seen.insert(entry.locationPath).inserted {
                result.append(entry)
            }
        }

        for entry in entries where seen.insert(entry.locationPath).inserted {
            result.append(entry)
        }

        return result
    }

    func searchLocationDescription(for entry: FileEntry) -> String? {
        guard isSearchAllFoldersActive else { return nil }

        let entryPath = entry.locationPath
        guard let rootPath = indexedSearchRootPaths()
            .sorted(by: { $0.count > $1.count })
            .first(where: { Self.normalizedPath(entryPath, isInsideNormalizedPath: $0) })
        else { return nil }

        let rootName = URL(fileURLWithPath: rootPath).lastPathComponent
        let relativePath = entryPath == rootPath
            ? ""
            : String(entryPath.dropFirst(rootPath.count + 1))
        let folderPath = (relativePath as NSString).deletingLastPathComponent

        if folderPath.isEmpty || folderPath == "." {
            return rootName
        }
        return "\(rootName)/\(folderPath)"
    }

    private func indexedSearchRootPaths() -> [String] {
        var paths = Array(indexedEntriesByRootPath.keys)
        paths.append(contentsOf: scanRoots.map { Self.normalizedPath(for: $0) })
        paths.append(contentsOf: recentScanRoots.map { Self.normalizedPath(for: $0) })
        if let selectedScanRoot {
            paths.append(Self.normalizedPath(for: selectedScanRoot))
        }

        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    /// Bei gleichem Wert entscheidet der Name, unabhängig von der Richtung immer aufsteigend.
    private nonisolated static func comparator(
        for field: SortField,
        direction: SortDirection
    ) -> @Sendable (FileEntry, FileEntry) -> Bool {
        let wanted: ComparisonResult = direction == .ascending ? .orderedAscending : .orderedDescending
        return { first, second in
            let result = compare(first, second, by: field)
            guard result == .orderedSame, field != .name else { return result == wanted }
            return compare(first, second, by: .name) == .orderedAscending
        }
    }

    private nonisolated static func compare(
        _ first: FileEntry, _ second: FileEntry, by field: SortField
    ) -> ComparisonResult {
        func order<Value: Comparable>(_ a: Value, _ b: Value) -> ComparisonResult {
            a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending
        }
        switch field {
        case .name:     return first.name.localizedStandardCompare(second.name)
        case .size:     return order(first.size, second.size)
        case .modified: return order(first.modified, second.modified)
        case .created:  return order(first.created, second.created)
        case .type:
            // Wie in der Spalte „Art“: Ordner bilden eine Gruppe, Groß- und Kleinschreibung zählt nicht.
            if first.isDirectory != second.isDirectory {
                return first.isDirectory ? .orderedAscending : .orderedDescending
            }
            if first.isDirectory || first.fileExtension == second.fileExtension { return .orderedSame }
            return first.fileExtension.caseInsensitiveCompare(second.fileExtension)
        }
    }

    /// Sortiert die Liste im Hintergrund neu, damit die App auch bei vielen Dateien bedienbar bleibt.
    func sort(by field: SortField, direction: SortDirection) {
        guard field != sortField || direction != sortDirection else { return }
        sortField = field
        sortDirection = direction
        showSortedInBackground(entriesBeingSorted ?? displayedEntries)
    }

    private func showSortedInBackground(_ source: [FileEntry]) {
        sortTask?.cancel()
        entriesBeingSorted = source
        let field = sortField
        let direction = sortDirection
        let revision = displayedEntriesRevision
        sortTask = Task { [weak self] in
            let sorted = await Self.sorted(source, by: field, direction: direction)
            // Hat sich die Liste inzwischen geändert, wurde sie dabei schon neu sortiert.
            // Während eines Scans geschieht das am Ende.
            guard let self, !Task.isCancelled, self.displayedEntriesRevision == revision else { return }
            self.showEntries(sorted)
        }
    }

    @concurrent
    private nonisolated static func sorted(
        _ entries: [FileEntry], by field: SortField, direction: SortDirection
    ) async -> [FileEntry] {
        entries.sorted(by: comparator(for: field, direction: direction))
    }

    // MARK: - Statistik

    /// Dateien im Index. Ordner stehen als eigene Zeilen in der Liste, zählen hier aber nicht mit.
    var fileCount: Int { allLocationsFileCount ?? entries.count { !$0.isDirectory } }
    var matchCount: Int { displayedEntries.count { !$0.isDirectory } + withheldFileCount }
    var totalSize: Int64 { displayedEntries.reduce(withheldScanSize) { $0 + $1.size } }
    var duplicateCount: Int { entries.filter { $0.isDuplicate }.count }
    var displayedDuplicateCount: Int { displayedEntries.filter { $0.isDuplicate }.count }
    var cleanupQueueSize: Int64 { cleanupQueue.reduce(0) { $0 + $1.size } }
    var hasExportableContent: Bool { currentDiff != nil || !entries.isEmpty }
    var hasActiveDisplayFilter: Bool {
        return !activeFilter(for: selectedScanRoot).isEmpty
            || showOnlyDuplicates
            || activeSmartCollection != nil
            || selectedTagFilter != nil
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || dateFrom != nil
            || dateTo != nil
    }

    /// Zeigt wieder alle Dateien. Filtersets werden nur ausgeschaltet, nicht gelöscht.
    func clearDisplayFilters() {
        searchText = ""
        showOnlyDuplicates = false
        selectedTagFilter = nil
        activeSmartCollectionID = nil
        dateFrom = nil
        dateTo = nil
        setActivePresets([])
        recomputeDisplayedEntries()
    }

    // MARK: - Ordnerauswahl

    func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = appText("Add")
        guard panel.runModal() == .OK else { return }

        for url in panel.urls where !scanRoots.contains(where: { sameFilePath($0, url) }) {
            scanRoots.append(url)
            savedLocationStore.add(url)
        }
        restartFolderMonitor()
    }

    func removeRoot(_ url: URL) {
        scanRoots.removeAll { sameFilePath($0, url) }
        let wasSelected = selectedScanRoot.map { sameFilePath($0, url) } == true
        if wasSelected { selectedScanRoot = nil }
        indexedEntriesByRootPath.removeValue(forKey: Self.normalizedPath(for: url))
        persistCachedRootPathsForAutoScan()
        removeRecentScanRoot(url)
        savedLocationStore.remove(url)
        // Dateien des Orts ausblenden, außer sie gehören auch zu einem verbliebenen Ort.
        let remainingRoots = indexedSearchRootPaths()
        let removedPath = Self.normalizedPath(for: url)
        func isStillCovered(_ path: String) -> Bool {
            guard Self.normalizedPath(path, isInsideNormalizedPath: removedPath) else { return true }
            return remainingRoots.contains { Self.normalizedPath(path, isInsideNormalizedPath: $0) }
        }
        let remainingEntries = entries.filter { isStillCovered($0.locationPath) }
        if remainingEntries.count != entries.count { entries = remainingEntries }
        // War nur dieser Ort geladen, die schon gescannten übrigen Orte zeigen.
        if wasSelected, !isScanning { entries = entriesAcrossIndexedRoots() }
        scanErrors.removeAll { !isStillCovered(Self.normalizedPath(for: URL(fileURLWithPath: $0.path))) }
        // Der entfernte Ordner darf keinen Neuscan der übrigen mehr auslösen.
        if folderMonitor != nil { restartFolderMonitor() }
    }

    func locationStats(for root: URL) -> LocationStats? {
        // Das fortlaufende Ermitteln von Treffer- und Gesamtzahlen würde den
        // wachsenden Index wiederholt auf dem Main Actor durchlaufen. Während
        // des Scans wird deshalb bewusst keine Ortsstatistik berechnet.
        guard !isScanning else { return nil }

        let key = Self.normalizedPath(for: root)
        let currentEntryCount = entries.count
        let currentFilter = activeFilter(for: root)

        if let cached = cachedLocationStats[key], cached.filter == currentFilter {
            if cached.entryCount == currentEntryCount {
                return cached.values
            }
        }

        let indexed = indexedEntries(for: root)
        guard !indexed.isEmpty else { return nil }

        let isFiltered = !currentFilter.isEmpty
        let visible = isFiltered ? indexed.filter { currentFilter.allows($0) } : indexed

        let values = LocationStats(
            visibleCount: visible.count { !$0.isDirectory },
            totalCount: indexed.count { !$0.isDirectory },
            totalSize: indexed.reduce(0) { $0 + $1.size },
            isFiltered: isFiltered
        )
        cachedLocationStats[key] = CachedLocationStats(
            values: values,
            entryCount: currentEntryCount,
            filter: currentFilter
        )
        return values
    }

    func openSelectedEntry() {
        guard let selectedEntry else { return }
        NSWorkspace.shared.open(selectedEntry.path)
    }

    func revealSelectedEntryInFinder() {
        guard let selectedEntry else { return }
        NSWorkspace.shared.activateFileViewerSelecting([selectedEntry.path])
    }

    func quickLookSelectedEntry() {
        guard let selectedEntry else { return }
        suppressAutoRescanForPreviewActivity()
        QuickLookPresenter.shared.present(selectedEntry.path, accessURL: securityScopedAccessRoot(for: selectedEntry.path))
    }

    func suppressAutoRescanForPreviewActivity() {
        suppressAutoRescanForPreview()
    }

    func startRecentScan(root: URL) {
        let scopedRoot = scanRoots.first { sameFilePath($0, root) } ?? root
        selectOrScanRoot(scopedRoot)
    }

    func selectOrScanRoot(_ root: URL) {
        let key = Self.normalizedPath(for: root)
        if let cachedEntries = indexedEntriesByRootPath[key], !cachedEntries.isEmpty {
            showIndexedEntries(cachedEntries, for: root)
        } else {
            let currentEntries = indexedEntries(for: root)
            if currentEntries.isEmpty {
                startScan(roots: [root])
            } else {
                indexedEntriesByRootPath[key] = currentEntries
                showIndexedEntries(currentEntries, for: root)
            }
        }
    }

    private func showIndexedEntries(_ indexedEntries: [FileEntry], for root: URL) {
        isUpdatingSelectionEntries = true
        // Keep the complete in-memory index when changing locations. Replacing it
        // with one root's entries made the next location depend on stale fallback data.
        let allIndexedEntries = entriesAcrossIndexedRoots()
        entries = allIndexedEntries.isEmpty ? indexedEntries : allIndexedEntries
        selectedScanRoot = root
        isUpdatingSelectionEntries = false
        selection = []
        currentDiff = nil
        // Kurze Listen erscheinen sofort, lange würden beim Sortieren die App anhalten.
        let shown = displayFiltered(entries)
        guard !displaysAllIndexedRoots, shown.count > Self.largeListThreshold else {
            recomputeDisplayedEntries()
            return
        }
        allLocationsFileCount = nil
        displayedSourceCount = entries.count
        showSortedInBackground(shown)
    }

    func rescanSelectedRoot() {
        if let selectedScanRoot {
            startScan(roots: [selectedScanRoot])
        } else {
            startScan()
        }
    }

    func addRecentScanRoot(_ root: URL) {
        rememberRecentScanRoots([root])
    }

    func isRecentScanRoot(_ root: URL) -> Bool {
        recentScanRoots.contains { sameFilePath($0, root) }
    }

    func removeRecentScanRoot(_ root: URL) {
        recentScanRoots.removeAll { sameFilePath($0, root) }
        persistRecentScanRoots()
        if !scanRoots.contains(where: { sameFilePath($0, root) }) {
            savedLocationStore.remove(root)
        }
    }

    func clearAutoRescanMessage() {
        lastAutoRescanMessage = nil
    }

    func clearIndexCache() {
        DuplicateHashCache.remove()
        indexedEntriesByRootPath.removeAll()
        isUpdatingSelectionEntries = true
        entries = []
        selectedScanRoot = nil
        displayedEntries = []
        isUpdatingSelectionEntries = false
        selection = []
        currentDiff = nil
        persistCachedRootPathsForAutoScan()
    }

    private func rememberRecentScanRoots(_ roots: [URL]) {
        var combined = roots + recentScanRoots
        var seen = Set<String>()
        combined.removeAll { url in
            let key = Self.normalizedPath(for: url)
            return !seen.insert(key).inserted
        }
        recentScanRoots = Array(combined.prefix(5))
        persistRecentScanRoots()
    }

    private func sameFilePath(_ lhs: URL, _ rhs: URL) -> Bool {
        Self.normalizedPath(for: lhs) == Self.normalizedPath(for: rhs)
    }

    nonisolated static func normalizedPath(for url: URL) -> String {
        url.resolvedLocationPath
    }

    private static func displayPath(for url: URL) -> String {
        var path = url.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    private func indexedEntries(for root: URL) -> [FileEntry] {
        let key = Self.normalizedPath(for: root)
        if let cachedEntries = indexedEntriesByRootPath[key], !cachedEntries.isEmpty {
            return cachedEntries
        }
        if let cachedEntries = indexedEntriesFromCoveringRoot(for: root, normalizedPath: key) {
            return cachedEntries
        }
        return Self.entries(entries, inside: [root])
    }

    /// Alles in einem Ordner der Liste, auch wenn er zu einem anderen als dem gewählten Ort gehört.
    func contents(of folder: FileEntry) -> [FileEntry] {
        indexedEntries(for: folder.path).filter { $0.id != folder.id }
    }

    private func indexedEntriesFromCoveringRoot(for root: URL, normalizedPath rootPath: String) -> [FileEntry]? {
        let displayRootPath = Self.displayPath(for: root)
        let coveringCaches = indexedEntriesByRootPath
            .filter { cachedRootPath, cachedEntries in
                !cachedEntries.isEmpty && Self.normalizedPath(rootPath, isInsideNormalizedPath: cachedRootPath)
            }
            .sorted { $0.key.count > $1.key.count }

        for (_, cachedEntries) in coveringCaches {
            let matchingEntries = cachedEntries.filter {
                Self.path($0.pathKey, isInsidePath: displayRootPath)
            }
            if !matchingEntries.isEmpty {
                return matchingEntries
            }
        }

        return nil
    }

    static func isPath(_ url: URL, inside root: URL) -> Bool {
        let path = normalizedPath(for: url)
        let rootPath = normalizedPath(for: root)
        return normalizedPath(path, isInsideNormalizedPath: rootPath)
    }

    nonisolated static func normalizedPath(_ path: String, isInsideNormalizedPath rootPath: String) -> Bool {
        path == rootPath || path.hasPrefix(rootPath + "/")
    }

    /// Dateien in mindestens einem der Orte. Die Orte werden nur einmal aufgelöst.
    nonisolated static func entries(_ entries: [FileEntry], inside roots: [URL]) -> [FileEntry] {
        let rootPaths = roots.map { root in
            let path = normalizedPath(for: root)
            return (path: path, prefix: path + "/")
        }
        return entries.filter { entry in
            let path = entry.locationPath
            return rootPaths.contains { path.hasPrefix($0.prefix) || path == $0.path }
        }
    }

    private static func path(_ path: String, isInsidePath rootPath: String) -> Bool {
        return path == rootPath || path.hasPrefix(rootPath + "/")
    }

    func filterScopePath(for url: URL) -> String {
        Self.normalizedPath(for: url)
    }

    func securityScopedAccessRoot(for url: URL) -> URL {
        scanRoots.first { Self.isPath(url, inside: $0) } ?? url
    }

    private func loadRecentScanRoots() {
        let paths = UserDefaults.standard.stringArray(forKey: Self.recentScanRootsKey) ?? []
        recentScanRoots = paths.map { URL(fileURLWithPath: $0) }
    }

    private func persistRecentScanRoots() {
        UserDefaults.standard.set(recentScanRoots.map { $0.path(percentEncoded: false) }, forKey: Self.recentScanRootsKey)
    }

    // MARK: - Scannen

    func startAutoScanOnLaunchIfNeeded() {
        guard !didStartAutoScanOnLaunch else { return }
        didStartAutoScanOnLaunch = true

        let roots = autoScanLaunchRoots()
        guard autoScanOnLaunchMode != .off, !roots.isEmpty else { return }

        // "Zuletzt zwischengespeicherte Ordner wiederherstellen" bedeutet,
        // dass der zuletzt gespeicherte Index sofort angezeigt wird. Ein
        // erneuter Dateisystem-Scan ist in diesem Modus ausdrücklich nicht
        // erforderlich und würde den Start unnötig blockieren.
        if autoScanOnLaunchMode == .restoreCached {
            restoreCachedIndex(for: roots)
            return
        }

        autoScanLaunchTask?.cancel()
        autoScanLaunchTask = Task { [weak self] in
            guard let self else { return }
            let total = roots.count

            for (index, root) in roots.enumerated() {
                guard !Task.isCancelled else { break }

                while self.isScanning && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                guard !Task.isCancelled else { break }

                self.autoScanLaunchMessage = String(
                    format: appText("Scanning folder %lld of %lld…"),
                    index + 1,
                    total
                )
                self.startScan(roots: [root])

                while self.isScanning && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }

            guard !Task.isCancelled else { return }
            self.autoScanLaunchMessage = nil
            self.autoScanLaunchTask = nil
        }
    }

    private func restoreCachedIndex(for roots: [URL]) {
        let snapshots = snapshotStore.loadAll()
        var restoredByRoot: [String: [FileEntry]] = [:]
        for root in roots {
            let rootPath = Self.normalizedPath(for: root)
            guard let snapshot = SnapshotStore.latestSnapshot(for: root, from: snapshots) else { continue }
            // Gespeicherte Scans enthalten den aufgelösten Pfad nicht, hier einmal nachholen.
            let restored = snapshot.entries.map { entry in
                var entry = entry
                entry.resolvedPath = entry.locationPath
                return entry
            }
            let rootEntries = Self.entries(restored, inside: [root])
            if !rootEntries.isEmpty {
                restoredByRoot[rootPath] = rootEntries
            }
        }

        guard !restoredByRoot.isEmpty else { return }
        isUpdatingSelectionEntries = true
        indexedEntriesByRootPath = restoredByRoot
        entries = entriesAcrossIndexedRoots()
        selectedScanRoot = roots.first { restoredByRoot[Self.normalizedPath(for: $0)] != nil }
        isUpdatingSelectionEntries = false
        selection = []
        recomputeDisplayedEntries()
    }

    /// Zeigt nach einer Übernahme die gespeicherten Scans, wenn die App noch leer ist.
    func showStoredScansIfEmpty() {
        guard entries.isEmpty, !isScanning else { return }
        restoreCachedIndex(for: deduplicatedRoots(scanRoots + recentScanRoots))
    }

    func persistCachedRootPathsForAutoScan() {
        let paths = Array(indexedEntriesByRootPath.keys).sorted()
        UserDefaults.standard.set(paths, forKey: Self.cachedRootPathsOnQuitKey)
    }

    private func autoScanLaunchRoots() -> [URL] {
        switch autoScanOnLaunchMode {
        case .off:
            return []
        case .allSavedAndRecent:
            return deduplicatedRoots(scanRoots + recentScanRoots)
        case .restoreCached:
            let storedPaths = UserDefaults.standard.stringArray(forKey: Self.cachedRootPathsOnQuitKey) ?? []
            return deduplicatedRoots(storedPaths.map { urlForStoredRootPath($0) })
        }
    }

    private func urlForStoredRootPath(_ path: String) -> URL {
        let storedURL = URL(fileURLWithPath: path)
        let knownRoots = scanRoots + recentScanRoots
        return knownRoots.first { sameFilePath($0, storedURL) } ?? storedURL
    }

    private func deduplicatedRoots(_ roots: [URL]) -> [URL] {
        var seen = Set<String>()
        return roots.filter { seen.insert(Self.normalizedPath(for: $0)).inserted }
    }

    /// Scannt entweder die übergebenen Orte oder – falls `nil` – alle gespeicherten Orte.
    ///
    /// Mit `keepsSelectedLocation` bleibt der gewählte Ort ausgewählt, z. B. beim automatischen Scan.
    func startScan(
        roots: [URL]? = nil,
        rememberInQuickAccess: Bool = false,
        keepsSelectedLocation: Bool = false
    ) {
        let roots = roots ?? scanRoots
        guard !roots.isEmpty, !isScanning else { return }
        stopScan()
        scanningRoots = roots
        // Beim Scan einzelner Orte bleibt auch die Ansicht aller oder eines anderen Orts erhalten.
        let keepsOtherLocations = keepsSelectedLocation
            && (roots.count < scanRoots.count || !roots.allSatisfy(isSavedLocation))
        displayOrderBeforeScan = displayedEntries.map(\.id)
        // Erst nach dem Leeren neu berechnen, sonst wird die alte Liste noch einmal sortiert.
        isUpdatingSelectionEntries = true
        if !keepsOtherLocations {
            let keptLocation = keepsSelectedLocation
                ? selectedScanRoot.flatMap { selected in roots.contains { Self.isPath(selected, inside: $0) } ? selected : nil }
                : nil
            selectedScanRoot = keptLocation ?? (roots.count == 1 ? roots[0] : nil)
        }

        if rememberInQuickAccess {
            rememberRecentScanRoots(roots)
        }
        restartFolderMonitor()
        isScanning = true
        scanProgressCount = 0
        currentScanPath = ""
        scanErrors = []
        currentDiff = nil
        latestScanSummary = nil
        entries = []
        isUpdatingSelectionEntries = false
        recomputeDisplayedEntries()
        selection = []
        // Robust gegen Leerzeichen/Leereinträge: trimmen, leere verwerfen.
        let skipped = Set(
            skippedFolderNames
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        let engine = engine
        let compareDuplicatesAcrossLocations = compareDuplicatesAcrossLocations
        let snapshotStore = snapshotStore
        let previousScanWork = latestScanWork
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            await previousScanWork?.value
            guard !Task.isCancelled else { return }
            let baselineSnapshots = Self.latestAutomaticSnapshots(for: roots, in: snapshotStore)
            var buffer: [FileEntry] = []
            var pendingEntries: [FileEntry] = []
            var pendingFailures: [ScanFailure] = []
            var failedPaths = Set<String>()
            var latestPath = ""
            var latestCount = 0
            var lastProgress = ContinuousClock.now
            var nextDisplayRefresh = ContinuousClock.now + Self.scanDisplayRefreshInterval

            func publishIfNeeded(force: Bool = false) async {
                let start = ContinuousClock.now
                guard force || start >= nextDisplayRefresh else {
                    guard lastProgress.duration(to: start) >= Self.scanPublishInterval else { return }
                    lastProgress = start
                    await MainActor.run { [weak self] in
                        guard let self, self.isScanning, !Task.isCancelled else { return }
                        self.currentScanPath = latestPath
                        self.scanProgressCount = latestCount
                    }
                    return
                }

                let entriesToPublish = pendingEntries
                pendingEntries.removeAll(keepingCapacity: true)
                let failures = pendingFailures
                pendingFailures.removeAll(keepingCapacity: true)

                await MainActor.run { [weak self] in
                    guard let self, self.isScanning, !Task.isCancelled else { return }
                    self.currentScanPath = latestPath
                    self.scanProgressCount = latestCount
                    if !entriesToPublish.isEmpty {
                        self.isUpdatingSelectionEntries = true
                        self.entries.append(contentsOf: entriesToPublish)
                        self.isUpdatingSelectionEntries = false
                    }
                    if !failures.isEmpty {
                        self.scanErrors.append(contentsOf: failures)
                    }
                    self.appendNewEntriesToDisplay()
                }

                // SwiftUI zeichnet erst nach dem Block. Die Pause zählt ab dem Ende davon und
                // wächst mit der Dauer, damit Klicks auch bei sehr vielen Dateien ankommen.
                try? await Task.sleep(for: .milliseconds(20))
                await MainActor.run {}
                let end = ContinuousClock.now
                lastProgress = end
                nextDisplayRefresh = end + max(
                    Self.scanDisplayRefreshInterval,
                    start.duration(to: end) * Self.scanDisplayPauseFactor
                )
            }

            let scopedRoots = roots.map { ($0, $0.startAccessingSecurityScopedResource()) }
            defer {
                for (url, scoped) in scopedRoots where scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            for await event in engine.scan(roots: roots, skippedFolderNames: skipped) {
                if Task.isCancelled { break }
                switch event {
                case .found(let entry):
                    buffer.append(entry)
                    pendingEntries.append(entry)
                    latestPath = entry.path.path(percentEncoded: false)
                    if !entry.isDirectory { latestCount += 1 }
                    await publishIfNeeded()
                case .progress(let path, _):
                    latestPath = path
                    await publishIfNeeded()
                case .failed(let path, let reason):
                    pendingFailures.append(ScanFailure(
                        path: path,
                        reason: reason,
                        isMissing: !FileManager.default.fileExists(atPath: path)
                    ))
                    failedPaths.insert(Self.normalizedPath(for: URL(fileURLWithPath: path)))
                    await publishIfNeeded()
                case .finished:
                    await publishIfNeeded(force: true)
                }
            }

            guard !Task.isCancelled else { return }
            let detector = DuplicateDetector(hashCacheURL: DuplicateHashCache.defaultURL)
            let marked = compareDuplicatesAcrossLocations
                ? await detector.markDuplicates(in: buffer)
                : await detector.markDuplicates(in: buffer, within: roots)
            guard !Task.isCancelled else { return }

            // Ein nicht erreichbarer Ort ist nicht leer: Sein letzter Stand bleibt gültig.
            let unreachableRoots = roots.filter {
                failedPaths.contains(Self.normalizedPath(for: $0))
                    || !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false))
            }
            let scannedRoots = roots.filter { !unreachableRoots.contains($0) }

            // Aufwendiges vorab im Hintergrund, der Main Actor übernimmt nur das Ergebnis.
            let entriesByRoot = scannedRoots.map { (root: $0, entries: Self.entries(marked, inside: [$0])) }
            let sorting = await MainActor.run { [weak self] in self.map { ($0.sortField, $0.sortDirection) } }
            guard let sorting else { return }
            let presorted = marked.sorted(by: Self.comparator(for: sorting.0, direction: sorting.1))

            let isStored = await MainActor.run { [weak self] in
                // Der Abbruch kann erfolgen, während dieser Block auf den Main Actor wartet.
                guard let self, !Task.isCancelled else { return false }
                let unreachableEntries = unreachableRoots.flatMap {
                    self.indexedEntriesByRootPath[Self.normalizedPath(for: $0)] ?? []
                }
                self.scanProgressCount = latestCount
                if !pendingFailures.isEmpty {
                    self.scanErrors.append(contentsOf: pendingFailures)
                }
                self.isUpdatingSelectionEntries = true
                self.entries = marked + unreachableEntries
                for (root, rootEntries) in entriesByRoot {
                    self.indexedEntriesByRootPath[Self.normalizedPath(for: root)] = rootEntries
                }
                self.persistCachedRootPathsForAutoScan()
                if keepsOtherLocations { self.entries = self.entriesAcrossIndexedRoots() }
                self.isUpdatingSelectionEntries = false
                self.recomputeDisplayedEntries(
                    presorted: keepsOtherLocations ? nil : presorted + unreachableEntries)
                return true
            }
            guard isStored else { return }

            // Ab hier ist der Scan übernommen. Ein Abbruch ändert die Dateiliste nicht mehr.
            let summary = Self.saveAutomaticSnapshots(entriesByRoot, baselines: baselineSnapshots, in: snapshotStore)
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                if let summary { self.latestScanSummary = summary }
                self.evaluateAlertRules(scanned: marked)
                self.displayOrderBeforeScan = []
                self.isScanning = false
                self.scanTask = nil
            }
        }
        scanTask = task
        latestScanWork = task
    }

    /// Bricht auch die übrigen Scans beim Start ab und zeigt wieder den letzten Stand.
    func cancelScan() {
        autoScanLaunchTask?.cancel()
        autoScanLaunchTask = nil
        autoScanLaunchMessage = nil
        guard isScanning else { return }
        stopScan()

        // Halb gelesene Dateien bleiben nur bei Orten stehen, die noch nie fertig gescannt wurden.
        let scannedPaths = Array(indexedEntriesByRootPath.keys)
        isUpdatingSelectionEntries = true
        entries.removeAll { entry in
            let path = entry.locationPath
            return scannedPaths.contains { Self.normalizedPath(path, isInsideNormalizedPath: $0) }
        }
        let restored = entriesAcrossIndexedRoots()
        entries = restored
        isUpdatingSelectionEntries = false

        var remaining = Dictionary(restored.map { ($0.id, $0) }) { first, _ in first }
        let ordered = displayOrderBeforeScan.compactMap { remaining.removeValue(forKey: $0) }
        displayOrderBeforeScan = []
        recomputeDisplayedEntries(presorted: ordered + restored.filter { remaining[$0.id] != nil })
    }

    private func stopScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    private func restartFolderMonitor() {
        folderMonitor?.stop()
        folderMonitor = nil
        guard rescansOnFolderChange else {
            pendingAutoRescanTask?.cancel()
            pendingAutoRescanTask = nil
            lastAutoRescanMessage = nil
            return
        }
        guard !scanRoots.isEmpty else { return }
        folderMonitor = FolderChangeMonitor(roots: scanRoots) { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleAutoRescan()
            }
        }
        folderMonitor?.start()
    }

    private func scheduleAutoRescan() {
        guard !isScanning, !scanRoots.isEmpty else { return }
        if let suppressAutoRescanUntil, Date() < suppressAutoRescanUntil {
            return
        }
        pendingAutoRescanTask?.cancel()
        pendingAutoRescanTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, !self.isScanning else { return }
                if let suppressAutoRescanUntil = self.suppressAutoRescanUntil,
                   Date() < suppressAutoRescanUntil {
                    return
                }
                self.lastAutoRescanMessage = appText("Folder changed — rescanning…")
                self.startScan(keepsSelectedLocation: true)
            }
        }
    }

    private func suppressAutoRescanForPreview() {
        suppressAutoRescanUntil = Date().addingTimeInterval(10)
        pendingAutoRescanTask?.cancel()
        pendingAutoRescanTask = nil
    }

    // MARK: - Einstellungen importieren

    /// Ersetzt Filtersets, Regeln, Sammlungen, Tags und ignorierte Ordner. Fehlende
    /// Teile bleiben unverändert. Importierte Regeln wirken erst ab dem nächsten Scan,
    /// damit ein Import nichts in die Aufräumwarteschlange legt.
    func replaceUserDefinitions(from backup: SettingsBackup) throws {
        // Erst alles schreiben: Schlägt das fehl, bleibt die laufende App unverändert.
        let encoder = JSONEncoder()
        if let new = backup.presets { try encoder.encode(new).write(to: presetsURL, options: .atomic) }
        if let new = backup.alertRules { try encoder.encode(new).write(to: alertRulesURL, options: .atomic) }
        if let new = backup.smartCollections { try encoder.encode(new).write(to: smartCollectionsURL, options: .atomic) }

        if let new = backup.presets {
            presets = new
            activeFilterSets.removeDeleted(in: presets)
        }
        if let new = backup.alertRules {
            alertRules = new
            latestAlertRuleMatches = []
        }
        if let new = backup.smartCollections {
            smartCollections = new
            if activeSmartCollection == nil { activeSmartCollectionID = nil }
        }
        if let new = backup.customTags {
            customTags = new.map { FileTag($0) }.filter { !$0.title.isEmpty }.uniquedByTitle()
            persistCustomTags()
        }
        if let new = backup.extensionTags {
            extensionTags = Self.loadedExtensionTags(from: new)
            persistExtensionTags()
        }
        if let new = backup.skippedFolders {
            skippedFolderNames = Self.sanitize(new)
        }
        if let selectedTagFilter, !availableTags.contains(selectedTagFilter) {
            self.selectedTagFilter = nil
        }
        recomputeDisplayedEntries()
    }

    /// Ergänzt gespeicherte Orte und gibt die Pfade zurück, die gerade nicht vorhanden sind.
    func addSavedLocations(_ paths: [String]) -> [String] {
        var missing: [String] = []
        for path in paths {
            let url = URL(filePath: path, directoryHint: .isDirectory)
            guard !scanRoots.contains(where: { sameFilePath($0, url) }) else { continue }
            guard FileManager.default.fileExists(atPath: path) else {
                missing.append(path)
                continue
            }
            scanRoots.append(url)
            savedLocationStore.add(url)
        }
        restartFolderMonitor()
        return missing
    }

    func replaceQuickAccess(_ paths: [String]) {
        recentScanRoots = Array(paths.map { URL(filePath: $0, directoryHint: .isDirectory) }.prefix(5))
        persistRecentScanRoots()
    }

    // MARK: - Indexzustand

    struct IndexStateSnapshot {
        let entries: [FileEntry]
        let displayedEntries: [FileEntry]
        let selectedScanRoot: URL?
        let selection: Set<FileEntry.ID>
        let currentDiff: SnapshotDiff?
    }

    func makeIndexStateSnapshot() -> IndexStateSnapshot {
        IndexStateSnapshot(
            entries: entries,
            displayedEntries: displayedEntries,
            selectedScanRoot: selectedScanRoot,
            selection: selection,
            currentDiff: currentDiff
        )
    }

    func restoreIndexState(from snapshot: IndexStateSnapshot) {
        isUpdatingSelectionEntries = true
        entries = snapshot.entries
        selectedScanRoot = snapshot.selectedScanRoot
        displayedEntries = snapshot.displayedEntries
        isUpdatingSelectionEntries = false
        selection = snapshot.selection
        currentDiff = snapshot.currentDiff
    }

    func removeIndexedEntries(at paths: Set<String>) {
        guard !paths.isEmpty else { return }
        entries.removeAll { Self.isPath($0.pathKey, coveredBy: paths) }
        for key in indexedEntriesByRootPath.keys {
            indexedEntriesByRootPath[key]?.removeAll { Self.isPath($0.pathKey, coveredBy: paths) }
        }
        selection.removeAll()
    }

    enum LocationAvailability {
        case available
        case unavailable
    }

    func availability(for location: URL) -> LocationAvailability {
        FileManager.default.fileExists(atPath: location.path(percentEncoded: false)) ? .available : .unavailable
    }

    private func restoreSavedLocations() {
        for url in savedLocationStore.load() where !scanRoots.contains(where: { sameFilePath($0, url) }) {
            scanRoots.append(url)
        }
    }
}
