import Foundation

/// UI language, persisted by AppState. English is always the source key, so
/// switching back gives the exact upstream wording for comparison.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        }
    }

    public static func preferred(_ identifiers: [String] = Locale.preferredLanguages) -> AppLanguage {
        identifiers.first(where: { $0.lowercased().hasPrefix("zh") }) != nil ? .simplifiedChinese : .english
    }
}

/// Small runtime localizer with immediate switching. Unlike AppleLanguages,
/// this does not require restarting the app or changing macOS preferences.
/// Unknown English keys deliberately fall back to the original English.
public enum L10n {
    public static var language: AppLanguage = .english

    public static func text(_ english: String, language: AppLanguage) -> String {
        language == .simplifiedChinese ? (zhHans[english] ?? english) : english
    }

    public static func text(_ english: String) -> String {
        text(english, language: language)
    }
}

/// Translate one English source string. Keep the English spelling and
/// punctuation as the key; add or adjust Chinese in LocalizationZhHans.swift.
public func tr(_ english: String) -> String { L10n.text(english) }

/// Translate a format string, allowing Chinese word order to differ.
public func trf(_ english: String, _ arguments: CVarArg...) -> String {
    String(format: tr(english), arguments: arguments)
}
