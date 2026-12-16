import Foundation

/// A named OpenAI-compatible setup. The Keychain account is derived from the
/// stable UUID; the key's value is never part of this Codable record.
public struct ModelProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var baseURL: String
    public var model: String

    public init(id: String = UUID().uuidString, name: String, baseURL: String = "", model: String = "") {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.model = model
    }

    public var keyAccount: String {
        "FREEFALL_PROFILE_" + id.replacingOccurrences(of: "-", with: "_").uppercased()
    }
}

public enum ModelProfileStore {
    public static let profilesKey = "customModelProfiles"
    public static let activeKey = "activeCustomModelProfile"

    public static func load(_ defaults: UserDefaults) -> [ModelProfile] {
        guard let data = defaults.data(forKey: profilesKey) else { return [] }
        return (try? JSONDecoder().decode([ModelProfile].self, from: data)) ?? []
    }

    public static func save(_ profiles: [ModelProfile], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        defaults.set(data, forKey: profilesKey)
    }
}
