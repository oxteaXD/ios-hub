#if DEBUG
import Foundation
import SwiftUI

// 只在调试构建里有：给界面测试用的假接口和自检。
// nhentai 不登录也能看到站点内容，公开的构建记录里不能出现这些，所以界面测试一律用假数据走流程。
// 入口在 `HubProbe`（启动参数 `-hub.probe nhFlow` / `nhTokenScan`）。

enum NHProbe {
    private static var hasEnteredFlow = false

    /// 用假数据从首页开始。状态只放在内存里，不碰保存着的登录凭据、设置和历史。
    static func flow() -> AnyView {
        if !hasEnteredFlow {
            hasEnteredFlow = true
            NHSession.shared.enterProbeMode(service: NHMockService())
            NHHistory.shared.enterProbeMode()
            NHTagCatalog.shared.enterProbeMode()
            NHHomeModel.shared.enterProbeMode()
            NHFavoritesModel.shared.reset()
            NHPopularModel.shared.enterProbeMode()
            NHFavoriteMarks.shared.enterProbeMode()
            NHSubscriptions.shared.enterProbeMode()
            NHSubscriptionFeed.shared.enterProbeMode()
            // 一份假的小译名表：标签「probe tag」译成「测试标签」，不联网更新。
            NHTranslations.shared.enterProbeMode(tables: ["tag": ["probe tag": "测试标签"]])
        }
        return AnyView(NHRootView().tint(NHModule.accent))
    }

    /// 标签译名的自检页。
    static func translations() -> AnyView {
        AnyView(NHTranslationsProbeView())
    }

    /// 网页登录里「从网页存的东西里挑令牌」那一步的自检页。
    static func tokenScan() -> AnyView {
        AnyView(NHTokenScanProbeView())
    }
}

// MARK: - 假接口

/// 一份假的 nhentai 接口。里面没有任何真实内容：作品叫「测试作品 1」「测试作品 2」……图片都是空的。
/// 每个请求都故意慢一点，让「正在取」的状态也走到。
final class NHMockService: NHService {
    static let apiKey = "probe"
    /// 列表一页 25 本，一共 3 页。
    static let perPage = 25
    static let pageCount = 3
    /// 每本 12 页。
    static let galleryPages = 12

    static let categoryTag = NHTag(id: 9001, type: "category", name: "doujinshi", slug: "doujinshi", count: 100)
    static let languageTag = NHTag(id: 9002, type: "language", name: "chinese", slug: "chinese", count: 100)
    static let artistTag = NHTag(id: 9101, type: "artist", name: "测试作者", slug: "probe-artist", count: 12)
    static let plainTag = NHTag(id: 9201, type: "tag", name: "probe tag", slug: "probe-tag", count: 34)
    static let groupTag = NHTag(id: 9301, type: "group", name: "测试社团", slug: "probe-group", count: 10)

    private var favorites: [Int] = []

    private func delay() async throws {
        try await Task.sleep(for: .milliseconds(150))
    }

    private static func summary(_ id: Int) -> NHGallerySummary {
        NHGallerySummary(
            id: id, mediaId: "probe-\(id)", englishTitle: "测试作品 \(id)", japaneseTitle: "テスト作品 \(id)",
            thumbnail: "", thumbnailWidth: 250, thumbnailHeight: 350,
            numPages: galleryPages, numFavorites: 100 + id,
            tagIds: [categoryTag.id, languageTag.id, artistTag.id, groupTag.id, plainTag.id]
        )
    }

    private static func page(_ ids: ClosedRange<Int>, number: Int) -> NHPage<NHGallerySummary> {
        NHPage(result: ids.map { summary($0) }, numPages: pageCount, perPage: perPage, total: perPage * pageCount)
    }

    private static func range(page: Int, offset: Int) -> ClosedRange<Int> {
        let start = offset + (page - 1) * perPage + 1
        return start...(start + perPage - 1)
    }

    func cdn() async throws -> NHCDNConfig {
        NHCDNConfig(imageServers: [], thumbServers: [])
    }

    func latest(page: Int) async throws -> NHPage<NHGallerySummary> {
        try await delay()
        return Self.page(Self.range(page: page, offset: 0), number: page)
    }

    func popular() async throws -> [NHGallerySummary] {
        try await delay()
        return (1...5).map { Self.summary(500 + $0) }
    }

    func search(_ text: String, sort: NHSort, page: Int) async throws -> NHPage<NHGallerySummary> {
        try await delay()
        return Self.page(Self.range(page: page, offset: 1000), number: page)
    }

    func tagged(tagID: Int, sort: NHSort, page: Int) async throws -> NHPage<NHGallerySummary> {
        try await delay()
        switch tagID {
        case Self.artistTag.id:
            // 订阅合并用：作者的作品是 3000、2998、2996……一共 3 页，从新到旧。
            let ids = (0..<Self.perPage).map { 3000 - 2 * ((page - 1) * Self.perPage + $0) }
            return NHPage(result: ids.map { Self.summary($0) }, numPages: Self.pageCount, perPage: Self.perPage)
        case Self.groupTag.id:
            // 社团只有 1 页 10 本：2999、2997……2981，和作者的作品交错。
            let ids = page == 1 ? (0..<10).map { 2999 - 2 * $0 } : []
            return NHPage(result: ids.map { Self.summary($0) }, numPages: 1, perPage: Self.perPage)
        default:
            return Self.page(Self.range(page: page, offset: 2000), number: page)
        }
    }

    func random() async throws -> Int {
        try await delay()
        return 777
    }

    func gallery(id: Int) async throws -> NHGallery {
        try await delay()
        let pages = (1...Self.galleryPages).map { number in
            // 横竖不一的几页，阅读页要按各自的比例摆。
            let wide = number.isMultiple(of: 4)
            return NHPageInfo(
                number: number, path: "", width: wide ? 1400 : 800, height: wide ? 1000 : 1200,
                thumbnail: "", thumbnailWidth: 200, thumbnailHeight: 280
            )
        }
        let poster = NHUser(id: 1, username: "测试读者")
        let comments = (1...3).map {
            NHComment(id: $0, galleryId: id, poster: poster, postDate: 1_700_000_000 + $0 * 60, body: "测试评论 \($0)")
        }
        return NHGallery(
            id: id, mediaId: "probe-\(id)",
            title: NHTitle(english: "测试作品 \(id)", japanese: "テスト作品 \(id)", pretty: "测试作品"),
            cover: NHImageInfo(path: "", width: 250, height: 350),
            thumbnail: NHImageInfo(path: "", width: 250, height: 350),
            scanlator: nil, uploadDate: 1_700_000_000,
            tags: [Self.categoryTag, Self.languageTag, Self.artistTag, Self.groupTag, Self.plainTag],
            numPages: Self.galleryPages, numFavorites: 100 + id + (favorites.contains(id) ? 1 : 0),
            pages: pages, comments: comments, commentCount: 5,
            related: [Self.summary(901), Self.summary(902)],
            isFavorited: NHSession.shared.isSignedIn ? favorites.contains(id) : nil
        )
    }

    func comments(galleryID: Int, page: Int) async throws -> NHPage<NHComment> {
        try await delay()
        let poster = NHUser(id: 1, username: "测试读者")
        let comments = (1...5).map {
            NHComment(id: $0, galleryId: galleryID, poster: poster, postDate: 1_700_000_000 + $0 * 60, body: "测试评论 \($0)")
        }
        return NHPage(result: comments, numPages: 1, total: 5)
    }

    func tags(type: String, perPage: Int) async throws -> [NHTag] {
        try await delay()
        switch type {
        case "language": return [Self.languageTag]
        case "category": return [Self.categoryTag]
        default: return [Self.plainTag]
        }
    }

    func searchTags(_ prefix: String, type: String?, limit: Int) async throws -> [NHTag] {
        try await delay()
        let extra = NHTag(id: 9202, type: "tag", name: "probe extra", slug: "probe-extra", count: 7)
        let all = [Self.plainTag, extra, Self.artistTag, Self.categoryTag, Self.languageTag]
        return all.filter { $0.name.lowercased().hasPrefix(prefix.lowercased()) && (type == nil || $0.type == type) }
    }

    func me(credential: NHCredentialChoice) async throws -> NHUser {
        try await delay()
        switch credential {
        case .given(.apiKey(Self.apiKey)):
            return NHUser(id: 42, username: "测试用户")
        case .session where NHSession.shared.isSignedIn:
            return NHUser(id: 42, username: "测试用户")
        default:
            throw NHError.unauthorized
        }
    }

    func refresh(_ refreshToken: String) async throws -> NHTokens {
        throw NHError.unauthorized
    }

    func favorites(query: String?, sort: NHFavoriteSort, page: Int) async throws -> NHPage<NHGallerySummary> {
        try await delay()
        guard NHSession.shared.isSignedIn else { throw NHError.notSignedIn }
        return NHPage(result: favorites.reversed().map { Self.summary($0) }, numPages: 1, total: favorites.count)
    }

    func setFavorite(_ favorite: Bool, galleryID: Int) async throws -> NHFavoriteState {
        try await delay()
        guard NHSession.shared.isSignedIn else { throw NHError.notSignedIn }
        favorites.removeAll { $0 == galleryID }
        if favorite {
            favorites.append(galleryID)
        }
        return NHFavoriteState(favorited: favorite, numFavorites: 100 + galleryID + (favorite ? 1 : 0))
    }
}

// MARK: - 网页登录：挑令牌

/// 拿几组假的网页存储内容，看能不能把令牌挑出来、不是令牌的会不会被挑进去。
/// 真的网页把令牌存在哪儿不知道（要登录才看得到），所以这几组把常见的几种存法都摆一遍。
enum NHTokenScanCheck {
    /// 一个看起来像 JWT 的假令牌（三段都是随手编的）。
    private static let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJwcm9iZSJ9.c2lnbmF0dXJlLXByb2Jl"
    private static let refresh = "eyJhbGciOiJIUzI1NiJ9.eyJ0eXAiOiJyZWZyZXNoIn0.cmVmcmVzaC1wcm9iZQ"
    private static let opaque = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6"

    static func run() -> String {
        var lines: [String] = []
        func check(_ name: String, _ values: [NHWebValue], expect: [String], reject: [String] = []) {
            let found = NHWebLogin.tokenCandidates(in: values).map(\.value)
            let missing = expect.filter { !found.contains($0) }
            let wrong = reject.filter { found.contains($0) }
            lines.append("\(name)：\(missing.isEmpty && wrong.isEmpty ? "对" : "不对（少了 \(missing.count) 个，多了 \(wrong.count) 个）")")
        }

        check("本地存储里直接存着 JWT", [
            NHWebValue(source: .storage, name: "access_token", value: jwt),
        ], expect: [jwt])
        check("存成 JSON，里面分成两个", [
            NHWebValue(source: .storage, name: "auth", value: #"{"accessToken":"\#(jwt)","refreshToken":"\#(refresh)","user":{"id":1}}"#),
        ], expect: [jwt, refresh])
        check("Cookie 里名字带 token 的不透明串", [
            NHWebValue(source: .cookie, name: "session_token", value: opaque),
            NHWebValue(source: .cookie, name: "theme", value: "dark-mode-default-setting"),
        ], expect: [opaque], reject: ["dark-mode-default-setting"])
        check("值前面带着 Bearer", [
            NHWebValue(source: .storage, name: "authorization", value: "Bearer \(jwt)"),
        ], expect: [jwt])
        check("无关的东西不挑", [
            NHWebValue(source: .storage, name: "settings", value: #"{"blur":true,"language":"english"}"#),
            NHWebValue(source: .cookie, name: "csrftoken", value: "short"),
        ], expect: [], reject: ["short"])
        return lines.joined(separator: "；")
    }
}

private struct NHTokenScanProbeView: View {
    @State private var result = ""

    var body: some View {
        ScrollView {
            Text(verbatim: result)
                .font(.footnote)
                .padding()
                .accessibilityIdentifier("probe.nh.tokenScan")
        }
        .task {
            result = NHTokenScanCheck.run()
        }
    }
}
// MARK: - 标签译名

/// 安装包里带的译名：各类有多少条；Markdown 清理对不对；几个常见标签查不查得到（只报对错，不写译名）；
/// 搜索联想拆词对不对。
private struct NHTranslationsProbeView: View {
    @State private var result = ""

    var body: some View {
        ScrollView {
            Text(verbatim: result)
                .font(.footnote)
                .padding()
                .accessibilityIdentifier("probe.nh.translations")
        }
        .task {
            result = Self.run()
        }
    }

    private static func run() -> String {
        var lines: [String] = []
        let counts = NHTranslations.bundledCounts()
        lines.append("安装包里的译名：" + ["tag", "parody", "character", "language", "category"]
            .map { "\($0) \(counts[$0] ?? 0) 条" }.joined(separator: "、"))

        let cleaned = NHTranslations.clean("![图标](https://example.com/a.webp)长筒袜") == "长筒袜"
            && NHTranslations.clean("[链接](https://example.com)文字") == "链接文字"
        lines.append("清理 Markdown：\(cleaned ? "对" : "不对")")

        let translations = NHTranslations.shared
        let common = ["big breasts", "sole female", "nakadashi", "full color", "stockings"]
        let found = common.filter { translations.translation(type: "tag", name: $0) != nil }.count
        lines.append("常见标签查到译名：\(found) / \(common.count)")
        let skipsArtist = translations.translation(type: "artist", name: "big breasts") == nil
        lines.append("作者不翻译：\(skipsArtist ? "对" : "不对")")

        var tokenOK = true
        let token = NHSearchToken.current(in: #"language:chinese -tag:"big bre"#)
        tokenOK = tokenOK && token.negated && token.type == "tag" && token.word == "big bre"
            && token.prefix == "language:chinese "
        let suggestion = NHTagSuggestion(type: "tag", name: "big breasts", translation: nil, count: nil)
        tokenOK = tokenOK && NHSearchToken.complete(#"language:chinese -tag:"big bre"#, with: suggestion)
            == #"language:chinese -tag:"big breasts" "#
        tokenOK = tokenOK && NHSearchToken.current(in: "").word.isEmpty
        lines.append("联想拆词：\(tokenOK ? "对" : "不对")")
        return lines.joined(separator: "；")
    }
}
#endif
