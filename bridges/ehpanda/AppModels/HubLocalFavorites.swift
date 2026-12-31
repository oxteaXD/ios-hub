// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppModels 模块：只存在这台手机上的「本地收藏」。
// 往里存取的是详情页的爱心菜单（DetailFeature 的 HubFavoriteButton），列出来的是收藏页
// （FavoritesFeature 的 HubLocalFavoritesList），接进上游的地方由 patches/ehpanda/hub-local-favorites.patch 改出来。

public import Foundation
public import Observation

/// 本地收藏里的一个画廊。
///
/// 这是用户自己攒的数据，丢了没处找回，所以不直接存上游的 `Gallery`：上游哪天改了它的字段，
/// 以前存的就读不出来了。这里只挑列表要显示、打开画廊要用到的，自己定一份固定的格式。
public struct HubLocalFavorite: Codable, Equatable, Sendable {
    public struct Tag: Codable, Equatable, Sendable {
        public var namespace: String
        public var contents: [String]
    }

    public var gid: String
    public var token: String
    public var title: String
    public var jpnTitle: String?
    public var rating: Float
    public var tags: [Tag]
    public var category: String
    public var uploader: String?
    public var pageCount: Int
    public var postedDate: Date
    public var coverURL: URL?
    public var galleryURL: URL?
    public var addedDate: Date

    /// - Parameters:
    ///   - detail: 详情页解析出来的内容，比列表里带来的全（列表不一定有上传者、日文标题）。没加载出来时是空的。
    ///   - tags: 详情页上的全部标签；没有的话用列表里带来的。
    public init(gallery: Gallery, detail: GalleryDetail?, tags: [GalleryTag], addedDate: Date = .now) {
        let detail = detail.flatMap { $0.gid == gallery.gid ? $0 : nil }
        // 已下载的画廊，封面可能是手机里的文件，换个地方就打不开了，不能存。
        let coverURL = [detail?.coverURL, gallery.coverURL]
            .compactMap { $0 }
            .first { !$0.isFileURL }
        gid = gallery.gid
        token = gallery.token
        title = detail?.title ?? gallery.title
        jpnTitle = detail?.jpnTitle ?? gallery.jpnTitle
        rating = detail?.rating ?? gallery.rating
        self.tags = (tags.isEmpty ? gallery.tags : tags).map {
            Tag(namespace: $0.rawNamespace, contents: $0.contents.map(\.text))
        }
        category = (detail?.category ?? gallery.category).rawValue
        uploader = [detail?.uploader, gallery.uploader].compactMap { $0 }.first { !$0.isEmpty }
        pageCount = detail?.pageCount ?? gallery.pageCount
        postedDate = detail?.postedDate ?? gallery.postedDate
        self.coverURL = coverURL
        galleryURL = gallery.galleryURL
        self.addedDate = addedDate
    }

    public var gallery: Gallery {
        Gallery(
            gid: gid, token: token, title: title, jpnTitle: jpnTitle, rating: rating,
            tags: tags.map { tag in
                GalleryTag(rawNamespace: tag.namespace, contents: tag.contents.map {
                    GalleryTag.Content(rawNamespace: tag.namespace, text: $0, isVotedUp: false, isVotedDown: false)
                })
            },
            category: Category(rawValue: category) ?? .misc,
            uploader: uploader, pageCount: pageCount, postedDate: postedDate,
            coverURL: coverURL, galleryURL: galleryURL
        )
    }
}

/// 本地收藏：不用登录，不和网站的收藏夹同步，两边互不影响。
@MainActor
@Observable
public final class HubLocalFavorites {
    /// 收藏页里每个收藏夹有一个编号：-1 是全部，0 到 9 是网站的。本地收藏用 -2。
    public nonisolated static let folderIndex = -2
    public nonisolated static let folderName = "本地收藏"

    public static let shared = HubLocalFavorites(
        file: .applicationSupportDirectory.appending(path: "hub-ehpanda-local-favorites.json"),
        defaults: .standard
    )

    private var records: [HubLocalFavorite]
    /// 封面书签每画一格就要问一次，用集合查得快。
    private var gids: Set<String>

    /// 列表的排序。和网站的两种一样：画廊发布的时间、加进收藏的时间，都是新的在前。
    public var sortOrder: FavoritesSortOrder {
        didSet { defaults.set(sortOrder.rawValue, forKey: Self.sortOrderKey) }
    }

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let defaults: UserDefaults
    private nonisolated static let sortOrderKey = "hub.ehpanda.localFavorites.sortOrder"

    init(file: URL, defaults: UserDefaults) {
        self.file = file
        self.defaults = defaults
        let records = Self.load(file)
        self.records = records
        gids = Set(records.map(\.gid))
        sortOrder = (defaults.object(forKey: Self.sortOrderKey) as? Int)
            .flatMap(FavoritesSortOrder.init(rawValue:)) ?? .favoritedTime
    }

    public var isEmpty: Bool { records.isEmpty }

    public func contains(_ gid: String) -> Bool {
        gids.contains(gid)
    }

    /// 加进本地收藏。没能写进文件的话抛错，内存里也保持原样，免得看着收藏了、下次打开却没有。
    public func add(_ favorite: HubLocalFavorite) throws {
        try replace(with: [favorite] + records.filter { $0.gid != favorite.gid })
    }

    public func remove(_ gid: String) throws {
        guard contains(gid) else { return }
        try replace(with: records.filter { $0.gid != gid })
    }

    /// 按关键词挑出来、排好序的画廊。关键词是空的就是全部。
    public func galleries(matching keyword: String) -> [Gallery] {
        let terms = HubLocalSearchTerm.parse(keyword)
        let matched = records.filter { record in terms.allSatisfy { $0.accepts(record) } }
        let sorted = switch sortOrder {
        case .favoritedTime: matched.sorted { $0.addedDate > $1.addedDate }
        case .lastUpdateTime: matched.sorted { $0.postedDate > $1.postedDate }
        }
        return sorted.map(\.gallery)
    }

    private func replace(with records: [HubLocalFavorite]) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(Archive(favorites: records.map { Lossy(value: $0) }))
            .write(to: file, options: .atomic)
        self.records = records
        gids = Set(records.map(\.gid))
    }

    // MARK: 文件

    private nonisolated struct Archive: Codable {
        var version = 1
        var favorites: [Lossy]
    }

    /// 一条读坏了只丢这一条，不连累别的。
    private nonisolated struct Lossy: Codable {
        var value: HubLocalFavorite?

        init(value: HubLocalFavorite) {
            self.value = value
        }

        init(from decoder: any Decoder) throws {
            value = try? HubLocalFavorite(from: decoder)
        }

        func encode(to encoder: any Encoder) throws {
            try value?.encode(to: encoder)
        }
    }

    private static func load(_ file: URL) -> [HubLocalFavorite] {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [] }
        let archive = try? JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
        let records = archive?.favorites.compactMap(\.value) ?? []
        if archive == nil || records.count != archive?.favorites.count {
            // 有读不出来的：先把原来的文件留一份，下次保存才不会把它盖掉。
            let backup = file.appendingPathExtension("broken-\(Int(Date.now.timeIntervalSince1970))")
            try? FileManager.default.copyItem(at: file, to: backup)
        }
        return records
    }
}

/// 搜索框里的一个词。照着网站的写法认：`female:"big hat$"`、`uploader:某人`、前面加 `-` 是排除，
/// 联想填进来的就是这种格式。别的当普通文字，在标题、上传者和标签里找。
nonisolated struct HubLocalSearchTerm: Equatable {
    var isExcluded = false
    /// 标签的命名空间，或者 `uploader`；nil 表示哪里都找。
    var scope: String?
    var text = ""
    var isExact = false

    /// 按空格拆开，引号里的空格不拆。所有的词都要满足。
    static func parse(_ keyword: String) -> [HubLocalSearchTerm] {
        var pieces = [""]
        var isQuoted = false
        for character in keyword {
            switch character {
            case "\"", "“", "”":
                isQuoted.toggle()
            case _ where character.isWhitespace && !isQuoted:
                pieces.append("")
            default:
                pieces[pieces.count - 1].append(character)
            }
        }
        return pieces.compactMap(HubLocalSearchTerm.init(piece:))
    }

    init?(piece: String) {
        var piece = Substring(piece)
        if piece.count > 1, piece.hasPrefix("-") {
            isExcluded = true
            piece = piece.dropFirst()
        }
        if let colon = piece.firstIndex(of: ":"), let scope = Self.scope(named: piece[..<colon].lowercased()) {
            self.scope = scope
            piece = piece[piece.index(after: colon)...]
        }
        if piece.hasSuffix("$") {
            isExact = true
            piece = piece.dropLast()
        } else if piece.hasSuffix("*") {
            piece = piece.dropLast()
        }
        text = piece.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
    }

    private static func scope(named name: String) -> String? {
        if name == "uploader" || TagNamespace(rawValue: name) != nil { return name }
        return TagNamespace.abbreviations.first { $0.value == name }?.key
    }

    func accepts(_ record: HubLocalFavorite) -> Bool {
        matches(record) != isExcluded
    }

    private func matches(_ record: HubLocalFavorite) -> Bool {
        switch scope {
        case "uploader":
            return record.uploader.map(isFound(in:)) ?? false
        case let scope?:
            return record.tags.contains { tag in
                tag.namespace.lowercased() == scope && tag.contents.contains(where: isFound(in:))
            }
        case nil:
            return [record.title, record.jpnTitle, record.uploader].compactMap { $0 }.contains(where: isFound(in:))
                || record.tags.contains { $0.contents.contains(where: isFound(in:)) }
        }
    }

    private func isFound(in candidate: String) -> Bool {
        isExact
            ? candidate.compare(text, options: .caseInsensitive) == .orderedSame
            : candidate.range(of: text, options: .caseInsensitive) != nil
    }
}

#if DEBUG
extension HubLocalFavorites {
    /// 给界面测试用的自检：拿一份单独的文件走一遍加入、去掉、重新读、读坏的文件、排序和搜索。返回一句结论。
    public static func selfCheck() -> String {
        let folder = URL.temporaryDirectory.appending(path: "hub-local-favorites-selfcheck")
        let suite = "hub.ehpanda.localFavorites.selfcheck"
        guard let defaults = UserDefaults(suiteName: suite) else { return "没能建出测试用的存储=否" }
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: suite)
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        let file = folder.appending(path: "favorites.json")
        func reloaded() -> HubLocalFavorites { HubLocalFavorites(file: file, defaults: defaults) }
        func gids(_ keyword: String = "") -> [String] { reloaded().galleries(matching: keyword).map(\.gid) }

        do {
            let favorites = reloaded()
            // 甲：先收藏、发布得晚；乙：后收藏、发布得早。
            try favorites.add(sample(gid: "1", title: "Probe Alpha", tag: "big hat", posted: 200, added: 1))
            try favorites.add(sample(gid: "2", title: "Probe Beta", tag: "hat", posted: 100, added: 2))
            let isKept = gids() == ["2", "1"] && reloaded().contains("1")
            let original = reloaded().galleries(matching: "Alpha").first
            let isSame = original?.token == "token1" && original?.tags.first?.contents.first?.text == "big hat"
                && original?.uploader == "Probe Uploader" && original?.galleryURL != nil && original?.coverURL == nil
            favorites.sortOrder = .lastUpdateTime
            let isSorted = gids() == ["1", "2"]
            let isFound = gids("alpha") == ["1"] && gids("female:\"big hat$\"") == ["1"] && gids("f:hat$") == ["2"]
                && gids("hat") == ["1", "2"] && gids("probe -alpha") == ["2"] && gids("uploader:probe") == ["1", "2"]
                && gids("male:hat").isEmpty
            try favorites.remove("1")
            let isRemoved = gids() == ["2"] && !reloaded().contains("1")

            // 一条坏的不连累别的，原来的文件留了一份。
            let text = try String(contentsOf: file, encoding: .utf8)
            try text.replacing("\"favorites\":[", with: "\"favorites\":[{\"gid\":3},")
                .write(to: file, atomically: true, encoding: .utf8)
            let survivors = gids()
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            let isTolerant = survivors == ["2"] && files.count > 1

            return "重新读得出来=\(mark(isKept))，内容没丢=\(mark(isSame))，排序=\(mark(isSorted))，"
                + "搜索=\(mark(isFound))，去掉的没了=\(mark(isRemoved))，坏了一条不影响别的=\(mark(isTolerant))"
        } catch {
            return "存取出错=否（\(error)）"
        }
    }

    private static func sample(
        gid: String, title: String, tag: String, posted: TimeInterval, added: TimeInterval
    ) -> HubLocalFavorite {
        let tags = [GalleryTag(rawNamespace: "female", contents: [
            .init(rawNamespace: "female", text: tag, isVotedUp: false, isVotedDown: false)
        ])]
        let gallery = Gallery(
            gid: gid, token: "token\(gid)", title: title, rating: 4, tags: tags, category: .manga,
            uploader: "Probe Uploader", pageCount: 10, postedDate: Date(timeIntervalSince1970: posted),
            // 手机里的文件不该被存下来。
            coverURL: URL(filePath: "/tmp/cover.jpg"), galleryURL: URL(string: "https://example.com/g/\(gid)")
        )
        return HubLocalFavorite(
            gallery: gallery, detail: nil, tags: [], addedDate: Date(timeIntervalSince1970: added)
        )
    }

    private static func mark(_ flag: Bool) -> String { flag ? "是" : "否" }
}
#endif
