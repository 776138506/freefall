import Foundation
import FreefallCore
import Testing
@testable import FreefallApp

@MainActor
@Suite struct LiveSettingsTests {
    @Test func missingLiveKeyExplainsTheProblemBeforeOpeningTheMicrophone() {
        let state = onboardingState()
        state.keyIsSaved = { _ in false }
        state.autoStartBrain = true
        state.brainURL = "ws://127.0.0.1:8765/v1/session"
        state.liveProvider = LiveProviders.appDefault

        state.setLive(true)

        #expect(!state.live && !state.wantsLive)
        #expect(state.liveDetail?.contains("GEMINI_API_KEY") == true)
        #expect(state.liveDetail?.contains("Settings > Models") == true)
    }

    @Test func liveProviderChoiceUpdatesTheSpecAndAppliesTheChange() {
        let state = onboardingState()
        var applied = 0
        state.applyBrainSettings = { applied += 1 }

        state.chooseLiveProvider("openai-realtime")
        #expect(state.liveProvider == "openai-realtime:gpt-realtime")
        #expect(applied == 1)

        state.setLiveModel("gpt-realtime-mini")
        #expect(state.liveProvider == "openai-realtime:gpt-realtime-mini")
        #expect(applied == 2)
    }
}
