//
//  LanguageManager.swift
//  FileAtlas
//
//  Sprachsteuerung mit DACH-Regel und manuellem Override, persistiert.
//

import SwiftUI

@Observable
final class LanguageManager {

    var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: AppLanguage.storageKey) }
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: AppLanguage.storageKey)
        self.language = stored.flatMap(AppLanguage.init(rawValue:)) ?? .auto
    }

    /// Tatsächlich angewandte Sprache nach Auflösung von `.auto`.
    var effectiveLanguage: AppLanguage { language.resolved }

    /// Wählt den Text passend zur angewandten Sprache.
    func text(_ german: String, _ english: String) -> String {
        effectiveLanguage == .de ? german : english
    }

    /// Locale, das die Views über `\.locale` erhalten.
    var locale: Locale {
        Locale(identifier: effectiveLanguage == .de ? "de" : "en")
    }
}
