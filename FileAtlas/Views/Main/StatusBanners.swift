//
//  StatusBanners.swift
//  FileAtlas
//
//  Hinweisleisten am unteren Fensterrand.
//

import SwiftUI

struct UpdateAvailableBanner: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language

    var body: some View {
        if let update = vm.availableUpdate {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(AppTheme.theme.accentColor)
                Text(message(for: update.versionTag))
                    .font(.callout)
                Button(label("Release öffnen", "Open release")) {
                    vm.openAvailableUpdate()
                }
                .controlSize(.small)
                Button {
                    vm.dismissAvailableUpdate()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .imageScale(.medium)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.theme.textSecondary)
                .accessibilityLabel(label("Update-Hinweis schließen", "Dismiss update notice"))
                .fileAtlasTooltip(text: Text(verbatim: label("Update-Hinweis schließen", "Dismiss update notice")))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .fileAtlasStatusGlassStyle()
            .padding(.bottom, 12)
        }
    }

    private func label(_ german: String, _ english: String) -> String {
        language.effectiveLanguage == .de ? german : english
    }

    private func message(for version: String) -> String {
        String(format: label("Neue Version %@ verfügbar", "New version %@ is available"), version)
    }
}

struct AlertRuleBanner: View {
    @Environment(IndexViewModel.self) private var vm
    let showDetails: () -> Void

    var body: some View {
        if vm.showsAlertRuleBanner {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppTheme.gold)
                Text("Rules found \(vm.alertRuleMatchCount) matching item(s)")
                    .font(.callout)
                Button("Show") { showDetails() }
                    .controlSize(.small)
                Button {
                    vm.dismissAlertRuleBanner()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .imageScale(.medium)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.theme.textSecondary)
                .accessibilityLabel("Dismiss rule notice")
                .fileAtlasTooltip(text: Text(verbatim: "Dismiss"))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(AppTheme.surfaceRaised.opacity(0.85), in: Capsule())
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppTheme.stroke, lineWidth: 0.5))
            .padding(.bottom, 12)
        }
    }
}

struct ScanChangeSummaryBanner: View {
    @Environment(IndexViewModel.self) private var vm
    let showDetails: () -> Void

    var body: some View {
        if let summary = vm.latestScanSummary {
            HStack(spacing: 8) {
                Image(systemName: summary.diff.isEmpty ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath.circle.fill")
                    .foregroundStyle(summary.diff.isEmpty ? AppTheme.theme.accentColor : AppTheme.gold)
                Text(summary.diff.isEmpty
                    ? "No changes since the last scan"
                    : "Since last scan: \(summary.addedCount) new, \(summary.changedCount) changed, \(summary.removedCount) removed")
                    .font(.callout)
                if !summary.diff.isEmpty {
                    Button("Details") {
                        vm.showLatestScanChanges()
                        showDetails()
                    }
                    .controlSize(.small)
                }
                Button {
                    vm.dismissLatestScanSummary()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.theme.textSecondary)
                .fileAtlasTooltip("Dismiss")
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(AppTheme.surfaceRaised.opacity(0.85), in: Capsule())
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppTheme.stroke, lineWidth: 0.5))
            .padding(.bottom, 12)
        }
    }
}

struct AutoRescanBanner: View {
    @Environment(IndexViewModel.self) private var vm

    var body: some View {
        if let message = vm.lastAutoRescanMessage {
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .foregroundStyle(AppTheme.theme.accentColor)
                Text(message).font(.callout)
                Button {
                    vm.clearAutoRescanMessage()
                } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.theme.textSecondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(AppTheme.surfaceRaised.opacity(0.85), in: Capsule())
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppTheme.stroke, lineWidth: 0.5))
            .padding(.bottom, 12)
        }
    }
}

/// Schmales Statusband am unteren Rand, während ein Backup läuft / nach Abschluss.
struct BackupProgressBanner: View {
    @Environment(BackupManager.self) private var backup
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        Group {
            if backup.isBackingUp {
                HStack(spacing: 10) {
                ProgressView(value: backup.progressFraction)
                    .frame(width: 140)
                    .animation(motionEnabled ? FileAtlasMotion.quick : nil, value: backup.progressFraction)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Backing up \(backup.activeSourceName)…")
                        .font(.callout.weight(.medium))
                    if !backup.currentItemName.isEmpty {
                        Text(backup.currentItemName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .contentTransition(motionEnabled ? .opacity : .identity)
                    } else {
                        Text(backup.progressLabel)
                    }
                }
                .font(.caption)
                .foregroundStyle(AppTheme.theme.textSecondary)
                Text(backup.progressLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.theme.textSecondary)
                    .contentTransition(motionEnabled ? .numericText() : .identity)
                if backup.isCancelling {
                    Label("Cancelling…", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.theme.textSecondary)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    Button("Cancel") {
                        backup.cancelBackup()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(AppTheme.surfaceRaised.opacity(0.85), in: Capsule())
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppTheme.stroke, lineWidth: 0.5))
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let message = backup.statusMessage {
                HStack(spacing: 10) {
                Image(systemName: backup.completedBackup == nil ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(backup.completedBackup == nil ? AppTheme.gold : AppTheme.theme.accentColor)
                    .symbolEffect(.bounce, value: backup.completedBackup != nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(message).font(.callout.weight(.medium))
                    if let completion = backup.completedBackup {
                        HStack(spacing: 7) {
                            Text(String(format: appText("%lld files"), completion.itemCount))
                            Text(ByteCountFormatter.string(fromByteCount: completion.archiveSize, countStyle: .file))
                            Text(completion.destinationName)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.theme.textSecondary)
                        .contentTransition(motionEnabled ? .numericText() : .identity)
                    }
                }
                Button {
                    backup.dismissStatusMessage()
                } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.theme.textSecondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(AppTheme.surfaceRaised.opacity(0.85), in: Capsule())
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppTheme.stroke, lineWidth: 0.5))
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: backup.isBackingUp)
        .animation(motionEnabled ? FileAtlasMotion.quick : nil, value: backup.isCancelling)
        .animation(motionEnabled ? FileAtlasMotion.quick : nil, value: backup.statusMessage)
    }

    private var motionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }
}
