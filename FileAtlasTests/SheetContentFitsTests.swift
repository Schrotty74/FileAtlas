//
//  SheetContentFitsTests.swift
//  FileAtlasTests
//

import AppKit
import SwiftUI
import Testing
@testable import FileAtlas

/// Öffnet die Formulare der App als Sheet und misst, ob unten Inhalt verdeckt ist.
@MainActor
struct SheetContentFitsTests {
    private static let location = URL(filePath: "/Users/Shared/Beispiele/Dokumente")
    private static let fullRule = AlertRule(
        name: "Alte Dateien", extensions: ["dmg", "pkg", "iso"], minimumSize: 100_000_000, olderThanDays: 90)
    private static let files = (1...6).map { index in
        FileEntry(
            name: "Rechnung \(index).pdf", path: location.appending(path: "Rechnung \(index).pdf"), size: 240_000,
            created: .now, modified: .now, fileExtension: "pdf", isDirectory: false)
    }

    /// Platz einer Einstellungsseite: Einstellungen ohne Seitenleiste (227) und Kopfzeile (57).
    private static func page(_ view: some View) -> AnyView { AnyView(view.frame(width: 533, height: 723)) }

    @Test(arguments: [AppLanguage.de, .en])
    func formsShowTheirWholeContent(language: AppLanguage) async throws {
        try await check(language, [
            ("Regel", AnyView(AlertRuleEditorView(original: Self.fullRule))),
            ("Auswahl sichern", AnyView(SelectionBackupView(entries: Self.files))),
            ("Filterset", AnyView(PresetEditorView(original: nil))),
            ("Backup", AnyView(BackupSettingsView(location: Self.location))),
            ("Umbenennen", AnyView(BatchRenameView(entries: Self.files))),
        ])
    }

    @Test(arguments: [AppLanguage.de, .en])
    func settingsPagesShowTheirWholeContent(language: AppLanguage) async throws {
        try await check(language, [
            ("Darstellung", Self.page(AppearanceSettingsSection())),
            ("Sprache", Self.page(LanguageSettingsSection())),
            ("Scan", Self.page(ScanSettingsSection(cacheClearMessage: .constant(nil)))),
            ("Ignorierte Ordner", Self.page(IgnoredFoldersSettingsSection(newIgnoredFolder: .constant("")))),
            ("Filtersets", Self.page(FilterSetsSettingsSection { _ in })),
            ("Filter", Self.page(FilterSettingsSection(filterByDate: .constant(true)))),
            ("Regeln", Self.page(RulesSettingsSection { _ in })),
            ("Sammlungen", Self.page(SmartCollectionsSettingsSection())),
            ("Einstellungen sichern", Self.page(SettingsBackupSection())),
            ("KI-Agenten", Self.page(MCPSettingsSection())),
            ("Info", Self.page(InfoContactSettingsSection())),
        ])
    }

    /// Diese Inhalte können höher als ein kleiner Bildschirm sein. Hier zählt, dass man das Fenster größer ziehen kann.
    @Test(arguments: [AppLanguage.de, .en])
    func longSheetsCanBeResized(language: AppLanguage) async throws {
        for view in [AnyView(SmartCollectionEditorView(original: nil)), AnyView(MainSettingsPanel())] {
            try await present(view, language) { sheet in
                #expect(sheet.styleMask.contains(.resizable))
            }
        }
    }

    /// Das Zahnrad öffnet die Einstellungen als Sheet. Ein Klick links muss dort die Seite wechseln.
    @Test func sidebarClickChangesSettingsPage() async throws {
        let window = try await open(AnyView(MainSettingsPanel()), .de)
        defer { window.close() }
        let sheet = try #require(window.attachedSheet)
        defer { window.endSheet(sheet) }
        let content = try #require(sheet.contentView)
        let pageHeight = { Self.scrollViews(in: content).last?.documentView?.frame.height }
        let before = pageHeight()
        // Zeile „KI-Agenten (MCP)“, 410 Punkte unter dem oberen Rand. Die Liste baut ihre Zeilen verzögert auf.
        let point = NSPoint(x: 90, y: sheet.frame.height - 410)
        for _ in 0..<40 where content.hitTest(point) is NSTableView { try await Task.sleep(for: .milliseconds(50)) }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: sheet.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.postEvent(event, atStart: false)
        }
        for _ in 0..<40 where pageHeight() == before { try await Task.sleep(for: .milliseconds(50)) }
        #expect(pageHeight() != before)
    }

    private func check(_ language: AppLanguage, _ views: [(String, AnyView)]) async throws {
        for (name, view) in views {
            try await present(view, language) { sheet in
                let hidden = Self.scrollViews(in: sheet.contentView).map { scroll in
                    (scroll.documentView?.frame.height ?? 0) + scroll.contentInsets.top + scroll.contentInsets.bottom
                        - scroll.contentView.bounds.height
                }
                #expect(!hidden.isEmpty, "\(name): kein Formular gefunden")
                #expect(hidden.allSatisfy { $0 <= 0 }, "\(name) (\(language.rawValue)): \(hidden) Punkte verdeckt")
            }
        }
    }

    private func present(_ view: AnyView, _ language: AppLanguage, _ body: (NSWindow) throws -> Void) async throws {
        let window = try await open(view, language)
        defer { window.close() }
        let sheet = try #require(window.attachedSheet)
        defer { window.endSheet(sheet) }
        try body(sheet)
    }

    private func open(_ view: AnyView, _ appLanguage: AppLanguage) async throws -> NSWindow {
        let saved = UserDefaults.standard.string(forKey: AppLanguage.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: AppLanguage.storageKey) }
        let language = LanguageManager()
        language.language = appLanguage
        let host = Color.clear.frame(width: 900, height: 700)
            .sheet(isPresented: .constant(true)) { view.usesAppLanguage().themedWindowBackground() }
            .environment(IndexViewModel())
            .environment(BackupManager())
            .environment(UIState())
            .environment(AppearanceManager())
            .environment(MotionPreferences())
            .environment(TooltipPreferences())
            .environment(language)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: host)
        window.orderBack(nil)
        for _ in 0..<40 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))
        return window
    }

    private static func scrollViews(in view: NSView?) -> [NSScrollView] {
        guard let view else { return [] }
        return (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrollViews(in: $0) }
    }
}
