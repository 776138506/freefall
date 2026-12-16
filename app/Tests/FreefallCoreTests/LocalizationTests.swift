import Foundation
import Testing
@testable import FreefallCore

@Suite(.serialized) struct LocalizationTests {
    @Test func englishAlwaysReturnsTheExactUpstreamText() {
        let source = "Ask before sending, deleting, paying or entering a password"
        #expect(L10n.text(source, language: .english) == source)
        #expect(L10n.text("Not translated yet", language: .english) == "Not translated yet")
    }

    @Test func chineseUsesTheTableAndFallsBackToEnglish() {
        #expect(L10n.text("Settings", language: .simplifiedChinese) == "设置")
        #expect(L10n.text("Not translated yet", language: .simplifiedChinese) == "Not translated yet")
        #expect(AppLanguage.preferred(["zh-Hans-CN"]) == .simplifiedChinese)
        #expect(AppLanguage.preferred(["en-US"]) == .english)
    }

    @Test func switchingRestoresEnglishWithoutChangingTheSourceKey() {
        let old = L10n.language
        defer { L10n.language = old }
        let source = "Voice stays on this Mac"
        L10n.language = .simplifiedChinese
        #expect(tr(source) == "语音保留在此 Mac 上")
        L10n.language = .english
        #expect(tr(source) == source)
    }
}
