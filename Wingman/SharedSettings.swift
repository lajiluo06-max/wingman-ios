import Foundation
import UIKit

/// 上架相关常量：换服务器 / 产品 ID 只改这里。
enum RemoteConfig {
    /// 后端地址（免 Key 模式）。上线前替换成你自己的域名，必须 HTTPS。
    static let baseURL = "https://wingman-api.example.com"
    static let weeklyProductID = "com.yourname.wingman.weekly"
    static let yearlyProductID = "com.yourname.wingman.yearly"
    /// 免费次数，仅用于本地文案展示；真实额度由服务端说了算。
    static let freeUses = 5
}

struct Settings: Codable, Equatable {
    /// 自带 Key 模式（开发者 / 自用）。上架版留空。
    var apiKey: String = ""
    var baseURL: String = "https://api.deepseek.com/v1"
    var model: String = "deepseek-chat"
    /// 有值 = 走后端订阅模式（免 Key）；nil = 走自带 Key 模式。
    /// 老版本存下来的配置里没有这个字段，解码为 nil，正好保持原行为。
    var serverURL: String? = RemoteConfig.baseURL

    /// 主 App 与键盘扩展共用。付费账号可启用 App Group；免费签名下两边各存一份。
    static let appGroupID = "group.com.yourname.wingman"
    private static let storageKey = "wingman.settings"

    static var hasAppGroup: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    static var store: UserDefaults {
        if hasAppGroup, let shared = UserDefaults(suiteName: appGroupID) {
            return shared
        }
        return .standard
    }

    /// 设备标识：必须让宿主 App 与键盘扩展算出同一个值，否则订阅在键盘里不生效。
    /// identifierForVendor 对同一 vendor（同 Team + 同 Bundle 前缀）的 App 与扩展是同一个 UUID。
    static var deviceId: String {
        if let id = UIDevice.current.identifierForVendor?.uuidString {
            return id.lowercased()
        }
        let fallbackKey = "wingman.device.fallback"
        if let saved = UserDefaults.standard.string(forKey: fallbackKey) {
            return saved
        }
        let generated = UUID().uuidString.lowercased()
        UserDefaults.standard.set(generated, forKey: fallbackKey)
        return generated
    }

    /// 是否走后端（免 Key）模式
    var useBackend: Bool {
        guard let server = serverURL?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !server.isEmpty && URL(string: server) != nil
    }

    var backendURL: URL? {
        guard useBackend, let server = serverURL?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return URL(string: server)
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
