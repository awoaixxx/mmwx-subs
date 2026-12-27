import Foundation

struct Subscription: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var urlString: String
    var upload: Int64?
    var download: Int64?
    var total: Int64?
    var expire: Int64?
    var profileTitle: String?
    var nodeCount: Int?
    var lastRefreshed: Date?
    var lastError: String?

    var used: Int64 { (upload ?? 0) + (download ?? 0) }
    var hasTraffic: Bool { total != nil }
    var progress: Double {
        guard let total, total > 0 else { return 0 }
        return min(1, max(0, Double(used) / Double(total)))
    }
    var expireDate: Date? {
        guard let expire, expire > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(expire))
    }
    var daysLeft: Int? {
        guard let expireDate else { return nil }
        return Int(ceil(expireDate.timeIntervalSinceNow / 86400))
    }
    var host: String {
        URL(string: urlString)?.host ?? ""
    }
    var displayName: String {
        if !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        if let profileTitle, !profileTitle.isEmpty { return profileTitle }
        return host.isEmpty ? "未命名订阅" : host
    }

    /// Return the link with the `t` query item replaced (fragment kept,
    /// so a `#rename=...` parser fragment survives).
    func variantURL(t: String?) -> String {
        guard var components = URLComponents(string: urlString) else { return urlString }
        var items = (components.queryItems ?? []).filter { $0.name != "t" }
        if let t {
            items.append(URLQueryItem(name: "t", value: t))
        }
        components.queryItems = items.isEmpty ? nil : items
        return components.string ?? urlString
    }

    var isMMWX: Bool {
        let lower = urlString.lowercased()
        return lower.contains("mmwx") || lower.contains("miaomiaowu")
            || URLComponents(string: urlString)?.queryItems?.contains(where: { $0.name == "t" }) == true
    }
}

struct Account: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var remark: String = ""
    var subscriptions: [Subscription] = []
}

struct BackupFile: Codable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var accounts: [Account]
}

enum FormatVariant: Identifiable {
    case original, v2ray, qx, clash, surge, loon, shadowrocket

    var id: String { label }
    var label: String {
        switch self {
        case .original: return "原始链接"
        case .v2ray: return "圈X解析器 (t=v2ray)"
        case .qx: return "圈X整份配置 (t=qx)"
        case .clash: return "Clash (t=clash)"
        case .surge: return "Surge (t=surge)"
        case .loon: return "Loon (t=loon)"
        case .shadowrocket: return "Shadowrocket (t=shadowrocket)"
        }
    }
    var tValue: String? {
        switch self {
        case .original: return nil
        case .v2ray: return "v2ray"
        case .qx: return "qx"
        case .clash: return "clash"
        case .surge: return "surge"
        case .loon: return "loon"
        case .shadowrocket: return "shadowrocket"
        }
    }
    func url(for subscription: Subscription) -> String {
        if self == .original { return subscription.urlString }
        return subscription.variantURL(t: tValue)
    }
    static let all: [FormatVariant] = [.original, .v2ray, .qx, .clash, .surge, .loon, .shadowrocket]
}

enum Formatters {
    static func gb(_ bytes: Int64) -> String {
        let value = Double(bytes) / 1_073_741_824
        if value >= 100 { return String(format: "%.0f GB", value) }
        if value >= 10 { return String(format: "%.1f GB", value) }
        return String(format: "%.2f GB", value)
    }

    static func date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func dateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
