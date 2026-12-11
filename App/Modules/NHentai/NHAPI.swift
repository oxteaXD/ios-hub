import Foundation
import Observation

/// nhentai 新版接口的地址和登录凭据。
///
/// 接口文档在 <https://nhentai.net/api/v2/docs>（2026-12 时是 2.0.0）。浏览、搜索、详情、评论不用登录；
/// 收藏夹、加入收藏要带登录凭据，凭据有两种写法：网页登录后的令牌写成 `User <令牌>`，
/// 在网站设置里生成的 API Key 写成 `Key <API Key>`。
nonisolated enum NHAPI {
    static let baseURL = "https://nhentai.net/api/v2/"
    static let site = "https://nhentai.net"

    /// 接口文档请调用方写一个能认出来的 User-Agent。只写应用名和版本，不带任何个人信息。
    static let userAgent: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "Hub/\(version) (iOS)"
    }()

    /// 拿不到服务器列表时用的。
    static let fallbackImageServers = ["https://i1.nhentai.net", "https://i2.nhentai.net"]
    static let fallbackThumbServers = ["https://t1.nhentai.net", "https://t2.nhentai.net"]

    /// 查询串里的一个值。
    static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// 登录凭据。
nonisolated enum NHCredential: Codable, Hashable, Sendable {
    /// 网页登录之后拿到的令牌。换新令牌用的那一个不一定找得到。
    case user(access: String, refresh: String?)
    /// 在网站设置里生成的 API Key。
    case apiKey(String)
    /// 网页登录之后，接口认的是网页的 Cookie（找不到令牌时的退路）。
    case cookies(String)

    /// 请求头里要加的东西。
    var headers: [String: String] {
        switch self {
        case .user(let access, _):
            ["Authorization": "User \(access)"]
        case .apiKey(let key):
            ["Authorization": "Key \(key)"]
        case .cookies(let cookie):
            ["Cookie": cookie]
        }
    }

    var kindTitle: String {
        switch self {
        case .user, .cookies: "网页登录"
        case .apiKey: "API Key"
        }
    }
}

nonisolated enum NHError: LocalizedError, Sendable {
    case invalidRequest
    case network(String)
    case notSignedIn
    case unauthorized
    case rateLimited
    case notFound
    case server(status: Int, detail: String?)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidRequest:
            "请求的地址拼不出来"
        case .network(let message):
            "连不上 nhentai：\(message)"
        case .notSignedIn:
            "要先登录才能用这个功能（在「设置」里登录）"
        case .unauthorized:
            "登录已经失效，请重新登录"
        case .rateLimited:
            "请求太频繁了，nhentai 限制了一会儿，稍等一分钟再试"
        case .notFound:
            "找不到这一项，可能已经被删掉了"
        case .server(let status, let detail):
            if let detail, !detail.isEmpty {
                "nhentai 返回了错误（\(status)）：\(detail)"
            } else {
                "nhentai 返回了错误（\(status)）"
            }
        case .decoding(let message):
            "返回的数据读不懂：\(message)"
        }
    }
}

/// 发请求的地方。整个应用一份。
final class NHClient {
    static let shared = NHClient()

    private let session: URLSession

    private init() {
        // 独立的、不留痕迹的会话：不和另外几个应用共用缓存和 Cookie。
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    /// 发一个请求，把响应解成 `Response`。
    ///
    /// - Parameters:
    ///   - path: 相对路径，带查询串，不带开头的斜杠。查询串里的文字要先用 `NHAPI.encode` 编码。
    ///   - credential: 要带的登录凭据。`.session` 表示用现在登录着的（没登录就不带），`.none` 表示不带。
    func send<Response: Decodable>(
        _ method: String, _ path: String, body: [String: String]? = nil,
        credential: NHCredentialChoice = .session, as type: Response.Type
    ) async throws -> Response {
        let data = try await raw(method, path, body: body, credential: credential, retryAfterRefresh: true)
        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch let error as DecodingError {
            throw NHError.decoding(Self.describe(error))
        }
    }

    private func raw(
        _ method: String, _ path: String, body: [String: String]?,
        credential choice: NHCredentialChoice, retryAfterRefresh: Bool
    ) async throws -> Data {
        guard let url = URL(string: NHAPI.baseURL + path) else {
            throw NHError.invalidRequest
        }
        let state = NHSession.shared
        let credential: NHCredential?
        switch choice {
        case .session:
            credential = state.credential
        case .none:
            credential = nil
        case .given(let given):
            credential = given
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(NHAPI.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in credential?.headers ?? [:] {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw NHError.network(error.localizedDescription)
        }
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else {
            throw NHError.network("收到的不是 HTTP 响应")
        }
        switch http.statusCode {
        case 200...299:
            return data
        case 401:
            // 用的是现在登录着的凭据才算登录失效；验证新凭据时的 401 只说明那个凭据不对。
            guard choice.isSession, credential != nil else {
                throw NHError.unauthorized
            }
            if retryAfterRefresh, await state.refreshTokens() {
                return try await raw(method, path, body: body, credential: choice, retryAfterRefresh: false)
            }
            state.sessionExpired()
            throw NHError.unauthorized
        case 404:
            throw NHError.notFound
        case 429:
            throw NHError.rateLimited
        default:
            throw NHError.server(status: http.statusCode, detail: Self.detail(in: data))
        }
    }

    /// 出错时返回的说明。接口是 FastAPI 写的，说明在 `detail` 里，有时是一句话，有时是一组。
    private static func detail(in data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let text = object["detail"] as? String {
            return String(text.prefix(200))
        }
        if let list = object["detail"] as? [[String: Any]] {
            let messages = list.compactMap { $0["msg"] as? String }
            return messages.isEmpty ? nil : String(messages.joined(separator: "；").prefix(200))
        }
        return nil
    }

    /// 把解码出错的位置说清楚：接口要登录的部分没法在云端实测，出了问题要靠这句话定位。
    private static func describe(_ error: DecodingError) -> String {
        func location(_ context: DecodingError.Context) -> String {
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? "最外层" : path
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "\(location(context)) 里缺少 \(key.stringValue)"
        case .valueNotFound(_, let context):
            return "\(location(context)) 是空的"
        case .typeMismatch(_, let context):
            return "\(location(context)) 的类型不对"
        case .dataCorrupted(let context):
            return "\(location(context)) 读不出来"
        @unknown default:
            return "未知的原因"
        }
    }
}

/// 一个请求带哪份登录凭据。
nonisolated enum NHCredentialChoice: Sendable {
    /// 现在登录着的那份；没登录就不带。
    case session
    case none
    /// 指定的一份：验证刚拿到的凭据时用。
    case given(NHCredential)

    var isSession: Bool {
        if case .session = self { true } else { false }
    }
}

// MARK: - 图片地址

/// 图片服务器的列表：进来时取一次，取不到用固定的。
@Observable
final class NHServers {
    static let shared = NHServers()

    private(set) var imageServers = NHAPI.fallbackImageServers
    private(set) var thumbServers = NHAPI.fallbackThumbServers
    @ObservationIgnored private var hasLoaded = false

    func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        if let config = try? await NHSession.shared.service.cdn() {
            if !config.imageServers.isEmpty {
                imageServers = config.imageServers
            }
            if !config.thumbServers.isEmpty {
                thumbServers = config.thumbServers
            }
        }
    }

    /// 大图的地址。同一本作品固定用同一台服务器，按作品编号分开。
    func image(_ path: String, galleryID: Int) -> URL? {
        url(path, servers: imageServers, galleryID: galleryID)
    }

    /// 缩略图、封面的地址。
    func thumb(_ path: String, galleryID: Int) -> URL? {
        url(path, servers: thumbServers, galleryID: galleryID)
    }

    private func url(_ path: String, servers: [String], galleryID: Int) -> URL? {
        guard !path.isEmpty else { return nil }
        if path.hasPrefix("http") {
            return URL(string: path)
        }
        guard !servers.isEmpty else { return nil }
        var server = servers[abs(galleryID) % servers.count]
        while server.hasSuffix("/") {
            server.removeLast()
        }
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: server + "/" + trimmed)
    }
}
