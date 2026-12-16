import Foundation
import FreefallCore
import Testing
@testable import FreefallApp

@MainActor
@Suite(.serialized) struct LanguageSettingsTests {
    @Test func languageSwitchIsImmediatePersistentAndDoesNotChangeModelSettings() {
        let suite = "ai.freefall.tests.language.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        defer {
            store.removePersistentDomain(forName: suite)
            L10n.language = .english
        }
        store.set("zh-Hans", forKey: "appLanguage")
        let state = AppState(store: store)
        state.provider = "Custom"
        state.model = "model-id"
        state.customBaseURL = "https://api.siliconflow.cn/v1"

        #expect(state.appLanguage == .simplifiedChinese)
        state.appLanguage = .simplifiedChinese  // persists even if equal values are assigned
        #expect(store.string(forKey: "appLanguage") == "zh-Hans")
        #expect(L10n.language == .simplifiedChinese)
        #expect(tr("Settings") == "设置")

        state.appLanguage = .english
        #expect(tr("Settings") == "Settings")
        #expect(store.string(forKey: "appLanguage") == "en")
        #expect(state.provider == "Custom" && state.model == "model-id")
        #expect(state.customBaseURL == "https://api.siliconflow.cn/v1")
    }
}
