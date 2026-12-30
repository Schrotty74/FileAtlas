//
//  TagPickerPopover.swift
//  FileAtlas
//
//  Tag-Auswahl und Tag-Darstellung der Dateiliste.
//

import SwiftUI

struct TagPickerPopover: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    let entry: FileEntry
    @Binding var newTagName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tags")
                .font(.headline)

            if !suggestedTags.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Suggested")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.theme.textSecondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(suggestedTags) { tag in
                            Button {
                                applySuggestedTag(tag)
                            } label: {
                                TagPill(tag: tag)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("tag-option-\(tag.title.lowercased())")
                        }
                    }
                }

                Divider()
            }

            ForEach(vm.availableTags) { tag in
                HStack {
                    Button {
                        toggleTag(tag)
                    } label: {
                        HStack {
                            Image(systemName: vm.hasTag(tag, for: entry) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(vm.hasTag(tag, for: entry) ? AppTheme.theme.accentColor : AppTheme.theme.textSecondary)
                            TagPill(tag: tag)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if !FileTag.predefined.contains(where: { $0.title == tag.title }) {
                        Button {
                            dismissThenPerform {
                                vm.removeCustomTag(tag)
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.theme.textSecondary)
                    }
                }
            }

            Divider()

            HStack {
                TextField("Eigenes Tag", text: $newTagName)
                    .onSubmit(addTag)
                Button("Add") { addTag() }
                    .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 260)
    }

    private var suggestedTags: [FileTag] {
        var titles: [String] = []

        switch FilterPreset.normalize(entry.fileExtension) {
        case "mp4", "mov", "avi", "mkv", "m4v":
            titles.append("Video")
        case "mp3", "aac", "flac", "wav", "m4a":
            titles.append("Audio")
        case "jpg", "jpeg", "png", "gif", "heic", "raw", "cr2", "arw":
            titles.append(appText("Foto"))
        case "pdf", "docx", "doc", "pages":
            titles.append(appText("Dokument"))
        case "xlsx", "xls", "numbers", "csv":
            titles.append(appText("Tabelle"))
        case "pptx", "ppt", "key":
            titles.append(appText("Präsentation"))
        case "zip", "dmg", "rar", "7z":
            titles.append(appText("Archiv"))
        case "exe", "pkg", "msi", "apk":
            titles.append("Installer")
        case "app":
            titles.append("App")
        case "swift", "py", "js", "ts", "html", "css", "json":
            titles.append("Code")
        default:
            break
        }

        let folderPath = entry.path.deletingLastPathComponent().path(percentEncoded: false)
        let normalizedPath = folderPath.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if normalizedPath.contains("rechnung") || normalizedPath.contains("invoice") {
            titles.append(appText("Rechnung"))
        }
        if normalizedPath.contains("backup") {
            titles.append("Backup")
        }
        if normalizedPath.contains("download") {
            titles.append("Download")
        }
        if normalizedPath.contains("desktop") {
            titles.append("Desktop")
        }

        var seen = Set<String>()
        return titles
            .map { FileTag($0) }
            .filter { !$0.title.isEmpty }
            .filter { tag in
                seen.insert(tag.title.lowercased()).inserted
                    && !vm.hasTag(tag, for: entry)
            }
    }

    private func applySuggestedTag(_ tag: FileTag) {
        applyTag(tag, addToCustomTags: true)
    }

    private func toggleTag(_ tag: FileTag) {
        applyTag(tag, addToCustomTags: false)
    }

    private func addTag() {
        let tag = FileTag(newTagName)
        applyTag(tag, addToCustomTags: true)
        newTagName = ""
    }

    private func applyTag(_ tag: FileTag, addToCustomTags: Bool) {
        guard !tag.title.isEmpty else {
            return
        }

        let isNewlyApplied = !vm.hasTag(tag, for: entry)

        dismissThenPerform {
            if addToCustomTags {
                vm.addCustomTag(tag.title)
            }

            if isNewlyApplied || !addToCustomTags {
                vm.toggleTag(tag, for: entry)
            }
        }
    }

    private func dismissThenPerform(_ action: @escaping @MainActor () -> Void) {
        dismiss()
        Task { @MainActor in
            action()
        }
    }
}

struct TagPill: View {
    let tag: FileTag

    var body: some View {
        tag.label
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
    }

    private var foreground: Color {
        switch tag.title.lowercased() {
        case FileTag.important.title.lowercased(): return AppTheme.gold
        case FileTag.delete.title.lowercased(): return .red
        case FileTag.checked.title.lowercased(): return AppTheme.theme.accentColor
        case FileTag.favorite.title.lowercased(): return .purple
        default: return AppTheme.theme.secondaryColor
        }
    }

    private var background: Color { foreground.opacity(0.16) }
}
