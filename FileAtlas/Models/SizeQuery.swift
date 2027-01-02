//
//  SizeQuery.swift
//  FileAtlas
//
//  Größenausdrücke im Suchfeld.
//

import Foundation

/// Parser für Größenausdrücke wie „> 10 MB" oder „< 500 KB".
nonisolated struct SizeQuery: Sendable {
    enum Op { case greater, less }
    let op: Op
    let bytes: Int64

    func matches(_ size: Int64) -> Bool {
        switch op {
        case .greater: return size > bytes
        case .less:    return size < bytes
        }
    }

    static func parse(_ text: String) -> SizeQuery? {
        let pattern = #"^\s*([<>])\s*([0-9]+(?:[.,][0-9]+)?)\s*(B|KB|MB|GB|TB)?\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }

        func group(_ i: Int) -> String? {
            guard let r = Range(match.range(at: i), in: text) else { return nil }
            return String(text[r])
        }

        guard let opStr = group(1),
              let numStr = group(2)?.replacingOccurrences(of: ",", with: "."),
              let value = Double(numStr) else { return nil }

        let unit = (group(3) ?? "B").uppercased()
        // Wie die Größen in der Liste: 1 KB sind 1000 Byte.
        let multiplier: Double
        switch unit {
        case "KB": multiplier = 1e3
        case "MB": multiplier = 1e6
        case "GB": multiplier = 1e9
        case "TB": multiplier = 1e12
        default:   multiplier = 1
        }

        // Zu große Eingaben begrenzen, sonst bricht die Umwandlung in Int64 die App ab.
        let bytes = value * multiplier
        return SizeQuery(
            op: opStr == ">" ? .greater : .less,
            bytes: bytes < Double(Int64.max) ? Int64(bytes) : .max
        )
    }
}
