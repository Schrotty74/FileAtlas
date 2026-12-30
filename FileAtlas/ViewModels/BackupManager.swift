//
//  BackupManager.swift
//  FileAtlas
//
//  Verwaltet Backup-Konfigurationen pro Ort, führt manuelle und geplante
//  Backups aus und hält den Lauf-/Statuszustand für die UI.
//

import SwiftUI
import AppKit

struct BackupCompletion: Equatable {
    let sourceName: String
    let destinationName: String
    let itemCount: Int
    let archiveSize: Int64
}

private struct BackupExecutionResult: Sendable {
    let artifactURL: URL
    let itemCount: Int
    let isIncremental: Bool
}

@Observable
@MainActor
final class BackupManager {

    private var configs: [String: BackupConfig]
    private let store = BackupConfigStore()

    // Laufzustand (für UI)
    private(set) var activeBackupLocation: String? = nil
    private(set) var progressFraction: Double = 0
    private(set) var progressLabel: String = ""
    private(set) var activeSourceName: String = ""
    private(set) var currentItemName: String = ""
    private(set) var isCancelling = false
    private(set) var completedBackup: BackupCompletion? = nil
    var statusMessage: String? = nil
    private var backupTask: Task<BackupExecutionResult, Error>? = nil

    var isBackingUp: Bool { activeBackupLocation != nil }

    init() {
        configs = store.loadAll()
    }

    // MARK: - Konfiguration

    func config(for location: URL) -> BackupConfig {
        configs[location.path(percentEncoded: false)] ?? BackupConfig(locationPath: location.path(percentEncoded: false))
    }

    func hasConfig(for locationPath: String) -> Bool {
        func trimmed(_ path: String) -> String { path.hasSuffix("/") ? String(path.dropLast()) : path }
        return configs.keys.contains { trimmed($0) == trimmed(locationPath) }
    }

    func saveConfig(_ config: BackupConfig) {
        configs[config.locationPath] = config
        store.saveAll(configs)
    }

    func lastBackup(for location: URL) -> Date? {
        config(for: location).lastBackupDate
    }

    func backupHistory(for location: URL) -> [BackupRecord] {
        config(for: location).history.sorted { $0.date > $1.date }
    }

    func destinationDisplayName(for location: URL) -> String? {
        resolveDestination(config(for: location))?.lastPathComponent
    }

    func sourceDisplayName(for location: URL) -> String {
        resolveSource(config(for: location), fallback: location).lastPathComponent
    }

    // MARK: - Passwort (Keychain)

    func setPassword(_ password: String, for location: URL) {
        KeychainStore.setPassword(password, for: location.path(percentEncoded: false))
    }

    func clearPassword(for location: URL) {
        KeychainStore.deletePassword(for: location.path(percentEncoded: false))
    }

    func hasPassword(for location: URL) -> Bool {
        KeychainStore.hasPassword(for: location.path(percentEncoded: false))
    }

    // MARK: - Zielordner wählen

    func chooseDestination(for location: URL) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = NSLocalizedString("Choose", comment: "")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var config = config(for: location)
        config.destinationBookmark = try? url.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        saveConfig(config)
    }

    func chooseSource(for location: URL) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = NSLocalizedString("Choose", comment: "")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var config = config(for: location)
        config.sourceBookmark = try? url.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        saveConfig(config)
    }

    // MARK: - Größe / Vorbedingungen

    func estimatedSize(of location: URL) -> Int64 {
        BackupEngine.estimatedSize(of: resolveSource(config(for: location), fallback: location))
    }

    // MARK: - Backup ausführen

    func runBackup(for location: URL) async {
        guard activeBackupLocation == nil else { return }

        var config = config(for: location)
        guard let destDir = resolveDestination(config) else {
            statusMessage = NSLocalizedString("No backup destination chosen.", comment: "")
            return
        }

        let locationPath = config.locationPath
        let source = resolveSource(config, fallback: location)
        activeBackupLocation = locationPath
        activeSourceName = source.lastPathComponent
        currentItemName = ""
        progressFraction = 0
        progressLabel = NSLocalizedString("Preparing…", comment: "")
        statusMessage = nil
        completedBackup = nil
        isCancelling = false

        let password = config.passwordEnabled ? KeychainStore.password(for: locationPath) : nil
        let kind = config.kind
        let compressionEnabled = config.compressionEnabled
        let hashManifestEnabled = config.hashManifestEnabled
        let incrementalEnabled = config.incrementalEnabled
        let lastBackupDate = config.lastBackupDate
        let timestamp = Self.timestamp()

        let destScoped = destDir.startAccessingSecurityScopedResource()
        let sourceScoped = source.startAccessingSecurityScopedResource()

        let task = Task.detached(priority: .utility) { [weak self] () throws -> BackupExecutionResult in
            try Task.checkCancellation()
            var artifactURL: URL?
            var completedFileCount = 0

            if kind == .indexOnly || kind == .both {
                try Task.checkCancellation()
                let result = try BackupEngine.writeIndex(location: source, destinationDir: destDir, timestamp: timestamp)
                artifactURL = result.url
                completedFileCount = result.itemCount
            }

            try Task.checkCancellation()

            if kind == .fullOnly || kind == .both {
                try Task.checkCancellation()
                var lastPct = -1.0
                let options = BackupArchiveOptions(
                    compressionEnabled: compressionEnabled,
                    hashManifestEnabled: hashManifestEnabled
                )
                let reportProgress: (Double, Int, URL) -> Void = { fraction, files, currentPath in
                        completedFileCount = files
                        let pct = (fraction * 100).rounded()
                        let itemName = currentPath.lastPathComponent
                        guard pct != lastPct || !itemName.isEmpty else { return }
                        lastPct = pct
                        let label = String(format: NSLocalizedString("%lld files", comment: ""), files)
                        Task { @MainActor [weak self] in
                            self?.progressFraction = fraction
                            self?.progressLabel = label
                            self?.currentItemName = itemName
                        }
                    }
                if incrementalEnabled, let lastBackupDate {
                    artifactURL = try BackupEngine.writeIncrementalZip(
                        location: source, destinationDir: destDir, timestamp: timestamp,
                        after: lastBackupDate, password: password, shouldCancel: { Task.isCancelled },
                        options: options, progress: reportProgress
                    )
                } else {
                    artifactURL = try BackupEngine.writeFullZip(
                        location: source, destinationDir: destDir, timestamp: timestamp,
                        password: password, shouldCancel: { Task.isCancelled },
                        options: options, progress: reportProgress
                    )
                }
            }
            guard let artifactURL else { throw CancellationError() }
            return BackupExecutionResult(
                artifactURL: artifactURL,
                itemCount: completedFileCount,
                isIncremental: incrementalEnabled && lastBackupDate != nil && kind != .indexOnly
            )
        }
        backupTask = task
        let result = await task.result
        backupTask = nil
        if destScoped { destDir.stopAccessingSecurityScopedResource() }
        if sourceScoped { source.stopAccessingSecurityScopedResource() }

        switch result {
        case .success(let result):
            config.lastBackupDate = Date()
            let record = BackupRecord(
                artifactURL: result.artifactURL,
                itemCount: result.itemCount,
                archiveSize: Self.fileSize(at: result.artifactURL),
                isIncremental: result.isIncremental
            )
            config.history.append(record)
            pruneHistory(&config, destination: destDir)
            saveConfig(config)
            completedBackup = BackupCompletion(
                sourceName: source.lastPathComponent,
                destinationName: destDir.lastPathComponent,
                itemCount: result.itemCount,
                archiveSize: Self.fileSize(at: result.artifactURL)
            )
            statusMessage = NSLocalizedString("Backup completed.", comment: "")
        case .failure(let error):
            completedBackup = nil
            statusMessage = Self.message(for: error)
        }
        backupTask = nil
        activeBackupLocation = nil
        activeSourceName = ""
        currentItemName = ""
        progressFraction = 0
        progressLabel = ""
        isCancelling = false
    }

    /// Sichert eine explizite Auswahl. Dieser manuelle Weg hat keinen Einfluss
    /// auf Zeitplan oder Quellen-Konfiguration eines gespeicherten Ortes.
    func runSelectionBackup(
        sources: [URL],
        accessRoots: [URL],
        destination: URL,
        compressionEnabled: Bool,
        hashManifestEnabled: Bool
    ) async {
        guard activeBackupLocation == nil, !sources.isEmpty else { return }

        activeBackupLocation = "selection"
        activeSourceName = sources.count == 1 ? sources[0].lastPathComponent : "\(sources.count) selected items"
        currentItemName = ""
        progressFraction = 0
        progressLabel = NSLocalizedString("Preparing…", comment: "")
        statusMessage = nil

        completedBackup = nil
        isCancelling = false

        let destinationScoped = destination.startAccessingSecurityScopedResource()
        let uniqueAccessRoots = Dictionary(accessRoots.map { ($0.path(percentEncoded: false), $0) }) { first, _ in first }.values
        let scopedSources = uniqueAccessRoots.map { ($0, $0.startAccessingSecurityScopedResource()) }
        let timestamp = Self.timestamp()

        let task = Task.detached(priority: .utility) { [weak self] () throws -> BackupExecutionResult in
            try Task.checkCancellation()
            var lastPct = -1.0
            var completedFileCount = 0
            let artifactURL = try BackupEngine.writeFullZip(
                sources: sources,
                destinationDir: destination,
                timestamp: timestamp,
                password: nil,
                shouldCancel: { Task.isCancelled },
                options: BackupArchiveOptions(
                    compressionEnabled: compressionEnabled,
                    hashManifestEnabled: hashManifestEnabled
                ),
                progress: { fraction, files, currentPath in
                    completedFileCount = files
                    let pct = (fraction * 100).rounded()
                    let itemName = currentPath.lastPathComponent
                    guard pct != lastPct || !itemName.isEmpty else { return }
                    lastPct = pct
                    let label = String(format: NSLocalizedString("%lld files", comment: ""), files)
                    Task { @MainActor [weak self] in
                        self?.progressFraction = fraction
                        self?.progressLabel = label
                        self?.currentItemName = itemName
                    }
                }
            )
            return BackupExecutionResult(artifactURL: artifactURL, itemCount: completedFileCount, isIncremental: false)
        }
        backupTask = task
        let result = await task.result
        backupTask = nil

        if destinationScoped { destination.stopAccessingSecurityScopedResource() }
        for (root, scoped) in scopedSources where scoped { root.stopAccessingSecurityScopedResource() }

        switch result {
        case .success(let result):
            completedBackup = BackupCompletion(
                sourceName: sources.count == 1 ? sources[0].lastPathComponent : "\(sources.count) selected items",
                destinationName: destination.lastPathComponent,
                itemCount: result.itemCount,
                archiveSize: Self.fileSize(at: result.artifactURL)
            )
            statusMessage = NSLocalizedString("Backup completed.", comment: "")
        case .failure(let error):
            completedBackup = nil
            statusMessage = Self.message(for: error)
        }
        activeBackupLocation = nil
        activeSourceName = ""
        currentItemName = ""
        progressFraction = 0
        progressLabel = ""
        isCancelling = false
    }

    func cancelBackup() {
        guard isBackingUp else { return }
        backupTask?.cancel()
        isCancelling = true
        progressLabel = NSLocalizedString("Cancelling…", comment: "")
    }

    func dismissStatusMessage() {
        statusMessage = nil
        completedBackup = nil
    }

    /// Beim App-Start: für alle Orte fällige geplante Backups nacheinander ausführen.
    func runScheduledIfDue(locations: [URL]) async {
        let now = Date()
        for location in locations {
            let config = config(for: location)
            if config.isDue(now: now) {
                await runBackup(for: location)
            }
        }
    }

    // MARK: - Einstellungen sichern und importieren

    func exportedFolderSettings() -> [SettingsBackup.FolderBackup] {
        configs.values.sorted { $0.locationPath < $1.locationPath }.map { config in
            SettingsBackup.FolderBackup(
                locationPath: config.locationPath,
                kind: config.kind,
                schedule: config.schedule,
                passwordEnabled: config.passwordEnabled,
                compressionEnabled: config.compressionEnabled,
                hashManifestEnabled: config.hashManifestEnabled,
                incrementalEnabled: config.incrementalEnabled,
                retentionCount: config.retentionCount,
                sourcePath: config.sourceBookmark == nil
                    ? nil : resolveSource(config, fallback: URL(filePath: config.locationPath)).path(percentEncoded: false),
                destinationPath: resolveDestination(config)?.path(percentEncoded: false)
            )
        }
    }

    /// Übernimmt Backup-Einstellungen. Verlauf und Datum des letzten Backups bleiben erhalten.
    func importFolderSettings(_ settings: [SettingsBackup.FolderBackup]) -> SettingsBackup.ImportReport {
        var report = SettingsBackup.ImportReport()

        func bookmark(for path: String) -> Data? {
            guard FileManager.default.fileExists(atPath: path) else {
                if !report.missingFolders.contains(path) { report.missingFolders.append(path) }
                return nil
            }
            return try? URL(filePath: path).bookmarkData(
                options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        }

        for item in settings {
            var config = configs[item.locationPath] ?? BackupConfig(locationPath: item.locationPath)
            config.kind = item.kind
            config.schedule = item.schedule
            config.passwordEnabled = item.passwordEnabled
            config.compressionEnabled = item.compressionEnabled
            config.hashManifestEnabled = item.hashManifestEnabled
            config.incrementalEnabled = item.incrementalEnabled
            config.retentionCount = max(0, item.retentionCount)

            var sourceIsMissing = false
            if let path = item.sourcePath {
                config.sourceBookmark = bookmark(for: path)
                sourceIsMissing = config.sourceBookmark == nil
            } else {
                config.sourceBookmark = nil
            }
            config.destinationBookmark = item.destinationPath.flatMap(bookmark(for:))

            // Ohne Passwort liefe ein geplantes Backup unverschlüsselt, ohne die gewählte
            // Quelle würde der ganze Ort gesichert.
            let passwordIsMissing = config.passwordEnabled
                && !KeychainStore.hasPassword(for: item.locationPath)
            if config.schedule != .off, passwordIsMissing || sourceIsMissing {
                config.schedule = .off
                report.pausedSchedules.append(item.locationPath)
            }
            configs[item.locationPath] = config
        }
        store.saveAll(configs)
        return report
    }

    // MARK: - Helpers

    private func resolveDestination(_ config: BackupConfig) -> URL? {
        guard let data = config.destinationBookmark else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                        relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private func resolveSource(_ config: BackupConfig, fallback: URL) -> URL {
        guard let data = config.sourceBookmark else { return fallback }
        var stale = false
        return (try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                         relativeTo: nil, bookmarkDataIsStale: &stale)) ?? fallback
    }

    private static func timestamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HH-mm"
        return df.string(from: Date())
    }

    private static func fileSize(at url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private func pruneHistory(_ config: inout BackupConfig, destination: URL) {
        let sorted = config.history.sorted { $0.date > $1.date }
        guard config.retentionCount > 0, sorted.count > config.retentionCount else {
            config.history = sorted
            return
        }

        let kept = Array(sorted.prefix(config.retentionCount))
        let removed = sorted.dropFirst(config.retentionCount)
        let destinationPath = destination.standardizedFileURL.path(percentEncoded: false)
        for record in removed {
            let artifact = record.artifactURL.standardizedFileURL
            guard artifact.deletingLastPathComponent().path(percentEncoded: false) == destinationPath else { continue }
            try? FileManager.default.removeItem(at: artifact)
            try? FileManager.default.removeItem(at: artifact.deletingPathExtension().appendingPathExtension("sha256"))
        }
        config.history = kept
    }

    private static func message(for error: Error) -> String {
        if error is CancellationError {
            return NSLocalizedString("Backup cancelled.", comment: "")
        }
        if case ZipArchiver.ZipError.cancelled = error {
            return NSLocalizedString("Backup cancelled.", comment: "")
        }
        if case BackupEngine.BackupError.insufficientSpace(let needed, let free) = error {
            let n = ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)
            let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
            return String(format: NSLocalizedString("Not enough free space: %@ needed, %@ available.", comment: ""), n, f)
        }
        return String(format: NSLocalizedString("Backup failed: %@", comment: ""), error.localizedDescription)
    }
}
