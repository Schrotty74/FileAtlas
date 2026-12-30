//
//  IndexViewModel+AlertRules.swift
//  FileAtlas
//
//  Regeln: verwalten, prüfen, Treffer melden.
//

import Foundation

extension IndexViewModel {
    private static let alertRulesFilename = "alert-rules.json"

    var alertRulesURL: URL {
        SnapshotStore.appSupportDirectory.appendingPathComponent(Self.alertRulesFilename)
    }

    func saveAlertRule(_ rule: AlertRule) {
        if let index = alertRules.firstIndex(where: { $0.id == rule.id }) {
            alertRules[index] = rule
        } else {
            alertRules.append(rule)
        }
        persistAlertRules()
        evaluateAlertRules(in: entries)
    }

    func deleteAlertRule(_ rule: AlertRule) {
        alertRules.removeAll { $0.id == rule.id }
        persistAlertRules()
        evaluateAlertRules(in: entries)
    }

    func evaluateAlertRulesNow() {
        evaluateAlertRules(in: entries)
    }

    var alertRuleMatchCount: Int {
        latestAlertRuleMatches.reduce(0) { $0 + $1.entries.count }
    }

    var showsAlertRuleBanner: Bool {
        alertRuleMatchCount > 0 && !isAlertRuleBannerDismissed
    }

    func dismissAlertRuleBanner() {
        isAlertRuleBannerDismissed = true
    }

    func loadAlertRules() {
        guard let data = try? Data(contentsOf: alertRulesURL),
              let loaded = try? JSONDecoder().decode([AlertRule].self, from: data)
        else { return }
        alertRules = loaded
    }

    private func persistAlertRules() {
        guard let data = try? JSONEncoder().encode(alertRules) else { return }
        try? data.write(to: alertRulesURL, options: .atomic)
    }

    func evaluateAlertRules(in entries: [FileEntry]) {
        let now = Date()
        latestAlertRuleMatches = alertRules
            .filter(\.isEnabled)
            .map { rule in
                AlertRuleMatch(rule: rule, entries: entries.filter { rule.matches($0, now: now) })
            }
            .filter { !$0.entries.isEmpty }

        if !latestAlertRuleMatches.isEmpty {
            isAlertRuleBannerDismissed = false
        }

        for result in latestAlertRuleMatches where result.rule.action == .addToCleanupQueue {
            for entry in result.entries {
                addToCleanupQueue(entry)
            }
        }
    }
}
