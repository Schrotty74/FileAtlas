//
//  IndexViewModel+Updates.swift
//  FileAtlas
//
//  Suche nach neuen Versionen auf GitHub.
//

import AppKit

struct AvailableUpdate: Identifiable, Equatable {
    var id: String { versionTag }
    let versionTag: String
    let releaseURL: URL
}

enum UpdateReleaseChannel: String, CaseIterable, Sendable {
    case finalOnly
    case betaAndFinal
}

private struct GitHubReleaseResponse: Decodable {
    let tagName: String
    let htmlURL: String?
    let isDraft: Bool

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case isDraft = "draft"
    }
}

extension IndexViewModel {
    private static let updateLastCheckKey = "FileAtlas.updateLastCheck"
    private static let updateLatestTagKey = "FileAtlas.updateLatestTag"
    private static let updateLatestURLKey = "FileAtlas.updateLatestURL"
    private static let updateLatestChannelKey = "FileAtlas.updateLatestChannel"
    private static let dismissedUpdateTagKey = "FileAtlas.dismissedUpdateTag"
    private static let dismissedUpdateChannelKey = "FileAtlas.dismissedUpdateChannel"
    private static let updateCheckInterval: TimeInterval = 24 * 60 * 60
    private static let releasesAPIURL = URL(string: "https://api.github.com/repos/Schrotty74/FileAtlas/releases?per_page=20")!
    private static let latestReleaseWebURL = URL(string: "https://github.com/Schrotty74/FileAtlas/releases/latest")!

    func scheduleUpdateCheckOnLaunch() {
        guard !didScheduleUpdateCheckOnLaunch else { return }
        didScheduleUpdateCheckOnLaunch = true

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await self?.checkForUpdates(force: false)
        }
    }

    func checkForUpdates(force: Bool) async {
        if !force, !shouldRunAutomaticUpdateCheck() {
            return
        }

        if force {
            updateCheckStatusMessage = nil
        }
        isCheckingForUpdates = true
        defer { isCheckingForUpdates = false }

        do {
            var request = URLRequest(url: Self.releasesAPIURL)
            request.setValue("FileAtlas/\(Self.currentAppVersion())", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 10

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode)
            else {
                if force {
                    updateCheckStatusMessage = NSLocalizedString("Update check failed.", comment: "Manual update check failed status message.")
                }
                return
            }

            let releases = try JSONDecoder().decode([GitHubReleaseResponse].self, from: data)
            guard let release = releases
                .filter({ !$0.isDraft })
                .filter({ self.updateReleaseChannel == .betaAndFinal || !Self.isBetaRelease($0.tagName) })
                .max(by: { Self.versionComparison($0.tagName, $1.tagName) == .orderedAscending })
            else {
                if force {
                    updateCheckStatusMessage = NSLocalizedString("Update check failed.", comment: "Manual update check failed status message.")
                }
                return
            }
            let releaseURL = release.htmlURL.flatMap(URL.init(string:)) ?? Self.latestReleaseWebURL
            let updateAvailable = updateCachedRelease(
                tag: release.tagName,
                releaseURL: releaseURL,
                includingDismissed: force
            )
            if force, !updateAvailable {
                updateCheckStatusMessage = NSLocalizedString("FileAtlas is up to date.", comment: "Manual update check success status message when no update is available.")
            }
        } catch {
            // Netzwerkfehler und Rate Limits bewusst still ignorieren.
            if force {
                updateCheckStatusMessage = NSLocalizedString("Update check failed.", comment: "Manual update check failed status message.")
            }
            return
        }
    }

    func openAvailableUpdate() {
        NSWorkspace.shared.open(availableUpdate?.releaseURL ?? Self.latestReleaseWebURL)
    }

    /// Hides the current release notice until a newer release is found.
    func dismissAvailableUpdate() {
        guard let update = availableUpdate else { return }
        let defaults = UserDefaults.standard
        defaults.set(update.versionTag, forKey: Self.dismissedUpdateTagKey)
        defaults.set(updateReleaseChannel.rawValue, forKey: Self.dismissedUpdateChannelKey)
        availableUpdate = nil
    }

    private func shouldRunAutomaticUpdateCheck() -> Bool {
        guard automaticUpdateChecksEnabled else { return false }
        let lastCheck = UserDefaults.standard.object(forKey: Self.updateLastCheckKey) as? Date
        guard let lastCheck else { return true }
        return Date().timeIntervalSince(lastCheck) >= Self.updateCheckInterval
    }

    func loadCachedUpdateResult() {
        let defaults = UserDefaults.standard
        guard let tag = defaults.string(forKey: Self.updateLatestTagKey) else { return }
        guard defaults.string(forKey: Self.updateLatestChannelKey) == updateReleaseChannel.rawValue else { return }
        let releaseURL = defaults.string(forKey: Self.updateLatestURLKey).flatMap(URL.init(string:)) ?? Self.latestReleaseWebURL
        if Self.isVersion(tag, newerThan: Self.currentAppVersion()), !isUpdateDismissed(tag) {
            availableUpdate = AvailableUpdate(versionTag: tag, releaseURL: releaseURL)
        }
    }

    /// Ein ausgeblendetes Update erscheint nur bei der Suche von Hand wieder.
    @discardableResult
    func updateCachedRelease(tag: String, releaseURL: URL, includingDismissed: Bool = false) -> Bool {
        let defaults = UserDefaults.standard
        defaults.set(Date(), forKey: Self.updateLastCheckKey)
        defaults.set(tag, forKey: Self.updateLatestTagKey)
        defaults.set(releaseURL.absoluteString, forKey: Self.updateLatestURLKey)
        defaults.set(updateReleaseChannel.rawValue, forKey: Self.updateLatestChannelKey)

        let updateAvailable = Self.isVersion(tag, newerThan: Self.currentAppVersion())
        if updateAvailable {
            availableUpdate = includingDismissed || !isUpdateDismissed(tag)
                ? AvailableUpdate(versionTag: tag, releaseURL: releaseURL)
                : nil
            updateCheckStatusMessage = nil
            return true
        } else {
            availableUpdate = nil
            return false
        }
    }

    private func isUpdateDismissed(_ tag: String) -> Bool {
        let defaults = UserDefaults.standard
        return defaults.string(forKey: Self.dismissedUpdateTagKey) == tag
            && defaults.string(forKey: Self.dismissedUpdateChannelKey) == updateReleaseChannel.rawValue
    }

    private nonisolated static func currentAppVersion() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return version ?? build ?? "0"
    }

    private nonisolated static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        versionComparison(candidate, current) == .orderedDescending
    }

    private nonisolated static func versionComparison(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let lhsComponents = versionComponents(lhs)
        let rhsComponents = versionComponents(rhs)
        let count = max(lhsComponents.count, rhsComponents.count)

        for index in 0..<count {
            let left = index < lhsComponents.count ? lhsComponents[index] : 0
            let right = index < rhsComponents.count ? rhsComponents[index] : 0
            if left != right {
                return left > right ? .orderedDescending : .orderedAscending
            }
        }

        let lhsBeta = betaNumber(in: lhs)
        let rhsBeta = betaNumber(in: rhs)
        switch (lhsBeta, rhsBeta) {
        case let (left?, right?):
            if left == right { return .orderedSame }
            return left > right ? .orderedDescending : .orderedAscending
        case (.some, .none):
            return .orderedAscending
        case (.none, .some):
            return .orderedDescending
        case (.none, .none):
            return .orderedSame
        }
    }

    private nonisolated static func versionComponents(_ version: String) -> [Int] {
        version
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: "-", maxSplits: 1)
            .first?
            .split(separator: ".")
            .compactMap { Int($0) }
            ?? []
    }

    private nonisolated static func betaNumber(in version: String) -> Int? {
        let lowercased = version.lowercased()
        guard let range = lowercased.range(of: "-beta.") else { return nil }
        return Int(lowercased[range.upperBound...])
    }

    private nonisolated static func isBetaRelease(_ version: String) -> Bool {
        betaNumber(in: version) != nil
    }
}
