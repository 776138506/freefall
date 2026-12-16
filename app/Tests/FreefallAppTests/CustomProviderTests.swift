import Foundation
import FreefallCore
import Testing
@testable import FreefallApp

@MainActor
@Suite struct CustomProviderTests {
    func state() -> AppState {
        let suite = "ai.freefall.tests.custom-provider.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        let s = AppState(store: store)
        s.provider = "Custom"
        s.model = "Qwen/Qwen3-VL-32B-Instruct"
        s.customBaseURL = "https://api.siliconflow.cn/v1/"
        return s
    }

    @Test func customProviderProducesTheExpectedSpecAndEnvironment() {
        let s = state()
        #expect(s.providerSpec == "openai-compatible:Qwen/Qwen3-VL-32B-Instruct")
        #expect(s.brainProviderEnvironment == [
            "FREEFALL_OPENAI_COMPATIBLE_BASE_URL": "https://api.siliconflow.cn/v1",
        ])
        #expect(s.providerConfigurationError == nil)
        #expect(s.brainBaseURL(vendor: "openai-compatible") == "https://api.siliconflow.cn/v1")
    }

    @Test func customProviderRequiresAModelAndSafeBaseURL() {
        let s = state()
        s.model = "  "
        #expect(s.providerConfigurationError?.contains("model ID") == true)
        s.model = "model"
        s.customBaseURL = "http://api.example.com/v1"
        #expect(s.providerConfigurationError?.contains("HTTPS") == true)
        s.customBaseURL = "http://127.0.0.1:8000/v1"
        #expect(s.providerConfigurationError == nil)
        s.customBaseURL = "https://user:password@example.com/v1"
        #expect(s.providerConfigurationError != nil)
    }

    @Test func customBaseURLIsPersistedButNotAKey() {
        let s = state()
        #expect(s.defaults.string(forKey: "customBaseURL") == "https://api.siliconflow.cn/v1/")
        #expect(!s.brainProviderEnvironment.values.contains(where: { $0.contains("key") }))
    }

    @Test func profileSwitchRestoresTheWholeConfigurationAndItsOwnKey() {
        let s = state()
        let first = s.activeCustomProfile!
        let secondID = s.newCustomProfile()
        s.customBaseURL = "https://api.mosi.cn/v1"
        s.model = "moss-vl-1.0"
        let second = s.activeCustomProfile!
        #expect(second.keyAccount != first.keyAccount)

        s.selectCustomProfile(first.id)
        #expect(s.customBaseURL == "https://api.siliconflow.cn/v1/")
        #expect(s.model == "Qwen/Qwen3-VL-32B-Instruct")
        let keys = s.brainKeys(read: { accounts in
            Dictionary(uniqueKeysWithValues: accounts.map { ($0, "synthetic-" + $0) })
        })
        #expect(keys["OPENAI_COMPATIBLE_API_KEY"] == "synthetic-" + first.keyAccount)
        #expect(keys[first.keyAccount] == nil)

        s.selectCustomProfile(secondID)
        #expect(s.customBaseURL == "https://api.mosi.cn/v1" && s.model == "moss-vl-1.0")
        let raw = s.defaults.data(forKey: ModelProfileStore.profilesKey)!
        #expect(!String(decoding: raw, as: UTF8.self).contains("synthetic-"))
    }

    @Test func legacyKeyMigratesOnlyOnceToTheSelectedProfile() {
        let s = state()
        let profile = s.activeCustomProfile!
        s.defaults.removeObject(forKey: ModelProfileStore.migrationKey)
        var keys = [ModelProfileStore.legacyKeyAccount: "synthetic-legacy-key"]
        let migrated = ModelProfileStore.migrateLegacyKey(
            defaults: s.defaults, profile: profile,
            has: { keys[$0] != nil }, read: { keys[$0] },
            save: { keys[$1] = $0; return true })
        #expect(migrated)
        #expect(keys[profile.keyAccount] == "synthetic-legacy-key")
        #expect(ModelProfileStore.migrateLegacyKey(
            defaults: s.defaults, profile: profile,
            has: { keys[$0] != nil }, read: { keys[$0] },
            save: { keys[$1] = $0; return true }) == false)

        let second = ModelProfile(name: "Second")
        #expect(ModelProfileStore.migrateLegacyKey(
            defaults: s.defaults, profile: second,
            has: { keys[$0] != nil }, read: { keys[$0] },
            save: { keys[$1] = $0; return true }) == false)
        #expect(keys[second.keyAccount] == nil)  // never mix another profile's key
    }

    @Test func existingCustomSettingsMigrateToTheFirstProfile() {
        let suite = "ai.freefall.tests.custom-migration.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        store.set("Custom", forKey: "provider")
        store.set("legacy-model", forKey: "model")
        store.set("https://legacy.example/v1", forKey: "customBaseURL")
        let s = AppState(store: store)
        #expect(s.customProfiles.count == 1)
        #expect(s.activeCustomProfile?.model == "legacy-model")
        #expect(s.activeCustomProfile?.baseURL == "https://legacy.example/v1")
        #expect(!s.activeCustomProfile!.keyAccount.isEmpty)
    }
}
