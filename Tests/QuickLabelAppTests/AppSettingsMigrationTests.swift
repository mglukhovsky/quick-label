import Foundation
import Testing
@testable import QuickLabelApp

struct AppSettingsMigrationTests {
    @Test
    func migratesSavedLabelsWithoutOverwritingNewSettingsOrRestoringDeletedData() throws {
        let oldDomain = "com.local.quick-label.tests.legacy.\(UUID().uuidString)"
        let newDomain = "com.local.quick-label.tests.new.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: newDomain))
        defer {
            defaults.removePersistentDomain(forName: oldDomain)
            defaults.removePersistentDomain(forName: newDomain)
        }
        let oldDraft = Data("old draft".utf8)
        let newDraft = Data("new draft".utf8)
        let presets = Data("saved presets".utf8)
        let recents = Data("recent labels".utf8)
        defaults.setPersistentDomain([
            "labelDraft": oldDraft, "savedPresets": presets, "recentLabels": recents,
            "unrelated": "not an app setting"
        ], forName: oldDomain)
        defaults.set(newDraft, forKey: "labelDraft")

        AppSettingsMigration.migrate(defaults: defaults, legacyDomain: oldDomain)
        #expect(defaults.data(forKey: "labelDraft") == newDraft)
        #expect(defaults.data(forKey: "savedPresets") == presets)
        #expect(defaults.data(forKey: "recentLabels") == recents)
        #expect(defaults.object(forKey: "unrelated") == nil)
        #expect(defaults.persistentDomain(forName: oldDomain)?["labelDraft"] as? Data == oldDraft)

        defaults.removeObject(forKey: "recentLabels")
        AppSettingsMigration.migrate(defaults: defaults, legacyDomain: oldDomain)
        #expect(defaults.object(forKey: "recentLabels") == nil)
    }
}
