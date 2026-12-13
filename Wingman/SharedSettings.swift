import Foundation
import UIKit

/// 上架相关常量：换服务器 / 产品 ID 只改这里。
enum RemoteConfig {
    /// 后端地址（免 Key 模式）。必须 HTTPS。
    /// 留空 = 默认「自带 Key」模式：不需要任何服务器，用户填自己的 Key 就能用。
    /// 有固定域名后填在这里，才会切到免 Key + 订阅计数模式。
    static let baseURL = ""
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
    /// v15 一次性迁移标记：老版本存成「空地址 / 占位域名」的，补上内置地址
    private static let migrationKey = "wingman.settings.migrated.v15"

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
        UIDevice.current.identifierForVendor?.uuidString.lowercased() ?? ""
    }

    /// 供界面自检：显示前 8 位，App 与键盘应当完全一致
    static var deviceIdShort: String { String(deviceId.prefix(8)) }

    static var deviceIdAvailable: Bool { !deviceId.isEmpty }

    /// 界面核对用：App 与键盘显示的 host 一致，才说明两边填的是同一台服务器。
    static func hostLabel(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let host = URL(string: value)?.host else { return "未设置" }
        return host
    }

    /// 是否走后端（免 Key）模式
    /// 占位域名 / 非 https 一律当作「没配」：否则首开必然撞网络错误，还找不到原因。
    var useBackend: Bool {
        guard let server = serverURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !server.isEmpty,
              !server.contains("example.com"),
              let url = URL(string: server),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil else { return false }
        return true
    }

    var backendURL: URL? {
        guard useBackend, let server = serverURL?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return URL(string: server)
    }

    static func load() -> Settings {
        var value: Settings
        if let data = store.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(Settings.self, from: data) {
            value = decoded
        } else {
            value = Settings()
        }

        // 老版本存下来的占位域名（example.com）当作没配，否则界面会显示一台不存在的服务器
        if let server = value.serverURL, server.contains("example.com") {
            value.serverURL = nil
        }

        // v15 一次性迁移：老版本里 serverURL 常被存成空串或占位域名，
        // 那样新内置地址永远不生效，键盘会一直报网络错误。只在首次运行时改一次。
        // 内置地址为空时（默认自带 Key）不做迁移，免得把用户填的地址清掉。
        if !store.bool(forKey: migrationKey) {
            let current = value.serverURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !RemoteConfig.baseURL.isEmpty, current.isEmpty || current.contains("example.com") {
                value.serverURL = RemoteConfig.baseURL
                value.save()
            }
            store.set(true, forKey: migrationKey)
        }
        return value
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Settings.store.set(data, forKey: Settings.storageKey)
    }
}

// MARK: - 会话草稿（多条收集）

/// 收集进来的一条消息。iOS 剪贴板一次只能装一条，
/// 所以用这个列表把「连续复制多条」攒起来，再一起交给军师。
struct DraftLine: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    /// 这条是我说的还是对方说的，默认对方；点一下可切换
    var mine = false
    /// 是不是从图片里认出来的（界面上打个图标）
    var image = false
}

enum DraftStore {
    private static let key = "wingman.draft"
    /// 上限：一张截图可能一次带进七八条，所以给宽一点
    static let maxCount = 20
    static let maxCharsPerLine = 300

    static func load() -> [DraftLine] {
        guard let data = Settings.store.data(forKey: key),
              let lines = try? JSONDecoder().decode([DraftLine].self, from: data) else { return [] }
        return lines
    }

    static func save(_ lines: [DraftLine]) {
        guard let data = try? JSONEncoder().encode(lines) else { return }
        Settings.store.set(data, forKey: key)
    }

    static func clear() {
        Settings.store.removeObject(forKey: key)
    }

    /// 剪贴板文本洗一遍：去掉首尾空白、压掉多余空行、截断超长内容
    static func sanitize(_ raw: String) -> String {
        let collapsed = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return String(collapsed.prefix(maxCharsPerLine))
    }
}
