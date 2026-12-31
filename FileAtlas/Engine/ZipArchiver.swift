//
//  ZipArchiver.swift
//  FileAtlas
//
//  In-Process-ZIP-Writer ohne externe Abhängigkeiten.
//  - Kompression: DEFLATE via `Compression`
//  - Optionale Verschlüsselung: WinZip AES-256 (AE-2) via CommonCrypto
//    (PBKDF2-HMAC-SHA1 → AES-256-CTR → HMAC-SHA1-Auth)
//  - Zip64 für Archive/Dateien > 4 GB
//
//  Ergebnis ist ein Standard-ZIP, das mit Keka/7-Zip/WinZip (verschlüsselt) bzw.
//  jedem Programm (unverschlüsselt) entpackt werden kann.
//

import Foundation
import Compression
import CommonCrypto
import Security

nonisolated struct ZipArchiver {

    enum ZipError: Error { case cannotCreateFile, cancelled, noReadableFiles }

    private static let zip64Threshold: UInt64 = 0xFFFF_FFFF
    private static let maxInMemoryCompressionSize = 64 * 1024 * 1024

    /// Erstellt ein ZIP aus einer Datei oder einem Ordner unter `destination`.
    /// - Parameter password: nil = unverschlüsselt, sonst AES-256 (WinZip AE-2).
    static func create(
        source: URL,
        destination: URL,
        password: String?,
        options: BackupArchiveOptions = BackupArchiveOptions(),
        includedFilePaths: Set<String>? = nil,
        shouldCancel: () -> Bool = { false },
        onSkipped: (URL) -> Void = { _ in },
        progress: (_ bytesProcessed: Int64, _ filesProcessed: Int, _ currentPath: URL) -> Void = { _, _, _ in }
    ) throws {
        try create(
            sources: [source], destination: destination, password: password,
            options: options, includeSourceDirectory: false,
            includedFilePaths: includedFilePaths,
            shouldCancel: shouldCancel, onSkipped: onSkipped, progress: progress
        )
    }

    /// Erstellt ein einzelnes ZIP aus mehreren Dateien und/oder Ordnern.
    /// Nicht lesbare Dateien fehlen im Archiv und werden über `onSkipped` gemeldet.
    static func create(
        sources: [URL],
        destination: URL,
        password: String?,
        options: BackupArchiveOptions = BackupArchiveOptions(),
        includeSourceDirectory: Bool = true,
        includedFilePaths: Set<String>? = nil,
        shouldCancel: () -> Bool = { false },
        onSkipped: (URL) -> Void = { _ in },
        progress: (_ bytesProcessed: Int64, _ filesProcessed: Int, _ currentPath: URL) -> Void = { _, _, _ in }
    ) throws {
        var skippedCount = 0
        func skip(_ url: URL) {
            skippedCount += 1
            onSkipped(url)
        }
        let files = archiveFiles(
            in: sources,
            includeSourceDirectory: includeSourceDirectory,
            includedFilePaths: includedFilePaths,
            onUnreadable: skip
        )

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: destination) else {
            throw ZipError.cannotCreateFile
        }
        var didFinish = false
        defer {
            try? handle.close()
            if !didFinish {
                try? FileManager.default.removeItem(at: destination)
            }
        }

        var central = Data()
        var offset: UInt64 = 0
        var entryCount: UInt64 = 0
        var bytesProcessed: Int64 = 0

        for archiveFile in files {
            if shouldCancel() { throw ZipError.cancelled }

            let file = archiveFile.url
            let name = archiveFile.name
            let password = password.flatMap { $0.isEmpty ? nil : $0 }
            let fileSize = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            let shouldStreamStored = fileSize > maxInMemoryCompressionSize

            var uncompSize: UInt64
            var compSize: UInt64
            let headerCRC: UInt32
            let storedMethod: UInt16
            let aesExtra: Data?
            let fileData: Data?
            let usesDataDescriptor: Bool
            var streamedCRC: UInt32?
            var input: FileHandle?
            defer { try? input?.close() }

            if shouldStreamStored {
                input = try? FileHandle(forReadingFrom: file)
                guard input != nil else { skip(file); continue }
                uncompSize = UInt64(max(0, fileSize))
                compSize = UInt64(max(0, fileSize)) + (password == nil ? 0 : UInt64(AESStream.overhead))
                headerCRC = 0
                storedMethod = password == nil ? 0 : 99
                aesExtra = password == nil ? nil : aesExtraField(actualMethod: 0)
                fileData = nil
                usesDataDescriptor = password == nil
            } else {
                if shouldCancel() { throw ZipError.cancelled }
                guard let raw = try? Data(contentsOf: file) else { skip(file); continue }
                if shouldCancel() { throw ZipError.cancelled }
                let crc = crc32(raw)
                let (payload, method) = try compress(raw, compressionEnabled: options.compressionEnabled, shouldCancel: shouldCancel)
                if shouldCancel() { throw ZipError.cancelled }

                // Optional verschlüsseln (WinZip AE-2).
                if let password {
                    if shouldCancel() { throw ZipError.cancelled }
                    let encrypted = encryptAES(payload, password: password)
                    uncompSize = UInt64(raw.count)
                    compSize = UInt64(encrypted.count)
                    headerCRC = 0                                  // AE-2: CRC = 0
                    storedMethod = 99                              // AES
                    aesExtra = aesExtraField(actualMethod: method)
                    fileData = encrypted
                    usesDataDescriptor = false
                } else {
                    uncompSize = UInt64(raw.count)
                    compSize = UInt64(payload.count)
                    headerCRC = crc
                    storedMethod = method
                    aesExtra = nil
                    fileData = payload
                    usesDataDescriptor = false
                }
            }

            let (dosTime, dosDate) = dosDateTime(for: file)
            let localOffset = offset
            // UTF-8-Namen, dazu Bit 0 = verschlüsselt und Bit 3 = Größen folgen nach den Daten.
            // Ohne Bit 0 lehnen Entpacker AES-Einträge ab.
            let flags: UInt16 = 0x0800 | (usesDataDescriptor ? 0x0008 : 0) | (storedMethod == 99 ? 0x0001 : 0)

            let needsZip64 = uncompSize >= zip64Threshold
                || compSize >= zip64Threshold
                || localOffset >= zip64Threshold

            // ----- Local File Header -----
            let nameBytes = Data(name.utf8)
            var local = Data()
            local.le(UInt32(0x04034b50))
            local.le(UInt16(needsZip64 ? 45 : (storedMethod == 99 ? 51 : 20)))   // version needed
            local.le(flags)
            local.le(storedMethod)
            local.le(dosTime)
            local.le(dosDate)
            local.le(usesDataDescriptor ? UInt32(0) : headerCRC)
            local.le(usesDataDescriptor ? UInt32(0) : UInt32(needsZip64 ? 0xFFFFFFFF : UInt32(compSize)))
            local.le(usesDataDescriptor ? UInt32(0) : UInt32(needsZip64 ? 0xFFFFFFFF : UInt32(uncompSize)))
            local.le(UInt16(nameBytes.count))

            var localExtra = Data()
            if needsZip64 { localExtra.append(zip64LocalExtra(uncomp: uncompSize, comp: compSize)) }
            if let aesExtra { localExtra.append(aesExtra) }
            local.le(UInt16(localExtra.count))
            local.append(nameBytes)
            local.append(localExtra)

            if shouldCancel() { throw ZipError.cancelled }
            try handle.write(contentsOf: local)
            if let fileData {
                try handle.write(contentsOf: fileData)
            } else if let input, let password {
                // Die Größe steht schon im Kopf. Eine inzwischen kürzere Datei gilt als nicht lesbar.
                guard try writeEncryptedFile(input, size: fileSize, password: password, to: handle, shouldCancel: shouldCancel) else {
                    try handle.truncate(atOffset: localOffset)
                    skip(file)
                    continue
                }
            } else if let input {
                // Höchstens die angekündigte Größe lesen; ist die Datei inzwischen kürzer,
                // zählt die tatsächlich geschriebene Menge.
                let streamed = try writeStoredFile(input, limit: fileSize, to: handle, shouldCancel: shouldCancel)
                uncompSize = UInt64(streamed.size)
                compSize = uncompSize
                streamedCRC = streamed.crc
                let descriptor = dataDescriptor(crc: streamed.crc, comp: UInt64(streamed.size), uncomp: UInt64(streamed.size), zip64: needsZip64)
                try handle.write(contentsOf: descriptor)
            }
            if shouldCancel() { throw ZipError.cancelled }
            let descriptorSize = usesDataDescriptor ? UInt64(dataDescriptorSize(zip64: needsZip64)) : 0
            offset += UInt64(local.count) + compSize + descriptorSize

            // ----- Central Directory Record -----
            let centralCRC = streamedCRC ?? headerCRC
            var cd = Data()
            cd.le(UInt32(0x02014b50))
            cd.le(UInt16(3 << 8 | (needsZip64 ? 45 : 51)))                        // version made by: Unix, sonst liest unzip Umlaute falsch
            cd.le(UInt16(needsZip64 ? 45 : (storedMethod == 99 ? 51 : 20)))       // version needed
            cd.le(flags)
            cd.le(storedMethod)
            cd.le(dosTime)
            cd.le(dosDate)
            cd.le(centralCRC)
            cd.le(UInt32(compSize >= zip64Threshold ? 0xFFFFFFFF : UInt32(compSize)))
            cd.le(UInt32(uncompSize >= zip64Threshold ? 0xFFFFFFFF : UInt32(uncompSize)))
            cd.le(UInt16(nameBytes.count))

            var centralExtra = Data()
            if needsZip64 {
                centralExtra.append(zip64CentralExtra(uncomp: uncompSize, comp: compSize, offset: localOffset))
            }
            if let aesExtra { centralExtra.append(aesExtra) }
            cd.le(UInt16(centralExtra.count))
            cd.le(UInt16(0))                                                      // comment length
            cd.le(UInt16(0))                                                      // disk number start
            cd.le(UInt16(0))                                                      // internal attrs
            cd.le(UInt32(0o100000 | permissions(of: file)) << 16)                 // external attrs: Dateirechte
            cd.le(UInt32(localOffset >= zip64Threshold ? 0xFFFFFFFF : UInt32(localOffset)))
            cd.append(nameBytes)
            cd.append(centralExtra)
            central.append(cd)

            entryCount += 1
            bytesProcessed += Int64(uncompSize)
            progress(bytesProcessed, Int(entryCount), file)
        }

        if entryCount == 0, skippedCount > 0 { throw ZipError.noReadableFiles }

        // ----- Central Directory + (Zip64) EOCD -----
        if shouldCancel() { throw ZipError.cancelled }
        let centralOffset = offset
        let centralSize = UInt64(central.count)
        try handle.write(contentsOf: central)

        let needsZip64EOCD = centralOffset >= zip64Threshold
            || centralSize >= zip64Threshold
            || entryCount >= 0xFFFF

        if needsZip64EOCD {
            let zip64EOCDOffset = centralOffset + centralSize
            try handle.write(contentsOf: zip64EOCD(entryCount: entryCount, centralSize: centralSize, centralOffset: centralOffset))
            try handle.write(contentsOf: zip64Locator(zip64EOCDOffset: zip64EOCDOffset))
        }

        var eocd = Data()
        eocd.le(UInt32(0x06054b50))
        eocd.le(UInt16(0))                                                        // disk number
        eocd.le(UInt16(0))                                                        // disk with central dir
        eocd.le(UInt16(entryCount >= 0xFFFF ? 0xFFFF : UInt16(entryCount)))
        eocd.le(UInt16(entryCount >= 0xFFFF ? 0xFFFF : UInt16(entryCount)))
        eocd.le(UInt32(centralSize >= zip64Threshold ? 0xFFFFFFFF : UInt32(centralSize)))
        eocd.le(UInt32(centralOffset >= zip64Threshold ? 0xFFFFFFFF : UInt32(centralOffset)))
        eocd.le(UInt16(0))                                                        // comment length
        try handle.write(contentsOf: eocd)
        didFinish = true
    }

    // MARK: - Dateiliste

    /// Alle regulären Dateien (rekursiv) relativ zu `folder`.
    static func regularFiles(in folder: URL, onUnreadable: @escaping (URL) -> Void = { _ in }) -> [URL] {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        if ((try? folder.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true) {
            return [folder]
        }

        guard let en = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [],
            errorHandler: { url, _ in
                onUnreadable(url)
                return true
            }
        ) else { return [] }
        var result: [URL] = []
        for case let url as URL in en {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                result.append(url)
            }
        }
        return result
    }

    /// Gesamtgröße aller regulären Dateien in `folder`.
    static func totalSize(of folder: URL) -> Int64 {
        regularFiles(in: folder).reduce(Int64(0)) {
            $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
    }

    static func totalSize(of sources: [URL]) -> Int64 {
        sources.reduce(Int64(0)) { $0 + totalSize(of: $1) }
    }

    static func relativePath(of url: URL, base: URL) -> String {
        if ((try? base.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true) {
            return base.lastPathComponent
        }
        var basePath = base.path(percentEncoded: false)
        var full = url.path(percentEncoded: false)
        if !full.hasPrefix(basePath) {
            // Führt die Quelle über eine Verknüpfung, liefert macOS die Dateien unter dem echten Pfad.
            basePath = base.resolvingSymlinksInPath().path(percentEncoded: false)
            full = url.resolvingSymlinksInPath().path(percentEncoded: false)
        }
        var rel = full.hasPrefix(basePath) ? String(full.dropFirst(basePath.count)) : full
        while rel.hasPrefix("/") { rel.removeFirst() }
        return rel
    }

    struct ArchiveFile {
        let url: URL
        let name: String
    }

    /// Alle Dateien mit ihrem Namen im Archiv. Gleichnamige Quellen werden nummeriert.
    static func archiveFiles(
        in sources: [URL],
        includeSourceDirectory: Bool,
        includedFilePaths: Set<String>? = nil,
        onUnreadable: (URL) -> Void = { _ in }
    ) -> [ArchiveFile] {
        func readableFiles(in source: URL) -> [URL] {
            var unreadable: [URL] = []
            let files = regularFiles(in: source) { unreadable.append($0) }
            unreadable.forEach(onUnreadable)
            return files
        }

        guard includeSourceDirectory || sources.count != 1 else {
            let source = sources[0]
            return readableFiles(in: source).filter { file in
                includedFilePaths?.contains(file.path(percentEncoded: false)) ?? true
            }.map {
                ArchiveFile(url: $0, name: relativePath(of: $0, base: source))
            }
        }

        var usedTopLevelNames = Set<String>()
        var result: [ArchiveFile] = []

        for source in sources {
            var topLevelName = source.lastPathComponent
            var suffix = 2
            while !usedTopLevelNames.insert(topLevelName).inserted {
                topLevelName = "\(source.lastPathComponent) \(suffix)"
                suffix += 1
            }

            let sourceIsFile = (try? source.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            for file in readableFiles(in: source) where includedFilePaths?.contains(file.path(percentEncoded: false)) ?? true {
                let name = sourceIsFile
                    ? topLevelName
                    : "\(topLevelName)/\(relativePath(of: file, base: source))"
                result.append(ArchiveFile(url: file, name: name))
            }
        }
        return result
    }

    // MARK: - Archivinhalt lesen

    /// Namen aller Einträge aus dem Inhaltsverzeichnis eines ZIP. `unzip` ersetzt
    /// Umlaute in seiner Ausgabe durch Fragezeichen. `nil`, wenn das Verzeichnis
    /// nicht lesbar ist oder Namen nicht in UTF-8 vorliegen.
    static func entryNames(in archive: URL) -> [String]? {
        directoryEntries(in: archive)?.map(\.name)
    }

    /// Ob mindestens ein Eintrag verschlüsselt ist. Archiven bis 1.12.0 Beta 1 fehlt
    /// die Kennzeichnung, deshalb zählt auch die Methode 99 (AES).
    static func isEncrypted(_ archive: URL) -> Bool {
        directoryEntries(in: archive)?.contains(where: \.isEncrypted) ?? false
    }

    private static func directoryEntries(in archive: URL) -> [(name: String, isEncrypted: Bool)]? {
        guard let handle = try? FileHandle(forReadingFrom: archive) else { return nil }
        defer { try? handle.close() }

        func read(at offset: UInt64, count: Int) -> [UInt8]? {
            guard (try? handle.seek(toOffset: offset)) != nil,
                  let data = try? handle.read(upToCount: count), data.count == count else { return nil }
            return [UInt8](data)
        }
        func number(_ bytes: [UInt8], _ position: Int, _ length: Int) -> UInt64 {
            (0..<length).reduce(0) { $0 | UInt64(bytes[position + $1]) << UInt64(8 * $1) }
        }

        // Das Endverzeichnis steht am Schluss, dahinter höchstens 64 KB Kommentar.
        guard let size = try? handle.seekToEnd(), size >= 22 else { return nil }
        let tailCount = Int(min(size, 22 + 65_535))
        let tailStart = size - UInt64(tailCount)
        guard let tail = read(at: tailStart, count: tailCount),
              let end = stride(from: tailCount - 22, through: 0, by: -1)
                .first(where: { number(tail, $0, 4) == 0x06054b50 })
        else { return nil }

        var directorySize = number(tail, end + 12, 4)
        var directoryOffset = number(tail, end + 16, 4)
        if end >= 20, number(tail, end - 20, 4) == 0x07064b50 {
            guard let zip64 = read(at: number(tail, end - 12, 8), count: 56),
                  number(zip64, 0, 4) == 0x06064b50 else { return nil }
            directorySize = number(zip64, 40, 8)
            directoryOffset = number(zip64, 48, 8)
        }
        guard directorySize <= size, directoryOffset <= size - directorySize else { return nil }
        guard directorySize > 0 else { return [] }
        guard let directory = read(at: directoryOffset, count: Int(directorySize)) else { return nil }

        var entries: [(name: String, isEncrypted: Bool)] = []
        var position = 0
        while position < directory.count {
            guard position + 46 <= directory.count,
                  number(directory, position, 4) == 0x02014b50 else { return nil }
            let nameEnd = position + 46 + Int(number(directory, position + 28, 2))
            guard nameEnd <= directory.count,
                  let name = String(bytes: directory[(position + 46)..<nameEnd], encoding: .utf8)
            else { return nil }
            let isEncrypted = number(directory, position + 8, 2) & 1 == 1 || number(directory, position + 10, 2) == 99
            entries.append((name, isEncrypted))
            position = nameEnd + Int(number(directory, position + 30, 2) + number(directory, position + 32, 2))
        }
        return entries
    }

    // MARK: - Kompression

    private static func compress(_ data: Data, compressionEnabled: Bool, shouldCancel: () -> Bool) throws -> (payload: Data, method: UInt16) {
        guard !data.isEmpty else { return (Data(), 0) }
        guard compressionEnabled else { return (data, 0) }
        guard data.count <= maxInMemoryCompressionSize else { return (data, 0) }
        if shouldCancel() { throw ZipError.cancelled }
        let cap = data.count
        var dst = Data(count: cap)
        let n = dst.withUnsafeMutableBytes { d -> Int in
            data.withUnsafeBytes { s -> Int in
                compression_encode_buffer(
                    d.bindMemory(to: UInt8.self).baseAddress!, cap,
                    s.bindMemory(to: UInt8.self).baseAddress!, data.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        if shouldCancel() { throw ZipError.cancelled }
        if n == 0 || n >= data.count { return (data, 0) }   // nicht komprimierbar → speichern
        dst.removeSubrange(n..<dst.count)
        return (dst, 8)
    }

    private static func writeStoredFile(_ input: FileHandle, limit: Int64, to handle: FileHandle, shouldCancel: () -> Bool) throws -> (size: Int64, crc: UInt32) {
        var size: Int64 = 0
        var crc: UInt32 = 0xFFFFFFFF
        while size < limit {
            if shouldCancel() { throw ZipError.cancelled }
            // Ohne eigenen Pool bleibt jeder Block bis zum Ende der Sicherung im Speicher.
            let count = try autoreleasepool {
                let data = try input.read(upToCount: Int(min(limit - size, 8 * 1024 * 1024))) ?? Data()
                crc = updateCRC(crc, with: data)
                try handle.write(contentsOf: data)
                return data.count
            }
            if count == 0 { break }
            size += Int64(count)
        }
        return (size, crc ^ 0xFFFFFFFF)
    }

    /// - Returns: `false`, wenn die Datei kürzer ist als `size`.
    private static func writeEncryptedFile(
        _ input: FileHandle, size: Int64, password: String, to handle: FileHandle, shouldCancel: () -> Bool
    ) throws -> Bool {
        var stream = AESStream(password: password)
        try handle.write(contentsOf: stream.header)
        var remaining = size
        while remaining > 0 {
            if shouldCancel() { throw ZipError.cancelled }
            let count = Int(min(remaining, 8 * 1024 * 1024))
            let isComplete = try autoreleasepool {
                guard let data = try input.read(upToCount: count), data.count == count else { return false }
                try handle.write(contentsOf: stream.encrypt(data))
                return true
            }
            guard isComplete else { return false }
            remaining -= Int64(count)
        }
        try handle.write(contentsOf: stream.authenticationCode())
        return true
    }

    private static func dataDescriptor(crc: UInt32, comp: UInt64, uncomp: UInt64, zip64: Bool) -> Data {
        var d = Data()
        d.le(UInt32(0x08074b50))
        d.le(crc)
        if zip64 {
            d.le(comp)
            d.le(uncomp)
        } else {
            d.le(UInt32(comp))
            d.le(UInt32(uncomp))
        }
        return d
    }

    private static func dataDescriptorSize(zip64: Bool) -> Int {
        zip64 ? 24 : 16
    }

    // MARK: - WinZip AES-256 (AE-2)

    private static func aesExtraField(actualMethod: UInt16) -> Data {
        var f = Data()
        f.le(UInt16(0x9901))            // AES extra tag
        f.le(UInt16(7))                 // data size
        f.le(UInt16(2))                 // vendor version (AE-2)
        f.append(contentsOf: [0x41, 0x45])  // "AE"
        f.append(UInt8(3))              // strength: 3 = AES-256
        f.le(actualMethod)              // actual compression method
        return f
    }

    private static func encryptAES(_ payload: Data, password: String) -> Data {
        var stream = AESStream(password: password)
        return stream.header + stream.encrypt(payload) + stream.authenticationCode()
    }

    /// Verschlüsselt eine Datei in Teilen. Alle Teile außer dem letzten müssen ein Vielfaches von 16 Byte lang sein.
    private struct AESStream {
        /// Salt, Passwortprüfwert und Prüfcode.
        static let overhead = 16 + 2 + 10

        let header: Data
        private let key: Data
        private var hmac = CCHmacContext()
        private var nextBlock: UInt64 = 1

        init(password: String) {
            let salt = randomBytes(16)                                   // AES-256 → 16-Byte-Salt
            let dk = pbkdf2(password: password, salt: salt, rounds: 1000, length: 2 * 32 + 2)
            key = dk.subdata(in: 0..<32)
            header = salt + dk.subdata(in: 64..<66)                      // password verification value
            let authKey = dk.subdata(in: 32..<64)
            authKey.withUnsafeBytes { CCHmacInit(&hmac, CCHmacAlgorithm(kCCHmacAlgSHA1), $0.baseAddress, $0.count) }
        }

        mutating func encrypt(_ data: Data) -> Data {
            let cipher = aesCTR(data, key: key, firstBlock: nextBlock)
            nextBlock += UInt64((data.count + 15) / 16)
            cipher.withUnsafeBytes { CCHmacUpdate(&hmac, $0.baseAddress, $0.count) }
            return cipher
        }

        mutating func authenticationCode() -> Data {
            var mac = Data(count: Int(CC_SHA1_DIGEST_LENGTH))
            mac.withUnsafeMutableBytes { CCHmacFinal(&hmac, $0.baseAddress) }
            return mac.prefix(10)
        }
    }

    /// AES-256 im CTR-Modus mit 128-Bit-Little-Endian-Zähler ab 1 (WinZip-Konvention).
    private static func aesCTR(_ data: Data, key: Data, firstBlock: UInt64) -> Data {
        guard !data.isEmpty else { return Data() }
        let blocks = (data.count + 15) / 16
        var counters = Data(count: blocks * 16)
        counters.withUnsafeMutableBytes { buf in
            let p = buf.bindMemory(to: UInt8.self).baseAddress!
            for i in 0..<blocks {
                let v = firstBlock + UInt64(i)
                for b in 0..<8 { p[i * 16 + b] = UInt8((v >> (8 * b)) & 0xFF) }
            }
        }
        let keystream = aesECB(counters, key: key)
        var out = Data(count: data.count)
        out.withUnsafeMutableBytes { o in
            data.withUnsafeBytes { d in
                keystream.withUnsafeBytes { k in
                    let op = o.bindMemory(to: UInt8.self).baseAddress!
                    let dp = d.bindMemory(to: UInt8.self).baseAddress!
                    let kp = k.bindMemory(to: UInt8.self).baseAddress!
                    for i in 0..<data.count { op[i] = dp[i] ^ kp[i] }
                }
            }
        }
        return out
    }

    private static func aesECB(_ data: Data, key: Data) -> Data {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let status = out.withUnsafeMutableBytes { o in
            data.withUnsafeBytes { d in
                key.withUnsafeBytes { k in
                    CCCrypt(
                        CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        k.baseAddress, key.count, nil,
                        d.baseAddress, data.count,
                        o.baseAddress, o.count, &moved)
                }
            }
        }
        guard status == kCCSuccess else { return Data(count: data.count) }
        out.removeSubrange(moved..<out.count)
        return out
    }

    private static func pbkdf2(password: String, salt: Data, rounds: Int, length: Int) -> Data {
        var out = Data(count: length)
        let pw = Array(password.utf8)
        let status = out.withUnsafeMutableBytes { o in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pw.map { Int8(bitPattern: $0) }, pw.count,
                    s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), UInt32(rounds),
                    o.bindMemory(to: UInt8.self).baseAddress, length)
            }
        }
        return status == kCCSuccess ? out : Data(count: length)
    }

    private static func randomBytes(_ count: Int) -> Data {
        var d = Data(count: count)
        _ = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        return d
    }

    // MARK: - Zip64-Hilfen

    private static func zip64LocalExtra(uncomp: UInt64, comp: UInt64) -> Data {
        var d = Data()
        d.le(UInt16(0x0001))
        d.le(UInt16(16))
        d.le(uncomp)
        d.le(comp)
        return d
    }

    private static func zip64CentralExtra(uncomp: UInt64, comp: UInt64, offset: UInt64) -> Data {
        var body = Data()
        if uncomp >= zip64Threshold { body.le(uncomp) }
        if comp >= zip64Threshold { body.le(comp) }
        if offset >= zip64Threshold { body.le(offset) }
        var d = Data()
        d.le(UInt16(0x0001))
        d.le(UInt16(body.count))
        d.append(body)
        return d
    }

    private static func zip64EOCD(entryCount: UInt64, centralSize: UInt64, centralOffset: UInt64) -> Data {
        var d = Data()
        d.le(UInt32(0x06064b50))
        d.le(UInt64(44))                    // size of remainder of this record
        d.le(UInt16(45))                    // version made by
        d.le(UInt16(45))                    // version needed
        d.le(UInt32(0))                     // disk number
        d.le(UInt32(0))                     // disk with central dir
        d.le(entryCount)                    // entries on this disk
        d.le(entryCount)                    // total entries
        d.le(centralSize)
        d.le(centralOffset)
        return d
    }

    private static func zip64Locator(zip64EOCDOffset: UInt64) -> Data {
        var d = Data()
        d.le(UInt32(0x07064b50))
        d.le(UInt32(0))                     // disk with zip64 EOCD
        d.le(zip64EOCDOffset)
        d.le(UInt32(1))                     // total disks
        return d
    }

    // MARK: - CRC-32 / DOS-Datum

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1 != 0) ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        updateCRC(0xFFFFFFFF, with: data) ^ 0xFFFFFFFF
    }

    private static func updateCRC(_ current: UInt32, with data: Data) -> UInt32 {
        var crc = current
        data.withUnsafeBytes { buf in
            for byte in buf.bindMemory(to: UInt8.self) {
                crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc
    }

    private static func permissions(of url: URL) -> UInt16 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes?[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o644
    }

    private static func dosDateTime(for url: URL) -> (time: UInt16, date: UInt16) {
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? Date(timeIntervalSince1970: 315532800)  // 1980-01-01
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        // Das ZIP-Format kennt nur die Jahre 1980 bis 2107.
        let year = min(max(1980, c.year ?? 1980), 2107) - 1980
        let dosDate = UInt16((year << 9) | ((c.month ?? 1) << 5) | (c.day ?? 1))
        let dosTime = UInt16(((c.hour ?? 0) << 11) | ((c.minute ?? 0) << 5) | ((c.second ?? 0) / 2))
        return (dosTime, dosDate)
    }
}

// MARK: - Little-Endian-Anhänge

private extension Data {
    nonisolated mutating func le(_ v: UInt16) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF))
    }
    nonisolated mutating func le(_ v: UInt32) {
        for i in 0..<4 { append(UInt8((v >> (8 * i)) & 0xFF)) }
    }
    nonisolated mutating func le(_ v: UInt64) {
        for i in 0..<8 { append(UInt8(UInt64(v >> (8 * UInt64(i))) & 0xFF)) }
    }
}
