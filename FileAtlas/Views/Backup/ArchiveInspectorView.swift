import SwiftUI
import AppKit

struct ArchiveInspectorView: View {
    let archiveURL: URL

    @Environment(LanguageManager.self) private var language
    @Environment(\.dismiss) private var dismiss
    @State private var inspection: ArchiveInspection?
    @State private var selectedEntries = Set<String>()
    @State private var destination: URL?
    @State private var statusText: String?
    @State private var existingCount = 0
    @State private var showsOverwriteQuestion = false

    private func text(_ de: String, _ en: String) -> String {
        language.effectiveLanguage == .de ? de : en
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(text("Archiv prüfen", "Inspect Archive")).font(.headline)
                    Text(archiveURL.lastPathComponent).font(.caption).foregroundStyle(AppTheme.theme.textSecondary)
                }
                Spacer()
                Button(text("Fertig", "Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            if let inspection {
                Form {
                    Section(text("Integrität", "Integrity")) {
                        Label(
                            inspection.isValid ? text("ZIP-Struktur ist lesbar", "ZIP structure is readable") : text("Archiv konnte nicht bestätigt werden", "Archive could not be verified"),
                            systemImage: inspection.isValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(inspection.isValid ? AppTheme.theme.accentColor : .orange)
                        switch inspection.hashManifestVerification {
                        case .notPresent:
                            EmptyView()
                        case .verified(let fileCount):
                            Label(
                                text(
                                    "SHA-256-Manifest mit \(fileCount) \(fileCount == 1 ? "Datei" : "Dateien") bestätigt",
                                    "SHA-256 manifest verified for \(fileCount) \(fileCount == 1 ? "file" : "files")"
                                ),
                                systemImage: "checkmark.shield.fill"
                            )
                            .foregroundStyle(AppTheme.theme.accentColor)
                        case .failed(let reason):
                            Label(
                                text("SHA-256-Prüfung fehlgeschlagen: \(reason)", "SHA-256 verification failed: \(reason)"),
                                systemImage: "exclamationmark.shield.fill"
                            )
                            .foregroundStyle(.orange)
                        }
                        Text(inspection.message)
                            .font(.caption)
                            .foregroundStyle(AppTheme.theme.textSecondary)
                    }

                    Section(text("Archivinhalt", "Archive Contents")) {
                        if inspection.entries.isEmpty {
                            Text(text("Keine lesbaren Einträge", "No readable entries"))
                                .foregroundStyle(AppTheme.theme.textSecondary)
                        } else {
                            List(inspection.entries, id: \.self, selection: $selectedEntries) { entry in
                                Label(entry, systemImage: "doc")
                                    .lineLimit(1)
                            }
                            .frame(minHeight: 220)
                        }
                    }

                    Section(text("Auswahl wiederherstellen", "Restore Selection")) {
                        HStack {
                            Text(destination?.lastPathComponent ?? text("Kein Zielordner gewählt", "No destination selected"))
                                .foregroundStyle(destination == nil ? AppTheme.theme.textSecondary : AppTheme.theme.textPrimary)
                            Spacer()
                            Button(text("Auswählen…", "Choose…"), action: chooseDestination)
                        }
                        Button {
                            askBeforeOverwriting()
                        } label: {
                            Label(text("Ausgewählte Einträge wiederherstellen", "Restore Selected Entries"), systemImage: "arrow.uturn.backward")
                        }
                        .disabled(destination == nil || selectedEntries.isEmpty)
                        if let statusText {
                            Text(statusText).font(.caption).foregroundStyle(AppTheme.theme.textSecondary)
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                ProgressView(text("Archiv wird geprüft…", "Inspecting archive…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .resizableSheetFrame(width: 620, height: 740)
        .confirmationDialog(
            text("Vorhandene Dateien ersetzen?", "Replace existing files?"),
            isPresented: $showsOverwriteQuestion,
            titleVisibility: .visible
        ) {
            Button(text("Vorhandene behalten", "Keep Existing")) { restore(overwrite: false) }
            Button(text("Ersetzen", "Replace"), role: .destructive) { restore(overwrite: true) }
        } message: {
            Text(text(
                "Im Zielordner schon vorhanden: \(existingCount). Beim Ersetzen geht die Fassung im Zielordner verloren.",
                "Already in the destination folder: \(existingCount). Replacing discards the version in the destination folder."
            ))
        }
        .task {
            inspection = await Task.detached { ArchiveInspector.inspect(archiveURL) }.value
        }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = text("Auswählen", "Choose")
        guard panel.runModal() == .OK else { return }
        destination = panel.url
    }

    private func askBeforeOverwriting() {
        guard let destination else { return }
        existingCount = ArchiveInspector.existingEntries(Array(selectedEntries), in: destination).count
        if existingCount > 0 {
            showsOverwriteQuestion = true
        } else {
            restore(overwrite: false)
        }
    }

    private func restore(overwrite: Bool) {
        guard let destination else { return }
        let entries = Array(selectedEntries)
        Task {
            do {
                try await Task.detached { try ArchiveInspector.restore(entries, from: archiveURL, to: destination, overwrite: overwrite) }.value
                statusText = text("Wiederherstellung abgeschlossen.", "Restore completed.")
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            } catch {
                statusText = error.localizedDescription
            }
        }
    }
}
