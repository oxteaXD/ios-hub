import Foundation

/// nhentai 的各个接口。界面只认这个协议：正式运行时用 `NHLiveService`，
/// 调试构建里的界面测试换成一份假数据（见 `NHProbe`），公开的构建记录里不能出现站点内容。
protocol NHService {
    func cdn() async throws -> NHCDNConfig

    /// 最新上传的，一页 25 本。
    func latest(page: Int) async throws -> NHPage<NHGallerySummary>
    /// 现在正热门的几本（没有分页）。
    func popular() async throws -> [NHGallerySummary]
    func search(_ text: String, sort: NHSort, page: Int) async throws -> NHPage<NHGallerySummary>
    func tagged(tagID: Int, sort: NHSort, page: Int) async throws -> NHPage<NHGallerySummary>
    /// 随机一本，只要编号。
    func random() async throws -> Int

    /// 一本作品的全部信息，连同前几条评论、相关作品和收藏状态。
    func gallery(id: Int) async throws -> NHGallery
    func comments(galleryID: Int, page: Int) async throws -> NHPage<NHComment>

    /// 某一类标签，按热门排。
    func tags(type: String, perPage: Int) async throws -> [NHTag]
    /// 搜索框的联想：名字以这几个字母开头的标签。`type` 为 nil 时所有类型都找。
    func searchTags(_ prefix: String, type: String?, limit: Int) async throws -> [NHTag]

    /// 用这份凭据取自己的资料：验证凭据对不对时用。
    func me(credential: NHCredentialChoice) async throws -> NHUser
    /// 拿换新用的令牌换一对新的。
    func refresh(_ refreshToken: String) async throws -> NHTokens
    func favorites(query: String?, sort: NHFavoriteSort, page: Int) async throws -> NHPage<NHGallerySummary>
    /// 加入或移出收藏。返回之后是不是收藏着、一共多少人收藏。
    func setFavorite(_ favorite: Bool, galleryID: Int) async throws -> NHFavoriteState
}

/// 真的去请求 nhentai 的那一份。
struct NHLiveService: NHService {
    private var client: NHClient {
        NHClient.shared
    }

    func cdn() async throws -> NHCDNConfig {
        try await client.send("GET", "cdn", credential: .none, as: NHCDNConfig.self)
    }

    func latest(page: Int) async throws -> NHPage<NHGallerySummary> {
        try await client.send("GET", "galleries?page=\(page)", as: NHPage<NHGallerySummary>.self)
    }

    func popular() async throws -> [NHGallerySummary] {
        try await client.send("GET", "galleries/popular", as: [NHGallerySummary].self)
    }

    func search(_ text: String, sort: NHSort, page: Int) async throws -> NHPage<NHGallerySummary> {
        let path = "search?query=\(NHAPI.encode(text))&sort=\(sort.rawValue)&page=\(page)"
        return try await client.send("GET", path, as: NHPage<NHGallerySummary>.self)
    }

    func tagged(tagID: Int, sort: NHSort, page: Int) async throws -> NHPage<NHGallerySummary> {
        let path = "galleries/tagged?tag_id=\(tagID)&sort=\(sort.rawValue)&page=\(page)"
        return try await client.send("GET", path, as: NHPage<NHGallerySummary>.self)
    }

    func random() async throws -> Int {
        try await client.send("GET", "galleries/random", as: NHRandomResult.self).id
    }

    func gallery(id: Int) async throws -> NHGallery {
        // 收藏状态只有登录了才要，没登录时服务器也不会给。
        let include = NHSession.shared.isSignedIn ? "comments,related,favorite" : "comments,related"
        return try await client.send("GET", "galleries/\(id)?include=\(include)", as: NHGallery.self)
    }

    func comments(galleryID: Int, page: Int) async throws -> NHPage<NHComment> {
        try await client.send("GET", "galleries/\(galleryID)/comments?page=\(page)", as: NHPage<NHComment>.self)
    }

    func tags(type: String, perPage: Int) async throws -> [NHTag] {
        let path = "tags/\(NHAPI.encode(type))?sort=popular&page=1&per_page=\(perPage)"
        return try await client.send("GET", path, credential: .none, as: NHPage<NHTag>.self).result
    }

    func searchTags(_ prefix: String, type: String?, limit: Int) async throws -> [NHTag] {
        var body: [String: Any] = ["query": prefix, "limit": min(max(limit, 1), 50)]
        if let type {
            body["type"] = type
        }
        return try await client.send("POST", "tags/search", body: body, credential: .none, as: [NHTag].self)
    }

    func me(credential: NHCredentialChoice) async throws -> NHUser {
        try await client.send("GET", "user", credential: credential, as: NHUser.self)
    }

    func refresh(_ refreshToken: String) async throws -> NHTokens {
        try await client.send(
            "POST", "auth/refresh", body: ["refresh_token": refreshToken], credential: .none, as: NHTokens.self
        )
    }

    func favorites(query: String?, sort: NHFavoriteSort, page: Int) async throws -> NHPage<NHGallerySummary> {
        guard NHSession.shared.isSignedIn else { throw NHError.notSignedIn }
        var path = "favorites?sort=\(sort.rawValue)&page=\(page)"
        if let query, !query.isEmpty {
            path += "&q=\(NHAPI.encode(query))"
        }
        return try await client.send("GET", path, as: NHPage<NHGallerySummary>.self)
    }

    func setFavorite(_ favorite: Bool, galleryID: Int) async throws -> NHFavoriteState {
        guard NHSession.shared.isSignedIn else { throw NHError.notSignedIn }
        return try await client.send(
            favorite ? "POST" : "DELETE", "galleries/\(galleryID)/favorite", as: NHFavoriteState.self
        )
    }
}
