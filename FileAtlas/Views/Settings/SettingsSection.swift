//
//  SettingsSection.swift
//  FileAtlas
//
//  Bereiche der Einstellungen mit Titel und Symbol.
//

import Foundation

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case appearance
    case language
    case scan
    case ignoredFolders
    case filterSets
    case filter
    case rules
    case smartCollections
    case snapshots
    case backup
    case settingsBackup
    case export
    case aiAgents
    case infoContact

    var id: String { rawValue }

    func title(isGerman: Bool) -> String {
        switch self {
        case .appearance: return isGerman ? "Darstellung" : "Appearance"
        case .language: return isGerman ? "Sprache" : "Language"
        case .scan: return isGerman ? "Scan-Einstellungen" : "Scan Settings"
        case .ignoredFolders: return isGerman ? "Ignorierte Ordner" : "Ignored Folders"
        case .filterSets: return isGerman ? "Filtersets" : "Filter Sets"
        case .filter: return "Filter"
        case .rules: return isGerman ? "Regeln" : "Rules"
        case .smartCollections: return isGerman ? "Intelligente Sammlungen" : "Smart Collections"
        case .snapshots: return "Snapshots"
        case .backup: return isGerman ? "Ordner-Backup" : "Folder Backup"
        case .settingsBackup: return isGerman ? "Einstellungen sichern" : "Back Up Settings"
        case .export: return "Export"
        case .aiAgents: return isGerman ? "KI-Agenten (MCP)" : "AI Agents (MCP)"
        case .infoContact: return isGerman ? "Info & Kontakt" : "Info & Contact"
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: return "paintpalette"
        case .language: return "globe"
        case .scan: return "magnifyingglass"
        case .ignoredFolders: return "folder.badge.minus"
        case .filterSets: return "bookmark"
        case .filter: return "tag"
        case .rules: return "exclamationmark.triangle"
        case .smartCollections: return "folder.badge.gearshape"
        case .snapshots: return "camera"
        case .backup: return "externaldrive"
        case .settingsBackup: return "gearshape.arrow.triangle.2.circlepath"
        case .export: return "square.and.arrow.up"
        case .aiAgents: return "sparkles"
        case .infoContact: return "info.circle"
        }
    }
}
