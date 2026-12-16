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
}
