import Foundation
import FreefallClient
import FreefallCore
import Testing
@testable import FreefallApp

/// Explicit opt-in diagnostic for a real profile. No key value or model request
/// is printed or sent; the test only proves the selected profile maps correctly.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["FREEFALL_PROFILE_KEYCHAIN_TEST"] == "1"))
func selectedProfileKeyReachesTheBrainEnvironment() throws {
    let store = try #require(UserDefaults(suiteName: "ai.freefall.app"))
    let state = AppState(store: store)
    let profile = try #require(state.activeCustomProfile)
    let direct = try #require(KeychainStore.read(account: profile.keyAccount))
    let mapped = state.brainKeys(read: { KeychainStore.keys(for: $0) })
    #expect(mapped["OPENAI_COMPATIBLE_API_KEY"] == direct)
    let environment = BrainLaunch.childEnvironment(base: [:], keys: mapped)
    #expect(environment["OPENAI_COMPATIBLE_API_KEY"] == direct)
}
