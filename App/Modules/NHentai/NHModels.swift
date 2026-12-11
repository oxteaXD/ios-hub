import Foundation

// nhentai 新版接口（`/api/v2`）返回的数据。字段名照接口文档（`/api/v2/openapi.json`，2.0.0），
// 解码时把下划线写法转成驼峰（见 `NHClient`）。文档里标着可以没有的字段都写成可选的，免得少一项整页出不来。

/// 列表里的一本：只有标题、缩略图、页数这些，标签只有编号。
nonisolated struct NHGallerySummary: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var mediaId: String
    var englishTitle: String
    var japaneseTitle: String?
    /// 缩略图在图片服务器上的路径，比如 `galleries/123/thumb.webp`。
    var thumbnail: String
    var thumbnailWidth: Int
    var thumbnailHeight: Int
    var numPages: Int?
    var numFavorites: Int?
    var tagIds: [Int]?

    init(
        id: Int, mediaId: String, englishTitle: String, japaneseTitle: String? = nil,
        thumbnail: String, thumbnailWidth: Int = 250, thumbnailHeight: Int = 350,
        numPages: Int? = nil, numFavorites: Int? = nil, tagIds: [Int]? = nil
    ) {
        self.id = id
        self.mediaId = mediaId
        self.englishTitle = englishTitle
        self.japaneseTitle = japaneseTitle
        self.thumbnail = thumbnail
        self.thumbnailWidth = thumbnailWidth
        self.thumbnailHeight = thumbnailHeight
        self.numPages = numPages
        self.numFavorites = numFavorites
        self.tagIds = tagIds
    }

    /// 缩略图的宽比高。接口给的尺寸不对劲时按 0.7 算。
    var thumbnailAspect: CGFloat {
        guard thumbnailWidth > 0, thumbnailHeight > 0 else { return 0.7 }
        return CGFloat(thumbnailWidth) / CGFloat(thumbnailHeight)
    }
}

nonisolated struct NHTitle: Codable, Hashable, Sendable {
    var english: String
    var japanese: String?
    /// 去掉了方括号里社团、作者这些的短标题。
    var pretty: String?
}

nonisolated struct NHImageInfo: Codable, Hashable, Sendable {
    var path: String
    var width: Int
    var height: Int
}

/// 作品里的一页。
nonisolated struct NHPageInfo: Codable, Hashable, Sendable {
    /// 第几页，从 1 开始。
    var number: Int
    var path: String
    var width: Int
    var height: Int
    var thumbnail: String
    var thumbnailWidth: Int
    var thumbnailHeight: Int

    /// 宽比高。接口给的尺寸不对劲时按 0.7 算。
    var aspect: CGFloat {
        guard width > 0, height > 0 else { return 0.7 }
        return CGFloat(width) / CGFloat(height)
    }
}

nonisolated struct NHTag: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    /// `parody`、`character`、`tag`、`artist`、`group`、`language`、`category`。
    var type: String
    var name: String
    var slug: String?
    var count: Int?
}

nonisolated struct NHUser: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var username: String
    var slug: String?
    var avatarUrl: String?
}

nonisolated struct NHComment: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var galleryId: Int?
    var poster: NHUser
    /// 秒。
    var postDate: Int
    var body: String

    var date: Date {
        Date(timeIntervalSince1970: TimeInterval(postDate))
    }
}

/// 一本作品的全部信息。
nonisolated struct NHGallery: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var mediaId: String
    var title: NHTitle
    var cover: NHImageInfo?
    var thumbnail: NHImageInfo?
    var scanlator: String?
    /// 上传时间，秒。
    var uploadDate: Int?
    var tags: [NHTag]
    var numPages: Int
    var numFavorites: Int?
    var pages: [NHPageInfo]
    /// 以下几项只有请求时用 `include` 要了才有。
    var comments: [NHComment]?
    var commentCount: Int?
    var related: [NHGallerySummary]?
    var isFavorited: Bool?

    var uploaded: Date? {
        uploadDate.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }

    /// 换成列表里那种样子：记历史、跳相关作品时用。
    var summary: NHGallerySummary {
        let thumb = thumbnail ?? cover
        return NHGallerySummary(
            id: id, mediaId: mediaId, englishTitle: title.english, japaneseTitle: title.japanese,
            thumbnail: thumb?.path ?? "", thumbnailWidth: thumb?.width ?? 0, thumbnailHeight: thumb?.height ?? 0,
            numPages: numPages, numFavorites: numFavorites, tagIds: tags.map(\.id)
        )
    }
}

/// 分页的列表。
nonisolated struct NHPage<Item: Codable & Sendable>: Codable, Sendable {
    var result: [Item]
    var numPages: Int
    var perPage: Int?
    var total: Int?

    init(result: [Item], numPages: Int = 1, perPage: Int? = nil, total: Int? = nil) {
        self.result = result
        self.numPages = numPages
        self.perPage = perPage
        self.total = total
    }
}

nonisolated struct NHRelated: Codable, Sendable {
    var result: [NHGallerySummary]
}

nonisolated struct NHFavoriteState: Codable, Sendable {
    var favorited: Bool
    var numFavorites: Int?
}

/// 登录和换新令牌的返回。
nonisolated struct NHTokens: Codable, Sendable {
    var accessToken: String
    var refreshToken: String?
}

/// 随机一本：只给编号。
nonisolated struct NHRandomResult: Codable, Sendable {
    var id: Int
}

/// 图片服务器。
nonisolated struct NHCDNConfig: Codable, Sendable {
    var imageServers: [String]
    var thumbServers: [String]
}

// MARK: - 排序

/// 搜索和标签页的排序。
nonisolated enum NHSort: String, CaseIterable, Codable, Hashable, Sendable {
    case date
    case popularToday = "popular-today"
    case popularWeek = "popular-week"
    case popularMonth = "popular-month"
    case popular

    var title: String {
        switch self {
        case .date: "最新"
        case .popularToday: "今日热门"
        case .popularWeek: "本周热门"
        case .popularMonth: "本月热门"
        case .popular: "全部时间热门"
        }
    }
}

/// 收藏夹的排序。
nonisolated enum NHFavoriteSort: String, CaseIterable, Hashable, Sendable {
    case favorited
    case newest
    case oldest
    case popular

    var title: String {
        switch self {
        case .favorited: "最近收藏"
        case .newest: "作品最新"
        case .oldest: "作品最早"
        case .popular: "最热门"
        }
    }
}

// MARK: - 标签的中文名

nonisolated enum NHTagNames {
    /// 标签类型的中文名，也是详情页里各组标签的先后。
    static let typeOrder = ["language", "category", "parody", "character", "artist", "group", "tag"]

    static func typeTitle(_ type: String) -> String {
        switch type {
        case "language": "语言"
        case "category": "分类"
        case "parody": "原作"
        case "character": "角色"
        case "artist": "作者"
        case "group": "社团"
        case "tag": "标签"
        default: type
        }
    }

    /// 语言的中文名；不认识的照原样。
    static func language(_ name: String) -> String {
        switch name.lowercased() {
        case "chinese": "中文"
        case "english": "英文"
        case "japanese": "日文"
        case "korean": "韩文"
        case "translated": "翻译"
        case "rewrite": "改写"
        case "textless", "speechless": "无文字"
        case "spanish": "西班牙文"
        case "french": "法文"
        case "german": "德文"
        case "russian": "俄文"
        case "thai": "泰文"
        case "vietnamese": "越南文"
        case "portuguese": "葡萄牙文"
        case "italian": "意大利文"
        default: name
        }
    }

    static func category(_ name: String) -> String {
        switch name.lowercased() {
        case "doujinshi": "同人志"
        case "manga": "漫画"
        case "artistcg", "artist cg": "画师 CG"
        case "gamecg", "game cg": "游戏 CG"
        case "western": "欧美"
        case "non-h": "非 H"
        case "imageset", "image set": "图集"
        case "cosplay": "Cosplay"
        case "asianporn", "asian porn": "亚洲"
        case "misc": "其他"
        default: name
        }
    }
}
