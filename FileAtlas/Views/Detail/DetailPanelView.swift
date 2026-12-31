//
//  DetailPanelView.swift
//  FileAtlas
//
//  Rechte Spalte: Vorschau + Metadaten der ausgewählten Datei / des Ordners.
//

import SwiftUI
import AppKit
import Security

private struct AppBundleMetadata: Sendable, Equatable {
    let appName: String?
    let version: String?
    let developer: String?
    let bundleIdentifier: String?

    nonisolated var hasVisibleValues: Bool {
        appName != nil || version != nil || developer != nil || bundleIdentifier != nil
    }
}

struct DetailPanelView: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var appBundleMetadata: AppBundleMetadata?
    @State private var areDuplicatesExpanded = false

    var body: some View {
        ZStack {
            Group {
                if let entry = vm.selectedEntry {
                    detail(for: entry)
                } else {
                    placeholder
                }
            }
            .id(vm.selectedEntry?.id)
            .transition(motionEnabled ? .opacity.combined(with: .scale(scale: 0.985)) : .identity)
        }
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: vm.selectedEntry?.id)
        .background(AppTheme.surface)
    }

    // MARK: - Detail

    private func detail(for entry: FileEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if entry.isDirectory {
                    folderHeader(entry)
                } else {
                    QuickLookPreview(
                        url: entry.path,
                        accessURL: vm.securityScopedAccessRoot(for: entry.path),
                        fallbackIcon: FileRowView.icon(for: entry),
                        onPreviewAccess: {
                            vm.suppressAutoRescanForPreviewActivity()
                        }
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(entry.name)
                            .font(.headline)
                            .foregroundStyle(AppTheme.theme.textPrimary)
                            .lineLimit(2)
                        if entry.isDuplicate && vm.showsDuplicateBadges { DuplicateBadge() }
                    }
                    entry.kindLabel
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.theme.textSecondary)
                }

                metadata(entry)

                if let appBundleMetadata {
                    appMetadata(appBundleMetadata)
                }

                if entry.isDuplicate {
                    duplicatesGroup(entry)
                }

                actions(entry)

                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: entry.id) {
            await loadAppBundleMetadata(for: entry)
        }
    }

    private func folderHeader(_ entry: FileEntry) -> some View {
        let contained = vm.entries.filter {
            $0.id != entry.id && $0.pathKey.hasPrefix(entry.pathKey + "/")
        }
        let total = contained.reduce(Int64(0)) { $0 + $1.size }
        return VStack(spacing: 10) {
            Image(systemName: "folder.fill")
                .font(.system(size: 52))
                .foregroundStyle(AppTheme.theme.accentColor)
            Text("\(contained.count) items · \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))")
                .font(.caption)
                .foregroundStyle(AppTheme.theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 160)
        .background(AppTheme.surfaceRaised, in: .rect(cornerRadius: AppTheme.theme.cornerRadius))
    }

    @ViewBuilder
    private func appMetadata(_ metadata: AppBundleMetadata) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("App Metadata")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.theme.textSecondary)

            if let appName = metadata.appName {
                metaRow("App Name", appName)
            }
            if let version = metadata.version {
                metaRow("Version", version)
            }
            if let developer = metadata.developer {
                metaRow("Developer", developer)
            }
            if let bundleIdentifier = metadata.bundleIdentifier {
                metaRow("Bundle ID", bundleIdentifier)
            }
        }
        .padding(14)
        .background(AppTheme.surfaceRaised, in: .rect(cornerRadius: AppTheme.theme.cornerRadius))
    }

    private func metadata(_ entry: FileEntry) -> some View {
        VStack(spacing: 9) {
            metaRow("Path", entry.pathKey)
            metaRow("Size", entry.formattedSize)
            metaRow("Created", dateString(entry.created))
            metaRow("Modified", dateString(entry.modified))
            metaRow("Type", entry.kindLabel)
        }
        .padding(14)
        .background(AppTheme.surfaceRaised, in: .rect(cornerRadius: AppTheme.theme.cornerRadius))
    }

    private func metaRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        metaRow(label, Text(verbatim: value))
    }

    private func metaRow(_ label: LocalizedStringKey, _ value: Text) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(AppTheme.theme.textSecondary)
            Spacer()
            value
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.theme.textPrimary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
                .lineLimit(3)
                .truncationMode(.middle)
        }
    }

    private func duplicatesGroup(_ entry: FileEntry) -> some View {
        let others = vm.entries.filter {
            $0.duplicateGroupID != nil && $0.duplicateGroupID == entry.duplicateGroupID && $0.id != entry.id
        }
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                areDuplicatesExpanded.toggle()
            } label: {
                HStack {
                    Text("Identical files")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(others.count)")
                        .font(.caption.monospacedDigit())
                        .contentTransition(motionEnabled ? .numericText() : .identity)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(areDuplicatesExpanded ? 90 : 0))
                }
                .foregroundStyle(AppTheme.gold)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if areDuplicatesExpanded {
                ForEach(Array(others.enumerated()), id: \.element.id) { index, other in
                    Text(other.pathKey)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.theme.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .transition(motionEnabled ? .opacity.combined(with: .move(edge: .top)) : .identity)
                        .animation(
                            motionEnabled ? FileAtlasMotion.staged.delay(0.025 * Double(index)) : nil,
                            value: areDuplicatesExpanded
                        )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppTheme.gold.opacity(0.08), in: .rect(cornerRadius: AppTheme.theme.cornerRadius))
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: areDuplicatesExpanded)
    }

    private func actions(_ entry: FileEntry) -> some View {
        VStack(spacing: 8) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([entry.path])
            } label: {
                Label("Show in Finder", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            if !entry.isDirectory {
                Button {
                    vm.quickLookSelectedEntry()
                } label: {
                    Label("Open Quick Look", systemImage: "eye")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.theme.accentColor)
            }
        }
    }

    // MARK: - Placeholder

    private var placeholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(AppTheme.theme.textSecondary)
            Text("Select a file to preview")
                .font(.callout)
                .foregroundStyle(AppTheme.theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dateString(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: date)
    }

    private var motionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }

    private func loadAppBundleMetadata(for entry: FileEntry) async {
        appBundleMetadata = nil
        let url = entry.path
        let accessURL = vm.securityScopedAccessRoot(for: url)
        let metadata = await Task.detached(priority: .utility) { () -> AppBundleMetadata? in
            let isAccessing = accessURL.startAccessingSecurityScopedResource()
            defer {
                if isAccessing {
                    accessURL.stopAccessingSecurityScopedResource()
                }
            }

            guard Self.isAppBundleURL(url) else { return nil }
            return Self.readAppBundleMetadata(from: url)
        }.value

        guard vm.selectedEntry?.id == entry.id else { return }
        appBundleMetadata = metadata
    }

    private nonisolated static func isAppBundleURL(_ url: URL) -> Bool {
        guard url.pathExtension.caseInsensitiveCompare("app") == .orderedSame
        else { return false }

        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: url.path(percentEncoded: false),
            isDirectory: &isDirectory
        )
        return exists && isDirectory.boolValue
    }

    private nonisolated static func readAppBundleMetadata(from url: URL) -> AppBundleMetadata? {
        guard let bundle = Bundle(url: url),
              let info = bundle.infoDictionary
        else { return nil }

        let bundleIdentifier = trimmed(info["CFBundleIdentifier"] as? String)
        let displayName = trimmed(info["CFBundleDisplayName"] as? String)
        let bundleName = trimmed(info["CFBundleName"] as? String)
        let version = trimmed(info["CFBundleShortVersionString"] as? String)
        let developer = signingDeveloper(for: url) ?? developerFallback(from: bundleIdentifier)

        let metadata = AppBundleMetadata(
            appName: displayName ?? bundleName,
            version: version,
            developer: developer,
            bundleIdentifier: bundleIdentifier
        )
        return metadata.hasVisibleValues ? metadata : nil
    }

    private nonisolated static func signingDeveloper(for url: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &staticCode) == errSecSuccess,
              let staticCode
        else { return nil }

        var signingInfo: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &signingInfo) == errSecSuccess,
              let info = signingInfo as? [String: Any]
        else { return nil }

        let teamID = trimmed(info[kSecCodeInfoTeamIdentifier as String] as? String)
        if let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let leafCertificate = certificates.first,
           let readableName = readableDeveloperName(from: leafCertificate, teamID: teamID) {
            return readableName
        }

        return teamID
    }

    private nonisolated static func readableDeveloperName(from certificate: SecCertificate, teamID: String?) -> String? {
        var commonName: CFString?
        guard SecCertificateCopyCommonName(certificate, &commonName) == errSecSuccess,
              let commonName = trimmed(commonName as String?)
        else { return nil }

        return developerName(fromCertificateCommonName: commonName, teamID: teamID)
    }

    private nonisolated static func developerName(fromCertificateCommonName commonName: String, teamID: String?) -> String? {
        let prefixes = [
            "Developer ID Application:",
            "Developer ID Installer:",
            "Apple Development:",
            "Apple Distribution:",
            "Mac Developer:",
            "3rd Party Mac Developer Application:"
        ]

        var developerName = commonName
        if let prefix = prefixes.first(where: { developerName.hasPrefix($0) }) {
            developerName.removeFirst(prefix.count)
        }

        if let teamID, developerName.hasSuffix("(\(teamID))") {
            developerName.removeLast(teamID.count + 2)
        } else if developerName.hasSuffix(")"),
                  let openingParenthesis = developerName.lastIndex(of: "(") {
            developerName = String(developerName[..<openingParenthesis])
        }

        guard let parsedName = trimmed(developerName),
              parsedName != teamID
        else { return nil }

        return parsedName
    }

    private nonisolated static func developerFallback(from bundleIdentifier: String?) -> String? {
        guard let bundleIdentifier else { return nil }
        let parts = bundleIdentifier.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        return parts.prefix(2).joined(separator: ".")
    }

    private nonisolated static func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedValue.isEmpty ? nil : trimmedValue
    }
}
