import Foundation

enum AppSettingsMigration {
    static func migrate(defaults: UserDefaults = .standard, legacyDomain: String = "local.quicklabel.app") {
        let marker = "didMigrateLegacyQuickLabelSettings"
        guard !defaults.bool(forKey: marker) else { return }
        let legacy = defaults.persistentDomain(forName: legacyDomain) ?? [:]
        for key in ["labelDraft", "savedPresets", "recentLabels"] where defaults.object(forKey: key) == nil {
            if let value = legacy[key] {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: marker)
    }
}
