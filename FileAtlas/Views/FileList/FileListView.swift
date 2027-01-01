//
//  FileListView.swift
//  FileAtlas
//
//  Mittlere Spalte: Scan-Status, Onboarding, sortierbare Tabelle, Fußleiste.
//

import SwiftUI
import AppKit

struct FileListView: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(UIState.self) private var ui
    @Environment(BackupManager.self) private var backup
    @Environment(LanguageManager.self) private var language
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("FileListColumnCustomization") private var columnCustomizationData = Data()
    @State private var columnCustomization = TableColumnCustomization<FileTableRow>()
    @State private var tagPickerEntry: FileEntry?
    @State private var newTagName = ""

    var body: some View {
        @Bindable var vm = vm
        VStack(spacing: 0) {
            if vm.isScanning {
                ScanStatusBar(motionEnabled: motionEnabled)
            }

            if vm.isScanning && vm.displayedEntries.isEmpty {
                ScanLoadingPlaceholder()
            } else if vm.entries.isEmpty && !vm.isScanning {
                onboarding
            } else if vm.displayedEntries.isEmpty && !vm.isScanning {
                noMatches
                footer
            } else {
                switch ui.fileListViewMode {
                case .table:
                    fileTable.id(tableID)
                case .list:
                    compactList.id(tableID)
                }

                footer
            }

            if !vm.scanErrors.isEmpty && !vm.isScanning {
                errorBar
            }
        }
        .background(AppTheme.windowBackground)
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: vm.isScanning)
        .animation(motionEnabled ? FileAtlasMotion.standard : nil, value: ui.fileListViewMode)
        .animation(listAnimation, value: vm.displayedEntriesRevision)
        .navigationTitle("FileAtlas")
        .onAppear(perform: restoreColumnCustomization)
        // Übernimmt ein importiertes Spaltenlayout sofort.
        .onChange(of: columnCustomizationData) { restoreColumnCustomization() }
        .onChange(of: columnCustomization) { _, newValue in
            persistColumnCustomization(newValue)
        }
        .background(SpaceKeyMonitor {
            if QuickLookPresenter.shared.isPreviewVisible {
                QuickLookPresenter.shared.close()
                return true
            }
            guard vm.selectedEntry != nil else { return true }
            vm.quickLookSelectedEntry()
            return true
        })
    }

    // MARK: - Tabelle

    private var fileTable: some View {
        Table(rows,
              selection: rowSelection,
              sortOrder: sortOrder,
              columnCustomization: $columnCustomization) {
            TableColumn("Name", value: \.entry.name) { row in
                let entry = row.entry
                HStack(spacing: 8) {
                    SystemFileIconView(entry: entry, size: 16, iconDisplayMode: vm.iconDisplayMode)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.name)
                            .font(.callout)
                            .tracking(-0.2)
                            .foregroundStyle(AppTheme.theme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if let location = vm.searchLocationDescription(for: entry) {
                            Text(location)
                                .font(.caption2)
                                .foregroundStyle(AppTheme.theme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: vm.rowDensity.rowHeight, alignment: .leading)
                .contextMenu { rowContextMenu(for: entry) }
            }
            .width(min: 180, ideal: 280, max: 600)
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Kind", value: \.entry.fileExtension) { row in
                let entry = row.entry
                Text(verbatim: entry.isDirectory
                     ? appText("Folder", language: language.effectiveLanguage)
                     : entry.fileExtension.uppercased())
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: vm.rowDensity.rowHeight, alignment: .leading)
                    .contextMenu { rowContextMenu(for: entry) }
            }
            .width(min: 64, ideal: FileColumnWidth.kind, max: 160)
            .customizationID("kind")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Status") { row in
                let entry = row.entry
                Group {
                    if entry.isDuplicate && vm.showsDuplicateBadges {
                        DuplicateBadge()
                    } else {
                        Text(verbatim: "—")
                            .foregroundStyle(AppTheme.theme.textSecondary.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: vm.rowDensity.rowHeight, alignment: .leading)
                .contextMenu { rowContextMenu(for: entry) }
            }
            .width(min: 72, ideal: FileColumnWidth.status, max: 180)
            .customizationID("status")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Tags") { row in
                let entry = row.entry
                tagMenu(for: entry, alignment: .leading)
                    .frame(maxWidth: .infinity, minHeight: vm.rowDensity.rowHeight, alignment: .leading)
                    .contextMenu { rowContextMenu(for: entry) }
            }
            .width(min: 96, ideal: 140, max: 220)
            .customizationID("tags")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Size", value: \.entry.size) { row in
                let entry = row.entry
                Text(entry.formattedSize)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: vm.rowDensity.rowHeight, alignment: .leading)
                    .contextMenu { rowContextMenu(for: entry) }
            }
            .width(min: 64, ideal: FileColumnWidth.size, max: 150)
            .customizationID("size")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Modified", value: \.entry.modified) { row in
                let entry = row.entry
                Text(FileRowView.dateString(entry.modified))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: vm.rowDensity.rowHeight, alignment: .leading)
                    .contextMenu { rowContextMenu(for: entry) }
            }
            .width(min: 110, ideal: FileColumnWidth.modified, max: 240)
            .customizationID("modified")
            .disabledCustomizationBehavior(.visibility)
        }
        .scrollContentBackground(.hidden)
        .alternatingRowBackgrounds(.disabled)
        .background(GlassTableRowBackgroundConfiguration(
            isEnabled: true,
            listID: vm.displayedListID,
            revision: vm.displayedEntriesRevision,
            selectedRows: selectedRows,
            // Die Suche in allen Ordnern zeigt unter dem Namen noch den Ort.
            contentHeight: vm.isSearchAllFoldersActive ? nil : vm.rowDensity.rowHeight
        ))
        .animation(listAnimation, value: vm.displayedEntriesRevision)
    }

    /// Ein neuer Wert baut die Tabelle neu auf.
    private var tableID: Int? { vm.keepsRowsWhenSorting ? nil : vm.displayedListID }

    private var rows: FileTableRows {
        FileTableRows(entries: vm.displayedEntries, usesPositions: vm.keepsRowsWhenSorting)
    }

    private var rowSelection: Binding<Set<FileTableRow.ID>> {
        let rows = rows
        // Einmal je Aktualisierung, denn SwiftUI fragt die Auswahl mehrmals ab.
        let selected = rows.rowIDs(for: vm.selection)
        return Binding(
            get: { selected },
            set: { vm.selection = rows.entryIDs(for: $0) }
        )
    }

    /// Sonst markiert SwiftUI die Zeilen selbst.
    private var selectedRows: (@MainActor () -> IndexSet)? {
        guard vm.keepsRowsWhenSorting else { return nil }
        return { FileTableRows(entries: vm.displayedEntries, usesPositions: true).positions(of: vm.selection) }
    }

    /// Verbindet die Spaltenüberschriften mit der Sortierung im Modell.
    private var sortOrder: Binding<[KeyPathComparator<FileTableRow>]> {
        Binding(
            get: {
                let order: SortOrder = vm.sortDirection == .ascending ? .forward : .reverse
                switch vm.sortField {
                case .name:     return [KeyPathComparator(\.entry.name, order: order)]
                case .type:     return [KeyPathComparator(\.entry.fileExtension, order: order)]
                case .size:     return [KeyPathComparator(\.entry.size, order: order)]
                case .modified: return [KeyPathComparator(\.entry.modified, order: order)]
                case .created:  return [KeyPathComparator(\.entry.created, order: order)]
                }
            },
            set: { newOrder in
                guard let first = newOrder.first else { return }
                let field: SortField
                switch first.keyPath {
                case \FileTableRow.entry.fileExtension: field = .type
                case \FileTableRow.entry.size: field = .size
                case \FileTableRow.entry.modified: field = .modified
                default: field = .name
                }
                vm.sort(by: field, direction: first.order == .forward ? .ascending : .descending)
            }
        )
    }

    private var compactList: some View {
        // Eine Tabelle ohne Überschriften braucht beim Scrollen etwa halb so viel Zeit je Zeile wie `List`.
        Table(rows, selection: rowSelection) {
            TableColumn("Name") { row in
                let entry = row.entry
                compactRow(for: entry)
                    .contextMenu { rowContextMenu(for: entry) }
            }
        }
        .tableColumnHeaders(.hidden)
        .scrollContentBackground(.hidden)
        .alternatingRowBackgrounds(.disabled)
        .background(GlassTableRowBackgroundConfiguration(
            isEnabled: false,
            isPlainList: true,
            listID: vm.displayedListID,
            revision: vm.displayedEntriesRevision,
            selectedRows: selectedRows,
            contentHeight: vm.isSearchAllFoldersActive
                ? nil
                : vm.rowDensity.rowHeight - GlassTableRowBackgroundProbe.verticalCellPadding
        ))
        .animation(listAnimation, value: vm.displayedEntriesRevision)
    }

    private func compactRow(for entry: FileEntry) -> some View {
        HStack(spacing: 8) {
            SystemFileIconView(entry: entry, size: 16, iconDisplayMode: vm.iconDisplayMode)

            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .font(.callout)
                    .tracking(-0.2)
                    .foregroundStyle(AppTheme.theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let location = vm.searchLocationDescription(for: entry) {
                    Text(location)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            tagMenu(for: entry)
                .frame(width: 160, alignment: .leading)
                .layoutPriority(1)

            Text(entry.formattedSize)
                .font(.caption.monospacedDigit())
                .foregroundStyle(AppTheme.theme.textSecondary)
                .lineLimit(1)
                .frame(width: 76, alignment: .trailing)
        }
        .frame(minHeight: vm.rowDensity.rowHeight)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        // Gleicht den Abstand aus, den Tabellenzellen oben und unten hinzufügen.
        .padding(.vertical, -GlassTableRowBackgroundProbe.verticalCellPadding / 2)
    }

    @ViewBuilder
    private func rowContextMenu(for entry: FileEntry) -> some View {
        Button("Open Selected File") {
            NSWorkspace.shared.open(entry.path)
        }

        Button {
            NSWorkspace.shared.activateFileViewerSelecting([entry.path])
        } label: {
            Label("Show in Finder", systemImage: "folder")
        }

        if !entry.isDirectory {
            Button {
                vm.selection = [entry.id]
                vm.quickLookSelectedEntry()
            } label: {
                Label("Open Quick Look", systemImage: "eye")
            }
        }

        Button {
            copyPath(for: entry)
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }

        Button {
            ui.batchRenameEntries = vm.batchRenameEntries(fallback: entry)
            ui.showBatchRename = true
        } label: {
            Label(language.effectiveLanguage == .de ? "Auswahl umbenennen…" : "Rename Selection…", systemImage: "pencil")
        }

        Divider()

        Button {
            ui.selectionBackupEntries = vm.backupEntries(fallback: entry)
            ui.showSelectionBackup = true
        } label: {
            Label("Back Up Selected Items…", systemImage: "arrow.down.doc")
        }
        .disabled(backup.isBackingUp)

        if entry.fileExtension.lowercased() == "zip" {
            Button {
                ui.archiveURL = entry.path
                ui.showArchiveInspector = true
            } label: {
                Label(language.effectiveLanguage == .de ? "Archiv prüfen…" : "Inspect Archive…", systemImage: "archivebox")
            }
        }

        Divider()

        if vm.isInCleanupQueue(entry) {
            Button {
                vm.removeFromCleanupQueue(entry)
            } label: {
                Label("Remove from Cleanup Queue", systemImage: "trash.slash")
            }
        } else {
            Button {
                vm.addToCleanupQueue(entry)
            } label: {
                Label("Add to Cleanup Queue", systemImage: "trash")
            }
        }

        if entry.isDuplicate, entry.duplicateGroupID != nil {
            Button {
                _ = vm.queueDuplicateSiblings(keeping: entry)
            } label: {
                Label("Keep This Copy and Queue Other Duplicates", systemImage: "checkmark.shield")
            }
        }

        Divider()

        Button {
            tagPickerEntry = entry
        } label: {
            Label("Add tag", systemImage: "tag")
        }

        Menu("Tags") {
            ForEach(vm.availableTags) { tag in
                Button {
                    vm.toggleTag(tag, for: entry)
                } label: {
                    Label { tag.label } icon: {
                        Image(systemName: vm.hasTag(tag, for: entry) ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
        }
    }

    private func copyPath(for entry: FileEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.pathKey, forType: .string)
    }

    private func tagMenu(for entry: FileEntry, alignment: Alignment = .center) -> some View {
        Button {
            tagPickerEntry = entry
        } label: {
            ZStack(alignment: alignment) {
                Color.clear
                tagSummary(for: entry)
            }
            .frame(width: 160, alignment: alignment)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tag-button")
        .popover(isPresented: Binding(
            get: { tagPickerEntry?.id == entry.id },
            set: { isPresented in if !isPresented { tagPickerEntry = nil } }
        )) {
            TagPickerPopover(entry: entry, newTagName: $newTagName)
                .themedWindowBackground()
                .environment(vm)
                .environment(\.locale, language.locale)
        }
    }

    @ViewBuilder
    private func tagSummary(for entry: FileEntry) -> some View {
        let tags = Array(vm.tags(for: entry)).sorted { $0.title < $1.title }
        if tags.isEmpty {
            // Je Zeile: `Text` mit Übersetzung liest dafür jedes Mal die Textdatei neu ein.
            Text(verbatim: appText("Add tag", language: language.effectiveLanguage))
                .font(.caption)
                .foregroundStyle(AppTheme.theme.textSecondary)
        } else {
            HStack(spacing: 4) {
                ForEach(tags) { tag in
                    TagPill(tag: tag)
                }
            }
        }
    }

    private func restoreColumnCustomization() {
        guard !columnCustomizationData.isEmpty,
              let restored = try? JSONDecoder().decode(TableColumnCustomization<FileTableRow>.self, from: columnCustomizationData),
              restored != columnCustomization
        else { return }
        columnCustomization = restored
    }

    private func persistColumnCustomization(_ customization: TableColumnCustomization<FileTableRow>) {
        guard let data = try? JSONEncoder().encode(customization) else { return }
        columnCustomizationData = data
    }

    // MARK: - Onboarding

    @ViewBuilder
    private var onboarding: some View {
        if vm.scanRoots.isEmpty {
            // Noch keine Orte: zum Hinzufügen auffordern.
            VStack(spacing: 14) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(AppTheme.theme.accentColor)
                Text("Add a folder to get started")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(AppTheme.theme.textPrimary)
                Text("Choose one or more folders to index. FileAtlas never modifies your files.")
                    .font(.callout)
                    .foregroundStyle(AppTheme.theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                Button {
                    vm.addFolders()
                } label: {
                    Label("Add Folder…", systemImage: "plus")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(AppTheme.theme.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        } else {
            // Orte vorhanden, aber noch nicht gescannt (z. B. nach Neustart).
            VStack(spacing: 14) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(AppTheme.theme.accentColor)
                Text("Ready to scan")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(AppTheme.theme.textPrimary)
                Text("\(vm.scanRoots.count) location(s) ready. Start a scan to index their contents.")
                    .font(.callout)
                    .foregroundStyle(AppTheme.theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                Button {
                    vm.startScan()
                } label: {
                    Label("Scan", systemImage: "arrow.clockwise")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(AppTheme.theme.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    // MARK: - Fußleiste

    /// Es gibt Dateien, aber Suche oder Filter lassen keine übrig.
    private var noMatches: some View {
        ContentUnavailableView {
            Label(language.text("Keine Dateien gefunden", "No Files Found"), systemImage: "line.3.horizontal.decrease.circle")
        } description: {
            Text(vm.hasActiveDisplayFilter
                ? language.text("Zur Suche und den eingeschalteten Filtern passt keine Datei.", "No file matches the search and the active filters.")
                : language.text("An diesem Ort liegen keine Dateien.", "There are no files in this location."))
        } actions: {
            if vm.hasActiveDisplayFilter {
                Button(language.text("Suche und Filter zurücksetzen", "Clear Search and Filters")) { vm.clearDisplayFilters() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(fileCountText)
                .contentTransition(motionEnabled ? .numericText() : .identity)
            Text("·")
            Text(ByteCountFormatter.string(fromByteCount: vm.totalSize, countStyle: .file))
            if vm.displayedDuplicateCount > 0 {
                Text("·")
                Text(duplicateCountText)
                    .foregroundStyle(AppTheme.gold)
                    .contentTransition(motionEnabled ? .numericText() : .identity)
            }
            Spacer()
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(AppTheme.theme.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(AppTheme.surfaceRaised.opacity(0.85))
        .background(.thinMaterial)
    }

    private var fileCountText: String {
        let visibleCount = vm.matchCount.formatted()
        if vm.hasActiveDisplayFilter {
            return String(
                format: appText(vm.entries.count == 1 ? "%@ of %@ file" : "%@ of %@ files", language: language.effectiveLanguage),
                visibleCount,
                vm.entries.count.formatted()
            )
        }
        return String(
            format: appText(vm.matchCount == 1 ? "%@ file" : "%@ files", language: language.effectiveLanguage),
            visibleCount
        )
    }

    private var duplicateCountText: String {
        String(
            format: appText(vm.displayedDuplicateCount == 1 ? "%@ duplicate" : "%@ duplicates", language: language.effectiveLanguage),
            vm.displayedDuplicateCount.formatted()
        )
    }

    // MARK: - Fehlerliste

    private var missingFolderCount: Int { vm.scanErrors.count(where: \.isMissing) }
    private var deniedFolderCount: Int { vm.scanErrors.count - missingFolderCount }

    private var errorBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.gold)
            Group {
                if missingFolderCount > 0 {
                    Text("\(missingFolderCount) folders unavailable")
                }
                if deniedFolderCount > 0 {
                    Text("\(deniedFolderCount) folders skipped (no permission)")
                }
            }
            .font(.caption)
            .foregroundStyle(AppTheme.theme.textSecondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(AppTheme.gold.opacity(0.08))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Laufend neue Zeilen während eines Scans und sehr lange Listen werden nicht animiert.
    private var listAnimation: Animation? {
        motionEnabled && !vm.isScanning && !vm.displaysLargeList ? FileAtlasMotion.standard : nil
    }

    private var motionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }
}

/// Eigene Ansicht, damit der laufende Zähler nicht die ganze Dateiliste neu aufbaut.
private struct ScanStatusBar: View {
    @Environment(IndexViewModel.self) private var vm
    let motionEnabled: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(AppTheme.theme.accentColor)
                .symbolEffect(.rotate, options: .repeating, isActive: vm.isScanning && motionEnabled)
            Group {
                if let autoScanLaunchMessage = vm.autoScanLaunchMessage {
                    Text(autoScanLaunchMessage)
                } else {
                    Text("Scanning…")
                }
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(AppTheme.theme.textPrimary)
            Text("\(vm.scanProgressCount) files")
                .font(.caption.monospacedDigit())
                .foregroundStyle(AppTheme.theme.accentColor)
                .contentTransition(motionEnabled ? .numericText() : .identity)
            Text(vm.currentScanPath)
                .font(.caption)
                .foregroundStyle(AppTheme.theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Cancel") { vm.cancelScan() }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.theme.accentColor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.surfaceRaised.opacity(0.85))
        .background(.thinMaterial)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
