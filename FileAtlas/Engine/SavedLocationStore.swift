//
//  SavedLocationStore.swift
//  FileAtlas
//
//  Speichert die hinzugefügten Orte als Security-Scoped Bookmarks.
//

import Foundation

struct SavedLocationStore {
    static let key = "FileAtlas.bookmarks"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var bookmarks: [Data] {
        get { defaults.array(forKey: Self.key) as? [Data] ?? [] }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }

    /// Liefert die erreichbaren Orte. Nicht erreichbare bleiben gespeichert, etwa bei
    /// einem nicht angeschlossenen Laufwerk, und erscheinen beim nächsten Start wieder.
    func load() -> [URL] {
        var urls: [URL] = []
        var changed = false

        let refreshed = bookmarks.map { data in
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else { return data }
            urls.append(url)

            // macOS hat das Bookmark als veraltet markiert: erneuern, solange
            // der Sicherheitsbereich noch gewährt ist.
            guard isStale else { return data }
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard let fresh = Self.bookmark(for: url) else { return data }
            changed = true
            return fresh
        }

        if changed { bookmarks = refreshed }
        return urls
    }

    /// Speichert einen Ort und ersetzt dabei einen älteren Eintrag für denselben Pfad.
    func add(_ url: URL) {
        guard let data = Self.bookmark(for: url) else { return }
        remove(url)
        bookmarks.append(data)
    }

    func remove(_ url: URL) {
        let path = Self.comparablePath(url.path(percentEncoded: false))
        bookmarks = bookmarks.filter { data in
            Self.storedPath(in: data).map(Self.comparablePath) != path
        }
    }

    private static func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Pfad eines Bookmarks. Funktioniert auch, wenn der Ort gerade nicht erreichbar ist.
    private static func storedPath(in data: Data) -> String? {
        var isStale = false
        if let url = try? URL(
            resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale
        ) {
            return url.path(percentEncoded: false)
        }
        return URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path
    }

    /// Pfad aus dem Bookmark einer anderen FileAtlas-Version. macOS bindet die Freigabe
    /// an die App, die sie angelegt hat, der Pfad lässt sich trotzdem auflösen.
    nonisolated static func path(inForeignBookmark data: Data) -> String? {
        var isStale = false
        if let url = try? URL(
            resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale
        ) {
            return url.path(percentEncoded: false)
        }
        return URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path
    }

    private static func comparablePath(_ path: String) -> String {
        URL(filePath: path).resolvingSymlinksInPath().standardizedFileURL.pathComponents.joined(separator: "/")
    }
}
