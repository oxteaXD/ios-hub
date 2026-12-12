import Foundation
import Observation

/// 标签的中文译名。
///
/// 译名取自 EhPanda 用的同一份标签库（EhPanda-Team/ehpanda-tag-database 的简体中文那一份），
/// nhentai 的标签名和 E-Hentai 的基本一样。安装包里带着构建时的一份（`nhentai-tags.json`，由
/// `scripts/prepare.py` 生成），连不上 GitHub 也有翻译；能连上时每周联网更新一次，存在本机。
/// 作者、社团是人名，不翻译。
@Observable
final class NHTranslations {
    static let shared = NHTranslations()

    /// 标签类型 → 英文原名 → 中文译名。
    private(set) var tables: [String: [String: String]] = [:]

    /// nhentai 的标签类型对应标签库里的哪些命名空间，按先后取第一个有的。
    /// 和 `scripts/prepare.py` 里的 NHENTAI_NAMESPACES 一致，改的时候两边一起改。
    nonisolated static let namespaces: [String: [String]] = [
        "tag": ["female", "male", "mixed", "other", "location"],
        "parody": ["parody"],
        "character": ["character"],
        "language": ["language"],
        "category": ["reclass"],
    ]

    nonisolated static let databaseURL = URL(
        string: "https://github.com/EhPanda-Team/ehpanda-tag-database/releases/latest/download/zh-Hans.json"
    )!

    private static let updatedKey = "hub.nhentai.translationsUpdated"
    private static let updateInterval: TimeInterval = 7 * 24 * 3600

    @ObservationIgnored private var isUpdating = false
    @ObservationIgnored private var allowsUpdate = true

    private static var cacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "hub-nhentai", directoryHint: .isDirectory)
            .appending(path: "tag-translations.json")
    }

    private init() {
        // 先用本机更新过的，没有就用安装包里的。
        if let url = Self.cacheURL, let data = try? Data(contentsOf: url), let saved = Self.decode(data), !saved.isEmpty {
            tables = saved
        } else if let url = Bundle.main.url(forResource: "nhentai-tags", withExtension: "json"),
                  let data = try? Data(contentsOf: url), let bundled = Self.decode(data) {
            tables = bundled
        }
    }

    private nonisolated static func decode(_ data: Data) -> [String: [String: String]]? {
        try? JSONDecoder().decode([String: [String: String]].self, from: data)
    }

    var count: Int {
        tables.values.reduce(0) { $0 + $1.count }
    }

    /// 这个标签的中文译名。作者、社团，以及库里没有的，返回 nil。
    func translation(type: String, name: String) -> String? {
        guard type != "artist", type != "group" else { return nil }
        let key = name.lowercased()
        guard let text = tables[type]?[key], !text.isEmpty, text.lowercased() != key else { return nil }
        return text
    }

    func translation(for tag: NHTag) -> String? {
        translation(type: tag.type, name: tag.name)
    }

    /// 按中文找标签：译名里含着这几个字的，开头就对上的排在前面。
    func search(chinese text: String, limit: Int = 20) -> [NHTagSuggestion] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        var prefix: [NHTagSuggestion] = []
        var contains: [NHTagSuggestion] = []
        // 常用的类型排在前面。
        for type in ["tag", "parody", "character", "language", "category"] {
            for (name, translated) in tables[type] ?? [:] {
                guard let range = translated.range(of: query) else { continue }
                let item = NHTagSuggestion(type: type, name: name, translation: translated, count: nil)
                if range.lowerBound == translated.startIndex {
                    prefix.append(item)
                } else {
                    contains.append(item)
                }
            }
        }
        let byLength: (NHTagSuggestion, NHTagSuggestion) -> Bool = {
            ($0.translation?.count ?? 0, $0.name) < ($1.translation?.count ?? 0, $1.name)
        }
        return Array((prefix.sorted(by: byLength) + contains.sorted(by: byLength)).prefix(limit))
    }

    /// 距上次更新过了一周就联网更新一次。失败了不提示，下次进来再试。
    func updateIfNeeded() async {
        guard allowsUpdate, !isUpdating else { return }
        let last = UserDefaults.standard.object(forKey: Self.updatedKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > Self.updateInterval else { return }
        isUpdating = true
        defer { isUpdating = false }
        guard let fresh = await Self.download(), !fresh.isEmpty else { return }
        tables = fresh
        UserDefaults.standard.set(Date(), forKey: Self.updatedKey)
        if let url = Self.cacheURL, let data = try? JSONEncoder().encode(fresh) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 下载整份标签库（几 MB），只留要用的几个命名空间。解析放在后台做。
    private nonisolated static func download() async -> [String: [String: String]]? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: configuration)
        var request = URLRequest(url: databaseURL)
        request.setValue(NHAPI.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await Task.detached(priority: .utility) {
            extract(from: data)
        }.value
    }

    nonisolated static func extract(from data: Data) -> [String: [String: String]]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return nil }
        var namespaces: [String: [String: Any]] = [:]
        for item in list {
            if let name = item["namespace"] as? String, let entries = item["data"] as? [String: Any] {
                namespaces[name] = entries
            }
        }
        var result: [String: [String: String]] = [:]
        for (type, sources) in Self.namespaces {
            var table: [String: String] = [:]
            for source in sources {
                for (name, value) in namespaces[source] ?? [:] {
                    guard table[name] == nil,
                          let text = (value as? [String: Any])?["name"] as? String else { continue }
                    let cleaned = clean(text)
                    if !cleaned.isEmpty {
                        table[name] = cleaned
                    }
                }
            }
            result[type] = table
        }
        // 太少说明格式变了，不拿它换掉手头的。
        guard (result["tag"]?.count ?? 0) >= 100 else { return nil }
        return result
    }

    /// 译名里有时带着 Markdown 的小图标和链接，只留文字。
    nonisolated static func clean(_ text: String) -> String {
        var text = text.replacing(#/!\[[^\]]*\]\([^)]*\)/#, with: "")
        text = text.replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.output.1) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    #if DEBUG
    /// 界面测试用：换成一份假的小表，不联网更新。
    func enterProbeMode(tables: [String: [String: String]]) {
        self.tables = tables
        allowsUpdate = false
    }

    /// 安装包里带的那一份有多少条（自检用，只看数量）。
    static func bundledCounts() -> [String: Int] {
        guard let url = Bundle.main.url(forResource: "nhentai-tags", withExtension: "json"),
              let data = try? Data(contentsOf: url), let bundled = decode(data) else { return [:] }
        return bundled.mapValues(\.count)
    }
    #endif
}

/// 搜索框里联想出来的一个标签。
nonisolated struct NHTagSuggestion: Hashable, Identifiable, Sendable {
    var type: String
    var name: String
    var translation: String?
    /// 作品数。本机按中文找出来的没有。
    var count: Int?

    init(type: String, name: String, translation: String? = nil, count: Int? = nil) {
        self.type = type
        self.name = name
        self.translation = translation
        self.count = count
    }

    var id: String {
        "\(type):\(name)"
    }

    /// 写进搜索框的样子，和网站一样：`tag:"big breasts"`。
    var queryToken: String {
        name.contains(" ") ? "\(type):\"\(name)\"" : "\(type):\(name)"
    }
}
