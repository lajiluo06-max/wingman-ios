import Foundation

struct Settings: Codable, Equatable {
    var apiKey: String = ""
    var baseURL: String = "https://api.deepseek.com/v1"
    var model: String = "deepseek-chat"

    /// 主 App 与键盘扩展共用。上线前改成你自己的 App Group。
    static let appGroupID = "group.com.yourname.wingman"
    private static let storageKey = "wingman.settings"

    /// 免费签名（没有 App Groups 能力）时容器为 nil，
    /// 自动退回各自沙盒的 .standard —— 键盘端因此需要单独填一次 Key。
    static var hasAppGroup: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    static var store: UserDefaults {
        if hasAppGroup, let shared = UserDefaults(suiteName: appGroupID) {
            return shared
        }
        return .standard
    }

    static func load() -> Settings {
        if let data = store.data(forKey: storageKey),
           let value = try? JSONDecoder().decode(Settings.self, from: data) {
            return value
        }
        return Settings()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Settings.store.set(data, forKey: Settings.storageKey)
    }
}
