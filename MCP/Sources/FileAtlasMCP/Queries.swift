//
//  Queries.swift
//  FileAtlas MCP
//
//  Die vier Abfragen. Reine Auswertung geladener Scans.
//

import Foundation

struct Arguments {
    let values: [String: Any]

    func string(_ key: String) throws -> String? {
        guard let value = values[key], !(value is NSNull) else { return nil }
        guard let text = value as? String else { throw ToolError("\(key) muss ein Text sein.") }
        return text.isEmpty ? nil : text
    }

    func int(_ key: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let value = values[key], !(value is NSNull) else { return fallback }
        guard let number = value as? Int, range.contains(number) else {
            throw ToolError("\(key) muss eine ganze Zahl von \(range.lowerBound) bis \(range.upperBound) sein.")
        }
        return number
    }

    func choice(_ key: String, _ allowed: [String]) throws -> String {
        guard let value = try string(key) else { return allowed[0] }
        guard allowed.contains(value) else {
            throw ToolError("\(key) muss einer dieser Werte sein: \(allowed.joined(separator: ", ")).")
        }
        return value
    }

    func path() throws -> String? {
        guard let raw = try string("path") else { return nil }
        let expanded = normalized(NSString(string: raw).expandingTildeInPath)
        guard expanded.hasPrefix("/") else { throw ToolError("path muss ein vollständiger Pfad sein.") }
        return expanded
    }
}

struct Queries {
    let scans: [Scan]
    let unreadable: [String]

    /// Diese Typen prüft `DuplicateDetector` in der App nicht per Hash.
    private static let uncheckedExtensions: Set<String> = [
        "app", "bundle", "framework", "xcodeproj", "xcworkspace", "playground",
        "plugin", "kext", "appex", "xpc", "qlgenerator", "prefpane", "component",
        "mdimporter", "photoslibrary", "fcpbundle", "tvlibrary", "rtfd", "scptd",
        "pkg", "mpkg", "dmg", "zip", "ipa", "tar", "gz", "rar", "7z", "docx",
        "xlsx", "pptx",
    ]

    // MARK: - Gescannte Ordner

    func locations() -> [String: Any] {
        var result: [String: Any] = [
            "locations": groupedByRoots().map { group in
                [
                    "location": group[0].roots,
                    "scans": group.map { scan in
                        [
                            "scan_id": scan.id.uuidString,
                            "date": dateText(scan.date),
                            "age_days": ageDays(scan.date),
                            "source": scan.source,
                            "files": scan.entries.count { !$0.isDirectory },
                            "folders": scan.entries.count { $0.isDirectory },
                            "size": sizeText(scan.entries.reduce(0) { $0 + $1.size }),
                        ] as [String: Any]
                    },
                ] as [String: Any]
            }
        ]
        if !unreadable.isEmpty { result["unreadable_scan_files"] = unreadable }
        return result
    }

    // MARK: - Doppelte Dateien

    func duplicates(_ args: Arguments) throws -> [String: Any] {
        let selected = try latestScans(args)
        let path = try args.path()
        let minimum = Int64(try args.int("min_size_bytes", default: 1, in: 0...Int.max))
        let limit = try args.int("limit", default: 20, in: 1...200)
        let offset = try args.int("offset", default: 0, in: 0...Int.max)
        let kind = try args.choice("kind", ["confirmed", "possible"])

        var groups: [[Entry]]
        if kind == "confirmed" {
            // Gruppen über alle Scans sammeln: Vergleicht die App ortsübergreifend,
            // teilen sich Scans verschiedener Orte dieselbe Gruppen-ID.
            var byID: [UUID: [String: Entry]] = [:]
            for entry in selected.flatMap(\.entries) {
                if let id = entry.duplicateGroupID { byID[id, default: [:]][entry.path] = entry }
            }
            groups = byID.values.map { Array($0.values) }
        } else {
            let candidates = uniqueEntries(selected).filter {
                !$0.isDirectory && $0.size > 0 && $0.duplicateGroupID == nil
                    && Self.uncheckedExtensions.contains($0.fileExtension)
            }
            groups = Array(Dictionary(grouping: candidates) { "\($0.size).\($0.fileExtension)" }.values)
        }
        groups = groups
            .filter { group in
                group.count > 1 && group[0].size >= minimum
                    && (path.map { p in group.contains { isInside($0.path, p) } } ?? true)
            }
            .map { $0.sorted { $0.path < $1.path } }
            .sorted { (wasted($0), $1[0].path) > (wasted($1), $0[0].path) }
        groups = withoutContainedGroups(groups)

        let shown = groups.dropFirst(offset).prefix(limit)
        var result = page(total: groups.count, offset: offset, shown: shown.count)
        result["kind"] = kind
        result["note"] = kind == "confirmed"
            ? "Inhalt beim Scan per SHA-256 verglichen. DMG, ZIP, PKG, Apps und Office-Dateien prüft FileAtlas nicht, dafür kind=possible abfragen."
            : "Nur gleiche Größe und gleicher Dateityp, Inhalt NICHT verglichen. Als möglicherweise doppelt bezeichnen."
        result["scans"] = describe(selected)
        result["total_reclaimable"] = sizeText(groups.reduce(0) { $0 + wasted($1) })
        result["groups"] = shown.map { group in
            [
                "file_size": sizeText(group[0].size),
                "reclaimable": sizeText(wasted(group)),
                "paths": group.map(\.path),
            ] as [String: Any]
        }
        return result
    }

    private func wasted(_ group: [Entry]) -> Int64 { group[0].size * Int64(group.count - 1) }

    /// Überlappende Orte (Ordner und Unterordner) liefern dieselbe Gruppe doppelt.
    private func withoutContainedGroups(_ groups: [[Entry]]) -> [[Entry]] {
        var owner: [String: Int] = [:]
        var kept: [[Entry]] = []
        for group in groups {
            let owners = Set(group.map { owner[$0.path] ?? -1 })
            if owners.count == 1, owners.first != -1 { continue }
            for entry in group where owner[entry.path] == nil { owner[entry.path] = kept.count }
            kept.append(group)
        }
        return kept
    }

    // MARK: - Speicherfresser

    func storage(_ args: Arguments) throws -> [String: Any] {
        let selected = try latestScans(args)
        let path = try args.path()
        let by = try args.choice("by", ["files", "folders", "types"])
        let limit = try args.int("limit", default: 20, in: 1...200)
        let offset = try args.int("offset", default: 0, in: 0...Int.max)
        let depth = try args.int("depth", default: 1, in: 1...50)
        let entries = uniqueEntries(selected).filter { entry in
            path.map { isInside(entry.path, $0) } ?? true
        }
        if let path, entries.isEmpty { throw ToolError("Im letzten Scan gibt es keine Einträge unter \(path).") }

        var rows: [(size: Int64, name: String, row: [String: Any])] = []
        switch by {
        case "files":
            rows = entries.filter { !$0.isDirectory }.map {
                ($0.size, $0.path, ["path": $0.path, "modified": dateText($0.modified)])
            }
        case "types":
            let files = Dictionary(grouping: entries.filter { !$0.isDirectory }, by: \.fileExtension)
            rows = files.map { type, files in
                (files.reduce(0) { $0 + $1.size }, type,
                 ["type": type.isEmpty ? "(ohne Endung)" : type, "files": files.count])
            }
        default:
            // Bezugsordner: der gefragte Pfad, sonst die gescannten Orte ohne
            // solche, die bereits in einem anderen liegen.
            let roots = Array(Set(selected.flatMap(\.roots)))
            let bases = path.map { [$0] } ?? roots.filter { root in
                !roots.contains { $0 != root && isInside(root, $0) }
            }
            var totals: [String: (size: Int64, files: Int)] = [:]
            for entry in entries {
                guard let base = bases.first(where: { isInside(entry.path, $0) }), entry.path != base else { continue }
                let relative = entry.path.dropFirst(base == "/" ? 1 : base.count + 1).split(separator: "/")
                // Ein Datei-Eintrag zählt für seinen Elternordner, ein Ordner für sich selbst.
                let folderDepth = entry.isDirectory ? relative.count : relative.count - 1
                guard folderDepth >= depth else { continue }
                let folder = (base == "/" ? "/" : base + "/") + relative.prefix(depth).joined(separator: "/")
                totals[folder, default: (0, 0)].size += entry.size
                totals[folder, default: (0, 0)].files += entry.isDirectory ? 0 : 1
            }
            rows = totals.map { ($1.size, $0, ["path": $0, "files": $1.files]) }
        }
        rows.sort { ($0.size, $1.name) > ($1.size, $0.name) }

        let shown = rows.dropFirst(offset).prefix(limit)
        var result = page(total: rows.count, offset: offset, shown: shown.count)
        result["by"] = by
        result["scans"] = describe(selected)
        result["total_size"] = sizeText(entries.reduce(0) { $0 + $1.size })
        result["items"] = shown.map { item in
            item.row.merging(["size": sizeText(item.size)]) { old, _ in old }
        }
        if by == "folders" {
            result["note"] = "Ordner \(depth) Ebene(n) unter dem Bezugsordner, Größe samt Unterordnern. Für tiefere Ordner path setzen."
        }
        return result
    }

    // MARK: - Änderungen

    func changes(_ args: Arguments) throws -> [String: Any] {
        let path = try args.path()
        let status = try args.choice("status", ["all", "added", "removed", "changed"])
        let limit = try args.int("limit", default: 30, in: 1...200)
        let offset = try args.int("offset", default: 0, in: 0...Int.max)
        let (old, new) = try scanPair(args, path: path)

        let inScope: (Entry) -> Bool = { entry in path.map { isInside(entry.path, $0) } ?? true }
        let before = Dictionary(old.entries.filter(inScope).map { ($0.path, $0) }) { a, _ in a }
        let after = Dictionary(new.entries.filter(inScope).map { ($0.path, $0) }) { a, _ in a }

        var rows: [(status: String, delta: Int64, path: String, row: [String: Any])] = []
        for (key, entry) in after {
            guard let previous = before[key] else {
                rows.append(("added", entry.size, key, ["size": sizeText(entry.size)]))
                continue
            }
            // Wie in der App: Größe oder sekundengenaues Änderungsdatum.
            if previous.size != entry.size
                || Int64(previous.modified.timeIntervalSince1970) != Int64(entry.modified.timeIntervalSince1970) {
                rows.append(("changed", entry.size - previous.size, key, [
                    "size_before": sizeText(previous.size), "size": sizeText(entry.size),
                    "modified_before": dateText(previous.modified), "modified": dateText(entry.modified),
                ]))
            }
        }
        for (key, entry) in before where after[key] == nil {
            rows.append(("removed", -entry.size, key, ["size": sizeText(entry.size)]))
        }

        var summary: [String: Any] = ["net_size": sizeText(rows.reduce(0) { $0 + $1.delta })]
        for name in ["added", "removed", "changed"] {
            let matching = rows.filter { $0.status == name }
            summary[name] = [
                "count": matching.count,
                "size_difference": sizeText(matching.reduce(0) { $0 + $1.delta }),
            ] as [String: Any]
        }

        let filtered = rows.filter { status == "all" || $0.status == status }
            .sorted { (abs($0.delta), $1.path) > (abs($1.delta), $0.path) }
        let shown = filtered.dropFirst(offset).prefix(limit)
        var result = page(total: filtered.count, offset: offset, shown: shown.count)
        result["from"] = describe([old])[0]
        result["to"] = describe([new])[0]
        result["summary"] = summary
        result["note"] = "Verschobene oder umbenannte Dateien erscheinen als entfernt und neu. Die Zahlen enthalten auch Ordner."
        result["changes"] = shown.map { item in
            item.row.merging(["status": item.status, "path": item.path]) { old, _ in old }
        }
        return result
    }

    private func scanPair(_ args: Arguments, path: String?) throws -> (old: Scan, new: Scan) {
        let from = try args.string("from_scan")
        let to = try args.string("to_scan")
        let newest: Scan
        if let to {
            newest = try scan(id: to)
        } else if let from {
            let roots = try scan(id: from).roots
            newest = scans.first { $0.roots == roots }!
        } else {
            var groups = try matchingGroups(args)
            if let path, try args.string("location") == nil {
                groups = groups.filter { $0[0].roots.contains { isInside(path, $0) } }
                guard !groups.isEmpty else { throw ToolError("\(path) liegt in keinem gescannten Ordner.\n\(locationList)") }
            }
            let comparable = groups.filter { $0.count > 1 }
            guard let group = comparable.first else {
                throw ToolError("Für diesen Ordner gibt es erst einen Scan. Für einen Vergleich in FileAtlas erneut scannen.")
            }
            guard comparable.count == 1 || path != nil else {
                throw ToolError("Mehrere Ordner haben Scans, bitte location angeben.\n\(locationList)")
            }
            newest = group[0]
        }
        let oldest: Scan
        if let from {
            oldest = try scan(id: from)
        } else {
            guard let previous = scans.first(where: { $0.roots == newest.roots && $0.date < newest.date }) else {
                throw ToolError("Vor diesem Scan gibt es keinen älteren desselben Ordners.")
            }
            oldest = previous
        }
        guard oldest.roots == newest.roots else { throw ToolError("Die beiden Scans gehören zu verschiedenen Ordnern.") }
        guard oldest.date < newest.date else { throw ToolError("from_scan muss älter sein als to_scan.") }
        return (oldest, newest)
    }

    private func scan(id: String) throws -> Scan {
        let matches = scans.filter { $0.id.uuidString.hasPrefix(id.uppercased()) }
        guard matches.count == 1 else {
            throw ToolError("Kein eindeutiger Scan mit der ID \(id). IDs stehen in list_scans.")
        }
        return matches[0]
    }

    // MARK: - Auswahl

    /// Scans je Ordnerauswahl, jeweils neueste zuerst.
    private func groupedByRoots() -> [[Scan]] {
        Dictionary(grouping: scans, by: \.roots).values.sorted { $0[0].date > $1[0].date }
    }

    private var locationList: String {
        "Vorhanden: " + groupedByRoots().map { $0[0].roots.joined(separator: " + ") }.joined(separator: "; ")
    }

    private func matchingGroups(_ args: Arguments) throws -> [[Scan]] {
        let groups = groupedByRoots()
        guard let location = try args.string("location") else { return groups }
        let wanted = normalized(NSString(string: location).expandingTildeInPath)
        let exact = groups.filter { $0[0].roots.contains(wanted) }
        if !exact.isEmpty { return exact }
        let partial = groups.filter { $0[0].roots.contains { $0.localizedCaseInsensitiveContains(location) } }
        guard !partial.isEmpty else { throw ToolError("Kein gescannter Ordner passt zu \(location).\n\(locationList)") }
        return partial
    }

    private func latestScans(_ args: Arguments) throws -> [Scan] {
        try matchingGroups(args).map { $0[0] }
    }

    /// Einträge ohne Doppelzählung bei überlappenden Orten; der neuere Scan gilt.
    private func uniqueEntries(_ selected: [Scan]) -> [Entry] {
        var seen = Set<String>()
        return selected.sorted { $0.date > $1.date }.flatMap(\.entries).filter { seen.insert($0.path).inserted }
    }

    // MARK: - Ausgabe

    private func page(total: Int, offset: Int, shown: Int) -> [String: Any] {
        var result: [String: Any] = ["total": total, "shown": shown]
        if offset + shown < total, shown > 0 { result["next_offset"] = offset + shown }
        return result
    }

    private func describe(_ scans: [Scan]) -> [[String: Any]] {
        scans.map {
            ["scan_id": $0.id.uuidString, "location": $0.roots, "date": dateText($0.date), "age_days": ageDays($0.date)]
        }
    }

    private func sizeText(_ bytes: Int64) -> [String: Any] {
        ["bytes": bytes, "text": ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)]
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .colon))
    }

    private func ageDays(_ date: Date) -> Int { max(0, Int(Date().timeIntervalSince(date) / 86_400)) }
}
