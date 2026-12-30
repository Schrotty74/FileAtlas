//
//  ChannelTransferViews.swift
//  FileAtlas
//
//  Übernahme zwischen Final und Beta: Frage beim ersten Start und Abschnitt in den
//  Einstellungen.
//

import SwiftUI

/// Texte für Frage, Bestätigung und Ergebnis.
struct ChannelTransferTexts {
    let source: ChannelTransfer
    let language: LanguageManager

    private func text(_ german: String, _ english: String) -> String { language.text(german, english) }

    var question: String {
        text("Daten aus der \(source.name) übernehmen?", "Copy Data from the \(source.name) Version?")
    }

    var offer: String {
        text(
            "Auf diesem Mac gibt es Daten der \(source.name)-Version. FileAtlas kann Einstellungen, Filtersets, Orte und Scans von dort kopieren. Die \(source.name) bleibt unverändert.",
            "This Mac has data from the \(source.name) version. FileAtlas can copy its settings, filter sets, locations, and scans. The \(source.name) version stays unchanged."
        )
    }

    var offerLater: String {
        text(
            "Du kannst das auch später unter Einstellungen > Einstellungen sichern tun.",
            "You can also do this later under Settings > Back Up Settings."
        )
    }

    var confirmation: String {
        text(
            "Deine jetzigen Einstellungen und Filtersets werden durch die der \(source.name) ersetzt. Das lässt sich nicht rückgängig machen. Orte, Scans und Ordner-Backups werden nur ergänzt. Die \(source.name) bleibt unverändert.",
            "Your current settings and filter sets will be replaced with those from the \(source.name) version. This cannot be undone. Locations, scans, and folder backups are only added. The \(source.name) version stays unchanged."
        )
    }

    func result(_ report: ChannelTransfer.Report) -> String {
        var lines = [text(
            "Daten übernommen. Kopierte Scans: \(report.scanCount).",
            "Data copied. Scans copied: \(report.scanCount)."
        )]
        if !report.missingFolders.isEmpty {
            let list = report.missingFolders.joined(separator: ", ")
            lines.append(text("Nicht gefunden und deshalb nicht verknüpft: \(list)", "Not found and therefore not linked: \(list)"))
        }
        if !report.pausedSchedules.isEmpty {
            let list = report.pausedSchedules.joined(separator: ", ")
            lines.append(text(
                "Backup-Zeitplan hier ausgeschaltet, damit nicht beide Versionen sichern: \(list)",
                "Backup schedule turned off here so that the two versions don't both back up: \(list)"
            ))
        }
        return lines.joined(separator: "\n")
    }

    func failure(_ error: any Error) -> String {
        text("Die Übernahme ist fehlgeschlagen: ", "Copying the data failed: ") + error.localizedDescription
    }
}

/// Fragt einmal, solange diese Version noch leer ist und die andere Daten hat.
struct ChannelTransferOffer: ViewModifier {
    @Environment(IndexViewModel.self) private var vm
    @Environment(AppearanceManager.self) private var appearance
    @Environment(LanguageManager.self) private var language
    @Environment(MotionPreferences.self) private var motion
    @Environment(TooltipPreferences.self) private var tooltips
    @Environment(BackupManager.self) private var backup

    @AppStorage("FileAtlas.didAnswerChannelTransferOffer") private var didAnswer = false
    @State private var isAsking = false
    @State private var resultMessage: String?

    private let source = ChannelTransfer.current

    func body(content: Content) -> some View {
        content
            .task {
                guard !didAnswer, !vm.hasUserContent, let source, source.hasContent else { return }
                isAsking = true
            }
            .alert(texts?.question ?? "", isPresented: $isAsking, presenting: source) { source in
                Button(language.text("Übernehmen", "Copy Data")) {
                    didAnswer = true
                    Task { await transfer(from: source) }
                }
                .keyboardShortcut(.defaultAction)
                Button(language.text("Leer starten", "Start Empty"), role: .cancel) { didAnswer = true }
            } message: { _ in
                Text(verbatim: [texts?.offer, texts?.offerLater].compactMap(\.self).joined(separator: "\n\n"))
            }
            .alert(
                language.text("Übernahme", "Data Transfer"),
                isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } }),
                presenting: resultMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(verbatim: message)
            }
    }

    private var texts: ChannelTransferTexts? {
        source.map { ChannelTransferTexts(source: $0, language: language) }
    }

    private func transfer(from source: ChannelTransfer) async {
        do {
            let report = try await source.run(
                into: vm, appearance: appearance, language: language, motion: motion, tooltips: tooltips, backup: backup
            )
            resultMessage = texts?.result(report)
        } catch {
            resultMessage = texts?.failure(error)
        }
    }
}

/// Abschnitt unter „Einstellungen sichern“. Fehlt, wenn die andere Version keine Daten hat.
struct ChannelTransferSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(AppearanceManager.self) private var appearance
    @Environment(LanguageManager.self) private var language
    @Environment(MotionPreferences.self) private var motion
    @Environment(TooltipPreferences.self) private var tooltips
    @Environment(BackupManager.self) private var backup

    @State private var source: ChannelTransfer?
    @State private var isConfirming = false
    @State private var isRunning = false
    @State private var message: String?
    @State private var isError = false

    init(source: ChannelTransfer? = .current) {
        _source = State(initialValue: source.flatMap { $0.hasContent ? $0 : nil })
    }

    var body: some View {
        if let source {
            let texts = ChannelTransferTexts(source: source, language: language)
            Section {
                HStack {
                    Button(
                        language.text("Daten aus der \(source.name) übernehmen…", "Copy Data from the \(source.name) Version…"),
                        systemImage: "arrow.right.doc.on.clipboard"
                    ) { isConfirming = true }
                        .disabled(isRunning || vm.isScanning || backup.isBackingUp)
                    if isRunning { ProgressView().controlSize(.small) }
                }
                if let message {
                    Label(message, systemImage: isError ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(isError ? Color.orange : AppTheme.theme.accentColor)
                }
            } header: {
                Text(verbatim: language.text("Andere Version auf diesem Mac", "Other Version on This Mac"))
            } footer: {
                Text(verbatim: language.text(
                    "Final und Beta haben getrennte Daten. Kopiert werden Einstellungen, Filtersets, Orte und Scans. Backup-Passwörter gibst du neu ein, Backup-Zeitpläne schaltest du selbst wieder ein.",
                    "The final and beta versions keep separate data. This copies settings, filter sets, locations, and scans. You need to enter backup passwords again and turn backup schedules back on yourself."
                ))
            }
            .alert(texts.question, isPresented: $isConfirming) {
                Button(language.text("Übernehmen", "Copy Data"), role: .destructive) {
                    Task { await transfer(from: source, texts: texts) }
                }
                Button(language.text("Abbrechen", "Cancel"), role: .cancel) {}
            } message: {
                Text(verbatim: texts.confirmation)
            }
        }
    }

    private func transfer(from source: ChannelTransfer, texts: ChannelTransferTexts) async {
        isRunning = true
        defer { isRunning = false }
        do {
            let report = try await source.run(
                into: vm, appearance: appearance, language: language, motion: motion, tooltips: tooltips, backup: backup
            )
            message = texts.result(report)
            isError = !report.missingFolders.isEmpty
        } catch {
            message = texts.failure(error)
            isError = true
        }
    }
}
