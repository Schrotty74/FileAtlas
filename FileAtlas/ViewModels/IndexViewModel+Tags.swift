//
//  IndexViewModel+Tags.swift
//  FileAtlas
//
//  Tags je Dateiendung und eigene Tags.
//

import Foundation

extension IndexViewModel {
    private static let legacyFileTagsKey = "FileAtlas.fileTags"
    private static let extensionTagsKey = "FileAtlas.extensionTags"
    private static let extensionTagsMigrationKey = "FileAtlas.didMigrateFileTagsToExtensionTagsV1"
    private static let customTagsKey = "FileAtlas.customTags"

    var availableTags: [FileTag] {
        (FileTag.predefined + customTags).uniquedByTitle()
    }

    func tags(for entry: FileEntry) -> Set<FileTag> {
        extensionTags[Self.extensionKey(for: entry)] ?? []
    }

    func hasTag(_ tag: FileTag, for entry: FileEntry) -> Bool {
        tags(for: entry).contains(tag)
    }

    func toggleTag(_ tag: FileTag, for entry: FileEntry) {
        let key = Self.extensionKey(for: entry)
        var tags = extensionTags[key] ?? []
        if tags.contains(tag) {
            tags.remove(tag)
        } else {
            tags.insert(tag)
        }
        if tags.isEmpty {
            extensionTags.removeValue(forKey: key)
        } else {
            extensionTags[key] = tags
        }
        persistExtensionTags()
    }

    func addCustomTag(_ title: String) {
        let tag = FileTag(title)
        guard !tag.title.isEmpty,
              !availableTags.contains(where: { $0.title.caseInsensitiveCompare(tag.title) == .orderedSame })
        else { return }
        customTags.append(tag)
        persistCustomTags()
    }

    func removeCustomTag(_ tag: FileTag) {
        customTags.removeAll { $0 == tag }
        if selectedTagFilter == tag { selectedTagFilter = nil }
        persistCustomTags()

        var updatedExtensionTags = extensionTags
        var didChange = false

        for key in extensionTags.keys {
            guard var tags = updatedExtensionTags[key],
                  tags.remove(tag) != nil else { continue }
            if tags.isEmpty {
                updatedExtensionTags.removeValue(forKey: key)
            } else {
                updatedExtensionTags[key] = tags
            }
            didChange = true
        }

        guard didChange else { return }
        extensionTags = updatedExtensionTags
        persistExtensionTags()
    }

    func loadCustomTags() {
        let raw = UserDefaults.standard.stringArray(forKey: Self.customTagsKey) ?? []
        let loaded = raw.map { FileTag($0) }.filter { !$0.title.isEmpty }
        customTags = loaded.uniquedByTitle()
    }

    func persistCustomTags() {
        UserDefaults.standard.set(customTags.map(\.title), forKey: Self.customTagsKey)
    }

    func loadExtensionTags() {
        let defaults = UserDefaults.standard
        let storedExtensionTags = defaults.dictionary(forKey: Self.extensionTagsKey) as? [String: [String]] ?? [:]

        if defaults.bool(forKey: Self.extensionTagsMigrationKey) {
            extensionTags = Self.loadedExtensionTags(from: storedExtensionTags)
        } else {
            let legacyFileTags = defaults.dictionary(forKey: Self.legacyFileTagsKey) as? [String: [String]] ?? [:]
            extensionTags = Self.migratedExtensionTags(
                fromLegacyFileTags: legacyFileTags,
                existingExtensionTags: storedExtensionTags
            )
            persistExtensionTags()
            defaults.removeObject(forKey: Self.legacyFileTagsKey)
            defaults.set(true, forKey: Self.extensionTagsMigrationKey)
        }

        let tagsFromFiles = extensionTags.values.flatMap { $0 }
        let migratedCustomTags = tagsFromFiles.filter { tag in
            !FileTag.predefined.contains { predefined in
                predefined.title.caseInsensitiveCompare(tag.title) == .orderedSame
            }
        }
        customTags = (customTags + migratedCustomTags).uniquedByTitle()
        persistCustomTags()
    }

    func persistExtensionTags() {
        let raw = extensionTags.mapValues { $0.map(\.rawValue) }
        UserDefaults.standard.set(raw, forKey: Self.extensionTagsKey)
    }

    /// Sammel-Key für Dateien ohne Endung (z. B. `Makefile`, `Dockerfile`), damit deren Tags
    /// beim Laden/Migrieren nicht verworfen werden.
    private nonisolated static let noExtensionTagKey = "__no_extension__"

    nonisolated static func loadedExtensionTags(from raw: [String: [String]]) -> [String: Set<FileTag>] {
        var loadedTags: [String: Set<FileTag>] = [:]
        for (rawExtension, storedTags) in raw {
            let key = normalizedExtensionKey(rawExtension)
            loadedTags[key, default: []].formUnion(storedTags.map { FileTag(rawValue: $0) })
        }
        return loadedTags
    }

    private nonisolated static func migratedExtensionTags(
        fromLegacyFileTags legacyFileTags: [String: [String]],
        existingExtensionTags: [String: [String]]
    ) -> [String: Set<FileTag>] {
        var migratedTags = loadedExtensionTags(from: existingExtensionTags)
        for (path, storedTags) in legacyFileTags {
            let key = normalizedExtensionKey(URL(fileURLWithPath: path).pathExtension)
            migratedTags[key, default: []].formUnion(storedTags.map { FileTag(rawValue: $0) })
        }
        return migratedTags
    }

    private nonisolated static func extensionKey(for entry: FileEntry) -> String {
        normalizedExtensionKey(entry.fileExtension)
    }

    private nonisolated static func normalizedExtensionKey(_ rawExtension: String) -> String {
        let key = FilterPreset.normalize(rawExtension)
        return key.isEmpty ? noExtensionTagKey : key
    }
}

extension Array where Element == FileTag {
    func uniquedByTitle() -> [FileTag] {
        var seen = Set<String>()
        var result: [FileTag] = []
        for tag in self where !tag.title.isEmpty {
            let key = tag.title.lowercased()
            if seen.insert(key).inserted {
                result.append(tag)
            }
        }
        return result
    }
}
