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
    public static let legacyKeyAccount = "OPENAI_COMPATIBLE_API_KEY"
    public static let migrationKey = "customModelProfileKeyMigration"

    public static func load(_ defaults: UserDefaults) -> [ModelProfile] {
        guard let data = defaults.data(forKey: profilesKey) else { return [] }
        return (try? JSONDecoder().decode([ModelProfile].self, from: data)) ?? []
    }

    public static func save(_ profiles: [ModelProfile], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        defaults.set(data, forKey: profilesKey)
    }

    /// Migrate the pre-profile key only once, only onto the currently selected
    /// legacy profile. New profiles never silently inherit another profile's key.
    public static func migrateLegacyKey(defaults: UserDefaults, profile: ModelProfile,
                                        has: (String) -> Bool, read: (String) -> String?,
                                        save: (String, String) -> Bool) -> Bool {
        guard !defaults.bool(forKey: migrationKey) else { return false }
        if profile.keyAccount == legacyKeyAccount || has(profile.keyAccount) {
            defaults.set(true, forKey: migrationKey)
            return false
        }
        guard let key = read(legacyKeyAccount), !key.isEmpty else {
            defaults.set(true, forKey: migrationKey)
            return false
        }
        guard save(key, profile.keyAccount) else { return false }  // retry next launch
        defaults.set(true, forKey: migrationKey)
        return true
    }
}
