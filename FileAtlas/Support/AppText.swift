//
//  AppText.swift
//  FileAtlas
//
//  Texte außerhalb der Views in der Sprache, die in FileAtlas eingestellt ist.
//

import SwiftUI

nonisolated extension AppLanguage {
    static let storageKey = "FileAtlas.language"

    /// Löst `.auto` auf.
    ///
    /// DACH-Regel: System-Region `DE`, `AT` oder `CH` → Deutsch, sonst Englisch.
    var resolved: AppLanguage {
        guard self == .auto else { return self }
        let region = Locale.current.region?.identifier ?? ""
        return ["DE", "AT", "CH"].contains(region) ? .de : .en
    }

    /// Die eingestellte Sprache, bereits aufgelöst.
    static var current: AppLanguage {
        (UserDefaults.standard.string(forKey: storageKey).flatMap(AppLanguage.init(rawValue:)) ?? .auto).resolved
    }
}

/// Text aus dem Übersetzungskatalog. `NSLocalizedString` richtet sich dagegen
/// nach der Sprache von macOS und nicht nach der Auswahl in FileAtlas.
///
/// Xcode findet diese Aufrufe nicht selbst: Neue Texte im Katalog mit
/// `extractionState: manual` eintragen.
nonisolated func appText(_ key: String, language: AppLanguage = .current) -> String {
    let bundle = language.resolved == .de ? germanTexts : englishTexts
    return bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
}

// Einmal geladen, weil der Export `appText` für jede Zeile aufruft.
private nonisolated let germanTexts = textBundle("de")
private nonisolated let englishTexts = textBundle("en")

private nonisolated func textBundle(_ language: String) -> Bundle? {
    Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
}

extension View {
    /// Übernimmt die in FileAtlas eingestellte Sprache. Sheets und Popover
    /// erben `\.locale` nicht und richten sich sonst nach macOS.
    func usesAppLanguage() -> some View {
        modifier(AppLanguageLocale())
    }
}

private struct AppLanguageLocale: ViewModifier {
    @Environment(LanguageManager.self) private var language

    func body(content: Content) -> some View {
        content.environment(\.locale, language.locale)
    }
}

extension FileTag {
    /// Mitgelieferte Tags bleiben unter ihrem deutschen Titel gespeichert und
    /// werden nur für die Anzeige übersetzt.
    var label: Text {
        Self.predefined.contains(self) ? Text(LocalizedStringKey(title)) : Text(verbatim: title)
    }
}

extension FileEntry {
    /// „Ordner“ oder die Dateiendung.
    var kindLabel: Text {
        isDirectory ? Text("Folder") : Text(verbatim: fileExtension.uppercased())
    }
}
