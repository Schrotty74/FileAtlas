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
    /// `nil`, wenn es nichts zu sichern gab.
    let artifactURL: URL?
    let itemCount: Int
    let isIncremental: Bool
    var skippedPaths: [String] = []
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
        source(for: location).lastPathComponent
    }

    /// Die abweichend gewählte Quelle oder der Ort selbst.
    func source(for location: URL) -> URL {
        resolveSource(config(for: location), fallback: location)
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
        panel.prompt = appText("Choose")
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
        panel.prompt = appText("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var config = config(for: location)
        config.sourceBookmark = try? url.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        saveConfig(config)
    }

    // MARK: - Größe / Vorbedingungen

    func estimatedSize(of location: URL) -> Int64 {
        BackupEngine.estimatedSize(of: source(for: location))
    }

    // MARK: - Backup ausführen

    func runBackup(for location: URL) async {
        guard activeBackupLocation == nil else { return }

        var config = config(for: location)
        guard let destDir = resolveDestination(config) else {
            statusMessage = appText("No backup destination chosen.")
            return
        }

        let locationPath = config.locationPath
        let password = config.passwordEnabled ? KeychainStore.password(for: locationPath) : nil
        if config.passwordEnabled, config.kind != .indexOnly, password?.isEmpty ?? true {
            // Nie stillschweigend unverschlüsselt sichern.
            completedBackup = nil
            statusMessage = Self.message(for: BackupEngine.BackupError.passwordMissing)
            return
        }
        let source = resolveSource(config, fallback: location)
        activeBackupLocation = locationPath
        activeSourceName = source.lastPathComponent
        currentItemName = ""
        progressFraction = 0
        progressLabel = appText("Preparing…")
        statusMessage = nil
        completedBackup = nil
        isCancelling = false

        let kind = config.kind
        let compressionEnabled = config.compressionEnabled
        let hashManifestEnabled = config.hashManifestEnabled
        let incrementalEnabled = config.incrementalEnabled
        let chain = incrementalEnabled ? config.incrementalChain(destination: destDir, source: source) : []
        let startedAt = Date()
        let timestamp = Self.timestamp()

        let destScoped = destDir.startAccessingSecurityScopedResource()
        let sourceScoped = source.startAccessingSecurityScopedResource()

        let task = Task.detached(priority: .utility) { [weak self] () throws -> BackupExecutionResult in
            try Task.checkCancellation()
            func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
            guard exists(source) else { throw BackupEngine.BackupError.sourceUnavailable }
            guard exists(destDir) else { throw BackupEngine.BackupError.destinationUnavailable }
            var artifactURL: URL?
            var completedFileCount = 0
            var skipped: [String] = []
            var isIncremental = false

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
                        let label = String(format: appText("%lld files"), files)
                        Task { @MainActor [weak self] in
                            self?.reportProgress(fraction, label: label, item: itemName, for: locationPath)
                        }
                    }
                let onSkipped: (URL) -> Void = { skipped.append(ZipArchiver.relativePath(of: $0, base: source)) }
                if let latest = chain.first, let knownFiles = Self.files(in: chain) {
                    isIncremental = true
                    let zipURL = try BackupEngine.writeIncrementalZip(
                        location: source, destinationDir: destDir, timestamp: timestamp,
                        after: latest.date, knownFiles: knownFiles, retryFiles: Set(latest.skippedPaths),
                        password: password, shouldCancel: { Task.isCancelled },
                        options: options, onSkipped: onSkipped, progress: reportProgress
                    )
                    artifactURL = zipURL ?? artifactURL
                } else {
                    artifactURL = try BackupEngine.writeFullZip(
                        location: source, destinationDir: destDir, timestamp: timestamp,
                        password: password, shouldCancel: { Task.isCancelled },
                        options: options, onSkipped: onSkipped, progress: reportProgress
                    )
                }
            }
            return BackupExecutionResult(
                artifactURL: artifactURL,
                itemCount: completedFileCount,
                isIncremental: isIncremental && artifactURL?.pathExtension == "zip",
                skippedPaths: skipped
            )
        }
        backupTask = task
        let result = await task.result
        backupTask = nil
        // Erst nach dem Aufräumen alter Archive freigeben.
        defer {
            if destScoped { destDir.stopAccessingSecurityScopedResource() }
            if sourceScoped { source.stopAccessingSecurityScopedResource() }
        }

        switch result {
        case .success(let result):
            // Einstellungen können während der Sicherung geändert worden sein.
            config = self.config(for: location)
            // Der Beginn zählt: Was sich währenddessen ändert, kommt beim nächsten Mal mit.
            config.lastBackupDate = startedAt
            guard let artifactURL = result.artifactURL else {
                saveConfig(config)
                completedBackup = nil
                statusMessage = result.skippedPaths.isEmpty
                    ? appText("No files changed since the last backup.")
                    : Self.completionMessage(skippedCount: result.skippedPaths.count)
                break
            }
            let archiveSize = Self.fileSize(at: artifactURL)
            config.history.append(BackupRecord(
                date: startedAt,
                artifactURL: artifactURL,
                itemCount: result.itemCount,
                archiveSize: archiveSize,
                isIncremental: result.isIncremental,
                sourcePath: source.path(percentEncoded: false),
                skippedPaths: result.skippedPaths
            ))
            pruneHistory(&config, destination: destDir)
            saveConfig(config)
            completedBackup = BackupCompletion(
                sourceName: source.lastPathComponent,
                destinationName: destDir.lastPathComponent,
                itemCount: result.itemCount,
                archiveSize: archiveSize
            )
            statusMessage = Self.completionMessage(skippedCount: result.skippedPaths.count)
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

        activeBackupLocation = Self.selectionKey
        activeSourceName = sources.count == 1 ? sources[0].lastPathComponent : String(format: appText("%lld selected items"), sources.count)
        currentItemName = ""
        progressFraction = 0
        progressLabel = appText("Preparing…")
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
            var skipped: [String] = []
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
                onSkipped: { skipped.append($0.lastPathComponent) },
                progress: { fraction, files, currentPath in
                    completedFileCount = files
                    let pct = (fraction * 100).rounded()
                    let itemName = currentPath.lastPathComponent
                    guard pct != lastPct || !itemName.isEmpty else { return }
                    lastPct = pct
                    let label = String(format: appText("%lld files"), files)
                    Task { @MainActor [weak self] in
                        self?.reportProgress(fraction, label: label, item: itemName, for: Self.selectionKey)
                    }
                }
            )
            return BackupExecutionResult(artifactURL: artifactURL, itemCount: completedFileCount, isIncremental: false, skippedPaths: skipped)
        }
        backupTask = task
        let result = await task.result
        backupTask = nil

        if destinationScoped { destination.stopAccessingSecurityScopedResource() }
        for (root, scoped) in scopedSources where scoped { root.stopAccessingSecurityScopedResource() }

        switch result {
        case .success(let result):
            completedBackup = BackupCompletion(
                sourceName: sources.count == 1 ? sources[0].lastPathComponent : String(format: appText("%lld selected items"), sources.count),
                destinationName: destination.lastPathComponent,
                itemCount: result.itemCount,
                archiveSize: result.artifactURL.map(Self.fileSize(at:)) ?? 0
            )
            statusMessage = Self.completionMessage(skippedCount: result.skippedPaths.count)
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
        progressLabel = appText("Cancelling…")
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

    private static let selectionKey = "selection"

    /// Verspätete Meldungen einer beendeten Sicherung werden verworfen.
    private func reportProgress(_ fraction: Double, label: String, item: String, for location: String) {
        guard activeBackupLocation == location, backupTask != nil, !isCancelling else { return }
        progressFraction = fraction
        progressLabel = label
        currentItemName = item
    }

    /// Alle Pfade in den Archiven. `nil`, wenn eines fehlt oder nicht lesbar ist.
    private nonisolated static func files(in chain: [BackupRecord]) -> Set<String>? {
        var files = Set<String>()
        for record in chain {
            guard let names = ZipArchiver.entryNames(in: record.artifactURL) else { return nil }
            files.formUnion(names)
        }
        return files
    }

    private static func completionMessage(skippedCount: Int) -> String {
        skippedCount == 0
            ? appText("Backup completed.")
            : String(format: appText("Backup completed. %lld item(s) could not be read and are missing from it."), skippedCount)
    }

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
        var (kept, removed) = config.splitHistoryForRetention()
        for record in removed {
            let artifact = record.artifactURL.standardizedFileURL
            guard BackupConfig.isSameFolder(artifact.deletingLastPathComponent(), destination) else { continue }
            try? FileManager.default.removeItem(at: artifact)
            try? FileManager.default.removeItem(at: artifact.deletingPathExtension().appendingPathExtension("sha256"))
            // Nicht löschbare Archive bleiben im Verlauf und werden beim nächsten Mal erneut versucht.
            if FileManager.default.fileExists(atPath: artifact.path(percentEncoded: false)) { kept.append(record) }
        }
        config.history = kept
    }

    private static func message(for error: Error) -> String {
        if error is CancellationError {
            return appText("Backup cancelled.")
        }
        if case ZipArchiver.ZipError.cancelled = error {
            return appText("Backup cancelled.")
        }
        switch error {
        case BackupEngine.BackupError.passwordMissing:
            return appText("Backup stopped: the password is missing. Enter it again in the backup settings.")
        case BackupEngine.BackupError.sourceUnavailable:
            return appText("Backup stopped: the source is not available.")
        case BackupEngine.BackupError.destinationUnavailable, ZipArchiver.ZipError.cannotCreateFile:
            return appText("Backup stopped: the destination is not available.")
        case ZipArchiver.ZipError.noReadableFiles:
            return appText("Backup stopped: no file could be read.")
        default:
            break
        }
        if case BackupEngine.BackupError.insufficientSpace(let needed, let free) = error {
            let n = ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)
            let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
            return String(format: appText("Not enough free space: %@ needed, %@ available."), n, f)
        }
        return String(format: appText("Backup failed: %@"), error.localizedDescription)
    }
}
