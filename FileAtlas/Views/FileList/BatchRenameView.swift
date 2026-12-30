import SwiftUI

struct BatchRenameView: View {
    let entries: [FileEntry]

    @Environment(IndexViewModel.self) private var vm
    @Environment(LanguageManager.self) private var language
    @Environment(\.dismiss) private var dismiss
    @State private var prefix = ""
    @State private var suffix = ""
    @State private var addsNumber = false
    @State private var startingAt = 1
    @State private var showsConfirmation = false
    @State private var isRenaming = false
    @State private var statusText: String?
    /// Nach dem Umbenennen zeigen die Einträge noch auf die alten Namen, ein zweiter Lauf wäre falsch.
    @State private var isFinished = false

    private func text(_ german: String, _ english: String) -> String {
        language.effectiveLanguage == .de ? german : english
    }

    private var plans: [BatchRenamePlan] {
        BatchRenamePlanner.plans(
            for: entries,
            prefix: prefix,
            suffix: suffix,
            addsNumber: addsNumber,
            startingAt: max(1, startingAt)
        )
    }

    private var validationError: String? {
        BatchRenamePlanner.validationError(for: plans)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(text("Stapel umbenennen", "Batch Rename")).font(.headline)
                    Text(entries.count == 1
                        ? text("1 ausgewähltes Element", "1 selected item")
                        : text("\(entries.count) ausgewählte Elemente", "\(entries.count) selected items"))
                        .font(.caption)
                        .foregroundStyle(AppTheme.theme.textSecondary)
                }
                Spacer()
                Button(text("Fertig", "Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section(text("Namensregel", "Naming Rule")) {
                    TextField(text("Präfix", "Prefix"), text: $prefix)
                    TextField(text("Suffix", "Suffix"), text: $suffix)
                    Toggle(text("Fortlaufende Nummer hinzufügen", "Add sequential number"), isOn: $addsNumber)
                    if addsNumber {
                        Stepper(text("Start bei \(max(1, startingAt))", "Start at \(max(1, startingAt))"), value: $startingAt, in: 1...999_999)
                    }
                }
                .disabled(isRenaming || isFinished)

                Section(text("Vorschau", "Preview")) {
                    List(plans) { plan in
                        HStack(spacing: 8) {
                            Text(plan.source.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(AppTheme.theme.textSecondary)
                            Text(plan.destination.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(AppTheme.theme.textPrimary)
                        }
                        .font(.caption)
                    }
                    .frame(minHeight: 170)

                    if isRenaming || statusText != nil {
                        // Die alten Namen gibt es nicht mehr, eine Prüfung würde nur falsch warnen.
                        Text(statusText ?? text("Wird umbenannt …", "Renaming…")).font(.caption)
                    } else if let validationError {
                        Label(validationError, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Text(text("Bestehende Dateien werden nie überschrieben.", "Existing files are never overwritten."))
                            .font(.caption)
                            .foregroundStyle(AppTheme.theme.textSecondary)
                    }
                }

            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button(text("Abbrechen", "Cancel")) { dismiss() }
                Spacer()
                Button {
                    showsConfirmation = true
                } label: {
                    Label(plans.count == 1
                        ? text("1 Element umbenennen", "Rename 1 item")
                        : text("\(plans.count) Elemente umbenennen", "Rename \(plans.count) items"), systemImage: "pencil")
                }
                .disabled(validationError != nil || isRenaming || isFinished)
            }
            .padding()
        }
        .frame(width: 680, height: 610)
        .onChange(of: plans) {
            // Die Meldung gehört zum letzten Versuch und würde neue Hinweise verdecken.
            if !isRenaming, !isFinished { statusText = nil }
        }
        .confirmationDialog(
            text("Umbenennung ausführen?", "Apply rename?"),
            isPresented: $showsConfirmation,
            titleVisibility: .visible
        ) {
            Button(text("Jetzt umbenennen", "Rename Now")) {
                performRename()
            }
        } message: {
            Text(text("Die Vorschau wird auf die ausgewählten Elemente angewendet. Diese Aktion kann in FileAtlas nicht rückgängig gemacht werden.", "The preview will be applied to the selected items. This action cannot be undone in FileAtlas."))
        }
    }

    private func performRename() {
        let plans = plans
        isRenaming = true
        Task {
            let result = await vm.applyBatchRename(plans)
            if result.failures.isEmpty {
                statusText = result.renamedCount == 1
                    ? text("1 Element wurde umbenannt.", "Renamed 1 item.")
                    : text("\(result.renamedCount) Elemente wurden umbenannt.", "Renamed \(result.renamedCount) items.")
            } else {
                statusText = text(
                    "\(result.renamedCount) umbenannt. \(result.failures.joined(separator: " "))",
                    "Renamed \(result.renamedCount). \(result.failures.joined(separator: " "))"
                )
            }
            isFinished = result.renamedCount > 0
            isRenaming = false
        }
    }
}
