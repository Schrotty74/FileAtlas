import Foundation
import Testing
@testable import FileAtlas

struct AppTextTests {
    @Test(arguments: [
        ("%lld files", 1, "1 Datei", "1 file"),
        ("%lld files", 2, "2 Dateien", "2 files"),
        ("%lld files", 0, "0 Dateien", "0 files"),
        ("%lld folders unavailable", 1, "1 Ordner nicht erreichbar", "1 folder unavailable"),
        ("Move %lld items to Trash?", 1, "1 Element in den Papierkorb legen?", "Move 1 item to Trash?"),
    ])
    func countsUseSingularAndPlural(key: String, count: Int, german: String, english: String) {
        #expect(String(format: appText(key, language: .de), count) == german)
        #expect(String(format: appText(key, language: .en), count) == english)
    }

    /// Unabhängig von der Sprache des Macs müssen beide App-Sprachen liefern.
    @Test(arguments: [
        ("Backup completed.", "Backup abgeschlossen.", "Backup completed."),
        ("Schnellzugriff", "Schnellzugriff", "Quick Access"),
        ("Änderungsdatum", "Änderungsdatum", "Date Modified"),
        ("Wichtig", "Wichtig", "Important"),
    ])
    func textFollowsTheAppLanguage(key: String, german: String, english: String) {
        #expect(appText(key, language: .de) == german)
        #expect(appText(key, language: .en) == english)
    }

    @Test func numberedTextKeepsItsOrder() {
        #expect(String(format: appText("Seite %lld von %lld", language: .en), 2, 5) == "Page 2 of 5")
        #expect(String(format: appText("Seite %lld von %lld", language: .de), 2, 5) == "Seite 2 von 5")
    }
}
