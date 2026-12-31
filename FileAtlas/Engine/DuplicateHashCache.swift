//
//  DuplicateHashCache.swift
//  FileAtlas
//
//  Merkt sich Prüfsummen, damit die Duplikatsuche unveränderte Dateien nicht erneut liest.
//

import CryptoKit
import Foundation

/// SHA-256 als Wert, der sich direkt speichern und vergleichen lässt.
nonisolated struct SHA256Value: Hashable, Sendable {
    let words: SIMD4<UInt64>

    init(_ digest: SHA256Digest) {
        words = digest.withUnsafeBytes { $0.loadUnaligned(as: SIMD4<UInt64>.self) }
    }

    init(words: SIMD4<UInt64>) {
        self.words = words
    }
}

/// Erkennt eine Datei samt Stand wieder. Ändert sich etwas daran, passt die Prüfsumme nicht mehr.
nonisolated struct FileFingerprint: Hashable, Sendable {
    let value: SHA256Value
    /// Manche Datenträger speichern Zeiten nur auf zwei Sekunden genau. Eine gerade
    /// geänderte Datei könnte sich sonst unbemerkt noch einmal ändern.
    let isSettled: Bool

    init?(path: String, now: Date = Date()) {
        var info = stat()
        guard Self.isReliable(fileSystem: Self.fileSystem(of: path)), stat(path, &info) == 0 else { return nil }

        // Die Statusänderung (ctime) lässt sich anders als das Änderungsdatum nicht zurücksetzen.
        let numbers = [
            Int64(info.st_size), Int64(bitPattern: UInt64(info.st_ino)),
            Int64(info.st_mtimespec.tv_sec), Int64(info.st_mtimespec.tv_nsec),
            Int64(info.st_ctimespec.tv_sec), Int64(info.st_ctimespec.tv_nsec),
        ]
        var hasher = SHA256()
        numbers.withUnsafeBytes { hasher.update(bufferPointer: $0) }
        hasher.update(data: Data(path.utf8))
        value = SHA256Value(hasher.finalize())

        let lastChange = max(info.st_mtimespec.tv_sec, info.st_ctimespec.tv_sec)
        isSettled = Int(now.timeIntervalSince1970) - lastChange > 3
    }

    /// Andere Dateisysteme wie exFAT haben keine eigene Statusänderung. Dort bliebe eine geänderte
    /// Datei mit zurückgesetztem Datum unbemerkt, deshalb wird sie jedes Mal gelesen.
    static func isReliable(fileSystem: String?) -> Bool {
        fileSystem == "apfs" || fileSystem == "hfs"
    }

    private static func fileSystem(of path: String) -> String? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        return withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// Die Datei enthält nur Prüfsummen, keine Namen oder Pfade.
nonisolated struct DuplicateHashCache: Sendable {
    struct Record: Sendable {
        var digest: SHA256Value
        /// Tage seit 1970, an denen die Prüfsumme zuletzt gebraucht wurde.
        var lastUsedDay: Int32
    }

    static let retentionDays: Int32 = 90
    private static let refreshDays: Int32 = 7
    private static let header = Data("FADH0001".utf8)
    private static let recordSize = 68

    static var defaultURL: URL {
        SnapshotStore.appSupportDirectory.appending(path: "duplicate-hashes.bin")
    }

    private(set) var records: [SHA256Value: Record] = [:]
    private var hasChanges = false
    private let today: Int32

    init(today: Int32 = Self.day(of: Date())) {
        self.today = today
    }

    /// Eine fehlende oder beschädigte Datei ergibt einen leeren Speicher.
    init(contentsOf url: URL, today: Int32 = Self.day(of: Date())) {
        self.init(today: today)
        guard let data = try? Data(contentsOf: url), data.starts(with: Self.header) else { return }
        let bytes = data.count - Self.header.count
        guard bytes.isMultiple(of: Self.recordSize) else { return }

        records.reserveCapacity(bytes / Self.recordSize)
        data.withUnsafeBytes { buffer in
            for offset in stride(from: Self.header.count, to: data.count, by: Self.recordSize) {
                let day = buffer.loadUnaligned(fromByteOffset: offset + 64, as: Int32.self)
                guard today - day <= Self.retentionDays else {
                    hasChanges = true
                    continue
                }
                let key = buffer.loadUnaligned(fromByteOffset: offset, as: SIMD4<UInt64>.self)
                let digest = buffer.loadUnaligned(fromByteOffset: offset + 32, as: SIMD4<UInt64>.self)
                records[SHA256Value(words: key)] = Record(digest: SHA256Value(words: digest), lastUsedDay: day)
            }
        }
    }

    static func day(of date: Date) -> Int32 {
        Int32(date.timeIntervalSince1970 / 86_400)
    }

    func digest(for fingerprint: FileFingerprint) -> SHA256Value? {
        records[fingerprint.value]?.digest
    }

    mutating func remember(_ digest: SHA256Value, for fingerprint: FileFingerprint) {
        if let known = records[fingerprint.value], known.digest == digest,
           today - known.lastUsedDay < Self.refreshDays { return }
        records[fingerprint.value] = Record(digest: digest, lastUsedDay: today)
        hasChanges = true
    }

    /// Ohne Speicherplatz oder Schreibrecht liest der nächste Scan die Dateien einfach wieder.
    mutating func saveIfNeeded(to url: URL) {
        guard hasChanges else { return }
        var data = Self.header
        data.reserveCapacity(Self.header.count + records.count * Self.recordSize)
        for (key, record) in records {
            withUnsafeBytes(of: key.words) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: record.digest.words) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: record.lastUsedDay) { data.append(contentsOf: $0) }
        }
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        hasChanges = false
    }

    static func remove(at url: URL = defaultURL) {
        try? FileManager.default.removeItem(at: url)
    }
}
