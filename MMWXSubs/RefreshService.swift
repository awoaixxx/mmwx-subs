import Foundation

struct RefreshResult {
    var upload: Int64?
    var download: Int64?
    var total: Int64?
    var expire: Int64?
    var profileTitle: String?
    var nodeCount: Int?
    var error: String?
}

enum RefreshService {
    private static let userAgent = "Quantumult X/1.10.0"

    static func refresh(_ subscription: Subscription, includeNodeCount: Bool) async -> RefreshResult {
        var result = RefreshResult()
        guard let url = URL(string: subscription.urlString),
              url.scheme == "http" || url.scheme == "https" else {
            result.error = "链接格式不对"
            return result
        }

        // HEAD first: MMWX (and most panels) return subscription-userinfo
        // and profile-title headers without sending the node list.
        var headRequest = URLRequest(url: url, timeoutInterval: 15)
        headRequest.httpMethod = "HEAD"
        headRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await URLSession.shared.data(for: headRequest)
            guard let http = response as? HTTPURLResponse else {
                result.error = "响应异常"
                return result
            }
            guard (200..<300).contains(http.statusCode) else {
                result.error = "HTTP \(http.statusCode)"
                return result
            }
            parseHeaders(http, into: &result)
        } catch {
            result.error = friendly(error)
            return result
        }

        if result.total == nil && result.expire == nil && !includeNodeCount {
            result.error = "响应里没有流量信息"
            return result
        }

        if includeNodeCount {
            let getURLString = subscription.isMMWX
                ? subscription.variantURL(t: "v2ray")
                : subscription.urlString
            if let getURL = URL(string: getURLString) {
                var getRequest = URLRequest(url: getURL, timeoutInterval: 20)
                getRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                if let (data, response) = try? await URLSession.shared.data(for: getRequest),
                   let http = response as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode) {
                    parseHeaders(http, into: &result)
                    result.nodeCount = countNodes(in: data)
                }
            }
        }

        if result.total == nil && result.expire == nil && result.nodeCount == nil {
            result.error = "响应里没有流量信息"
        }
        return result
    }

    private static func parseHeaders(_ http: HTTPURLResponse, into result: inout RefreshResult) {
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            headers[String(describing: key).lowercased()] = String(describing: value)
        }
        if let userinfo = headers["subscription-userinfo"] {
            for part in userinfo.split(separator: ";") {
                let pair = part.split(separator: "=", maxSplits: 1)
                guard pair.count == 2,
                      let value = Int64(pair[1].trimmingCharacters(in: .whitespaces)) else { continue }
                switch pair[0].trimmingCharacters(in: .whitespaces).lowercased() {
                case "upload": result.upload = value
                case "download": result.download = value
                case "total": result.total = value
                case "expire": result.expire = value
                default: break
                }
            }
        }
        if let title = headers["profile-title"] {
            result.profileTitle = decodeProfileTitle(title)
        }
    }

    static func decodeProfileTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("base64:") {
            let encoded = String(trimmed.dropFirst("base64:".count))
            if let data = Data(base64Encoded: encoded),
               let decoded = String(data: data, encoding: .utf8) {
                return decoded
            }
        }
        return trimmed
    }

    /// Count nodes in a subscription body: base64 link lists, plain link
    /// lines, Clash `proxies:` YAML, or Quantumult X `[server_local]` lines.
    static func countNodes(in data: Data) -> Int? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let schemes = ["vless://", "vmess://", "trojan://", "ss://", "ssr://",
                       "hysteria://", "hysteria2://", "hy2://", "tuic://",
                       "anytls://", "snell://", "wireguard://", "socks://", "socks5://"]

        func linkCount(_ body: String) -> Int {
            body.split(whereSeparator: \.isNewline).filter { line in
                let lower = line.lowercased().trimmingCharacters(in: .whitespaces)
                return schemes.contains(where: { lower.hasPrefix($0) })
            }.count
        }

        var count = linkCount(text)

        // Whole-body base64 (v2ray style).
        let compact = text.filter { !$0.isWhitespace }
        if count == 0, let decoded = Data(base64Encoded: compact),
           let decodedText = String(data: decoded, encoding: .utf8) {
            count = linkCount(decodedText)
        }

        if count == 0 {
            // Clash YAML: "- name:" entries (block or inline flow style).
            let clashCount = text.split(whereSeparator: \.isNewline).filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed.hasPrefix("- name:") || trimmed.hasPrefix("- {\"name\"")
                    || trimmed.hasPrefix("- {name:")
            }.count
            count = clashCount
        }

        if count == 0 {
            // Quantumult X node lines: vless=host:port,... etc.
            let prefixes = ["vless=", "vmess=", "trojan=", "shadowsocks=", "ss=",
                            "hysteria2=", "anytls=", "socks5=", "http=", "https="]
            count = text.split(whereSeparator: \.isNewline).filter { line in
                let lower = line.lowercased().trimmingCharacters(in: .whitespaces)
                return prefixes.contains(where: { lower.hasPrefix($0) })
            }.count
        }

        return count > 0 ? count : nil
    }

    private static func friendly(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return "请求超时"
            case .notConnectedToInternet: return "没有网络"
            case .cannotFindHost, .dnsLookupFailed: return "域名解析失败"
            case .secureConnectionFailed, .serverCertificateUntrusted: return "TLS 连接失败"
            default: return "网络错误 (\(urlError.code.rawValue))"
            }
        }
        return error.localizedDescription
    }
}
