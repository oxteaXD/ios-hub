// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 NetworkingFeature 模块：去站点读写「我的标签」。
// 请求的写法照两个开源客户端（JHenTai、EhViewer_CN_SXJ），两边一致：
// - 读：GET mytags?tagset=<组>；
// - 加：POST 同一个地址，usertag_action=add，订阅带 tagwatch_new=on，屏蔽带 taghide_new=on；
// - 删：POST 同一个地址，usertag_action=mass，modify_usertags[]=<编号>。
// 加和删之后站点回的就是改完的这一组（中间可能先跳转一次，URLSession 会自己跟过去）。
//
// 屏蔽的上传者不在「我的标签」里，而在站点设置（uconfig.php，EhPanda 的设置档）的「屏蔽的上传者」那一栏（xu）。
// 站点设置只能整张表一起交，这里直接用 EhPanda 设置页读、交设置的那两个请求（EhSettingRequest、
// SubmitEhSettingChangesRequest），只改那一栏。

public import AppModels
import AppTools
public import Foundation
import Kanna
import ParserFeature

/// 去站点读写「我的标签」，装在 `HubMyTags.shared.backend` 上。
/// 用哪个站点（E-Hentai 还是 ExHentai）每次请求时现取，跟着设置走。
public struct HubMyTagsLiveBackend: HubMyTagsBackend {
    private let host: @Sendable () -> GalleryHost
    private let urlSession: URLSession

    public init(urlSession: URLSession = .shared, host: @escaping @Sendable () -> GalleryHost) {
        self.urlSession = urlSession
        self.host = host
    }

    public func fetch(tagSet: Int) async throws -> HubMyTagsPage {
        let reply = try await HubMyTagsRequest(host: host(), tagSet: tagSet, form: nil, urlSession: urlSession).response()
        return try reply.unwrapped()
    }

    public func add(_ name: String, watch: Bool, hide: Bool, color: String, weight: Int, tagSet: Int) async throws -> HubMyTagsPage {
        try await submit(HubMyTagsForm.add(name: name, watch: watch, hide: hide, color: color, weight: weight), tagSet: tagSet)
    }

    public func remove(id: Int, tagSet: Int) async throws -> HubMyTagsPage {
        try await submit(HubMyTagsForm.remove(id: id), tagSet: tagSet)
    }

    public func fetchExcludedUploaders() async throws -> [String] {
        let setting = try await EhSettingRequest(host: host(), urlSession: urlSession).response()
        return HubExcludedUploaders.names(in: setting.excludedUploaders)
    }

    public func changeExcludedUploader(_ name: String, excluded: Bool) async throws -> [String] {
        let galleryHost = host()
        // 先读出站点上现在的整张设置表，只改「屏蔽的上传者」那一栏，其余原样交回去。
        var setting = try await EhSettingRequest(host: galleryHost, urlSession: urlSession).response()
        guard let text = HubExcludedUploaders.text(setting.excludedUploaders, changing: name, excluded: excluded) else {
            throw HubMyTagsSiteError(message: "屏蔽的上传者已经满 \(HubExcludedUploaders.limit) 个了，先在设置里删掉一些再试")
        }
        let current = HubExcludedUploaders.names(in: setting.excludedUploaders)
        let wanted = HubExcludedUploaders.names(in: text)
        // 站点上本来就是这样（比如在网页上已经改过）：不用再交一遍。
        guard wanted != current else { return current }
        setting.excludedUploaders = text
        let saved = try await SubmitEhSettingChangesRequest(
            host: galleryHost, ehSetting: setting, urlSession: urlSession
        ).response()
        return HubExcludedUploaders.names(in: saved.excludedUploaders)
    }

    private func submit(_ form: String, tagSet: Int) async throws -> HubMyTagsPage {
        let galleryHost = host()
        let reply = try await HubMyTagsRequest(host: galleryHost, tagSet: tagSet, form: form, urlSession: urlSession).response()
        guard case .unreadable = reply else { return try reply.unwrapped() }
        // 交完回来的不是「我的标签」页面：改动多半已经生效，只是没把改完的页面带回来。再读一遍，以站点上的为准。
        let reread = try await HubMyTagsRequest(host: galleryHost, tagSet: tagSet, form: nil, urlSession: urlSession).response()
        return try reread.unwrapped()
    }
}

/// 「我的标签」页面上那张表单要交的内容。按固定的顺序拼，自检能拿它和写好的答案逐字比较。
enum HubMyTagsForm {
    static func add(name: String, watch: Bool, hide: Bool, color: String, weight: Int) -> String {
        var pairs = [("usertag_action", "add"), ("tagname_new", name)]
        if watch { pairs.append(("tagwatch_new", "on")) }
        if hide { pairs.append(("taghide_new", "on")) }
        pairs += [("tagcolor_new", color), ("tagweight_new", String(weight)), ("usertag_target", "0")]
        return encode(pairs)
    }

    static func remove(id: Int) -> String {
        encode([
            ("usertag_action", "mass"),
            ("tagname_new", ""),
            ("tagcolor_new", ""),
            ("usertag_target", "0"),
            ("tagweight_new", "10"),
            ("modify_usertags[]", String(id))
        ])
    }

    /// 键和值各自转义再拼起来。只放过 ASCII 的字母、数字和「-._~」，`&`、`=`、`+`、空格、`:` 都会被转义。
    static func encode(_ pairs: [(String, String)]) -> String {
        pairs.map { key, value in escape(key) + "=" + escape(value) }.joined(separator: "&")
    }

    private static let allowed: CharacterSet = {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "-._~")
        return allowed
    }()

    private static func escape(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// 一次请求读回来的结果。
enum HubMyTagsReply: Sendable {
    case page(HubMyTagsPage)
    /// 站点明确说了不行，比如这一组标签满了。
    case refused(String)
    /// 回来的不是「我的标签」页面：没登录、登录过期，或者站点报了别的错。
    case unreadable(String)

    func unwrapped() throws -> HubMyTagsPage {
        switch self {
        case .page(let page):
            return page
        case .refused(let message), .unreadable(let message):
            throw HubMyTagsSiteError(message: message)
        }
    }
}

struct HubMyTagsRequest: Request {
    let host: GalleryHost
    let tagSet: Int
    /// 要交的表单，读的时候是 nil。
    let form: String?
    let urlSession: URLSession

    func response() async throws(AppError) -> HubMyTagsReply {
        // 地址是 mytags?tagset=<组>。查询参数用 URLComponents 拼，不用 appending(queryItems:)：
        // AppTools 和 Foundation 各有一个同名同参数的，两个模块都引入时让编译器去挑不稳妥。
        let base = Defaults.URL.myTags(host: host)
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "tagset", value: String(tagSet))]
        var request = URLRequest(url: components?.url ?? base)
        if let form {
            request.httpMethod = "POST"
            request.httpBody = Data(form.utf8)
            request.setURLEncodedContentType()
        }
        // 加、删会改站点上的数据，回应丢了也不能再发一遍（再「加」一次会撞上刚加的那条），所以只发一次。
        let (data, _) = try await fetch(request, in: urlSession, attempts: form == nil ? 4 : 1)
        return Self.reply(from: data, requestedTagSet: tagSet)
    }

    /// 把站点回的页面读成结果。单独拿出来，自检能拿写好的页面直接喂给它。
    static func reply(from data: Data, requestedTagSet: Int) -> HubMyTagsReply {
        if String(decoding: data, as: UTF8.self).contains("No more tags can be added to this tagset") {
            return .refused("这一组标签已经满了，先在网页上删掉一些再试")
        }
        do {
            let document = try Kanna.HTML(html: data, encoding: .utf8)
            return .page(try HubMyTagsParser.parse(doc: document, requestedTagSet: requestedTagSet))
        } catch let error as HubMyTagsSiteError {
            return .unreadable(error.message)
        } catch {
            return .unreadable("没读懂站点回的页面")
        }
    }
}
