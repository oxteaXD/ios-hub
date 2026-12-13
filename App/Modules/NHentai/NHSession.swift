import Foundation
import Observation

// MARK: - 页面之间怎么走

/// 底部的四个标签页，和 EhPanda 一样：首页、收藏、搜索、设置。
nonisolated enum NHTab: Hashable, Sendable {
    case home
    case favorites
    case search
    case settings
}

/// 一个作品列表是哪一种。
nonisolated enum NHQuery: Hashable, Sendable {
    case search(String)
    case tag(NHTag)

    var title: String {
        switch self {
        case .search(let text): text
        case .tag(let tag): tag.name
        }
    }
}

/// 导航栈里能推入的页面。
nonisolated enum NHRoute: Hashable, Sendable {
    case list(NHQuery)
    case detail(NHGallerySummary)
    /// 只知道编号（随机一本）的作品。
    case galleryID(Int)
    case reader(NHReadingTarget)
    case comments(galleryID: Int, title: String)
    case history
    case popular
    /// 订阅了哪些作者、社团。
    case subscriptions
}

/// 打开阅读页时要知道的东西。各页的地址和尺寸在详情里就有了，阅读页不用再取。
nonisolated struct NHReadingTarget: Hashable, Sendable {
    var galleryID: Int
    var title: String
    var pages: [NHPageInfo]
    /// 从第几张开始，0 起。
    var startIndex: Int
}

/// 阅读页的翻页方式。
nonisolated enum NHReadingMode: String, CaseIterable, Hashable, Sendable {
    case vertical
    case horizontal

    var title: String {
        switch self {
        case .vertical: "上下滚动"
        case .horizontal: "从右往左翻页"
        }
    }
}

// MARK: - 登录状态和设置

/// nhentai 的登录状态、设置，以及各个标签页现在停在哪一页。整个应用只有一份。
@Observable
final class NHSession {
    static let shared = NHSession()

    private enum Keys {
        static let credential = "hub.nhentai.credential"
        static let readingMode = "hub.nhentai.readingMode"
        static let prefersJapaneseTitle = "hub.nhentai.prefersJapaneseTitle"
        static let recentSearches = "hub.nhentai.recentSearches"
    }

    private(set) var credential: NHCredential?
    /// 自己的资料。登录之后去取；取不到不影响别的功能。
    var user: NHUser?
    /// 给登录入口看的一句话，比如「登录已经失效」。
    var notice: String?

    var readingMode: NHReadingMode {
        didSet { store?.set(readingMode.rawValue, forKey: Keys.readingMode) }
    }

    /// 标题优先显示日文（有的话）。EhPanda 也有这一项。
    var prefersJapaneseTitle: Bool {
        didSet { store?.set(prefersJapaneseTitle, forKey: Keys.prefersJapaneseTitle) }
    }

    /// 最近搜过的词，最近的在前。
    private(set) var recentSearches: [String]

    // 各标签页的导航栈放在这里：切到别的应用再回来，页面会重建，栈还在。
    var selectedTab = NHTab.home
    var homePath: [NHRoute] = []
    var favoritesPath: [NHRoute] = []
    var searchPath: [NHRoute] = []
    var settingsPath: [NHRoute] = []

    @ObservationIgnored var service: any NHService = NHLiveService()
    #if DEBUG
    /// 界面测试正在用假数据：登录页不打开真的网页。
    @ObservationIgnored private(set) var isProbe = false
    #endif
    /// 设置保存到哪里。界面测试用假数据时是 nil：只放在内存里，不碰真的登录凭据。
    @ObservationIgnored private var store: UserDefaults? = .standard
    /// 正在换新令牌的那一次。几个请求同时失效时只换一次。
    @ObservationIgnored private var refreshTask: Task<Bool, Never>?

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Keys.credential) {
            credential = try? JSONDecoder().decode(NHCredential.self, from: data)
        }
        readingMode = NHReadingMode(rawValue: defaults.string(forKey: Keys.readingMode) ?? "") ?? .vertical
        prefersJapaneseTitle = defaults.bool(forKey: Keys.prefersJapaneseTitle)
        recentSearches = defaults.stringArray(forKey: Keys.recentSearches) ?? []
    }

    var isSignedIn: Bool {
        credential != nil
    }

    /// 列表和详情里显示的标题。
    func title(english: String, japanese: String?) -> String {
        if prefersJapaneseTitle, let japanese, !japanese.isEmpty {
            return japanese
        }
        return english.isEmpty ? (japanese ?? "") : english
    }

    /// 先拿这份凭据取一次自己的资料，取得到才算登录成功。
    func signIn(with newCredential: NHCredential) async throws {
        let profile = try await service.me(credential: .given(newCredential))
        credential = newCredential
        user = profile
        notice = nil
        saveCredential()
    }

    func refreshProfile() async {
        guard isSignedIn else { return }
        if let latest = try? await service.me(credential: .session) {
            user = latest
        }
    }

    func signOut() {
        credential = nil
        user = nil
        refreshTask = nil
        saveCredential()
        NHFavoritesModel.shared.reset()
        NHFavoriteMarks.shared.clear()
    }

    /// 服务器说登录凭据失效了。
    func sessionExpired() {
        guard isSignedIn else { return }
        signOut()
        notice = "登录已经失效，请重新登录"
    }

    /// 网页登录的令牌过期时，拿换新用的令牌换一对新的。换成了返回 true。
    func refreshTokens() async -> Bool {
        if let refreshTask {
            return await refreshTask.value
        }
        guard case .user(_, let refresh?) = credential, !refresh.isEmpty else { return false }
        let task = Task { () -> Bool in
            guard let tokens = try? await service.refresh(refresh) else { return false }
            credential = .user(access: tokens.accessToken, refresh: tokens.refreshToken ?? refresh)
            saveCredential()
            return true
        }
        refreshTask = task
        let result = await task.value
        refreshTask = nil
        return result
    }

    private func saveCredential() {
        guard let store else { return }
        if let credential, let data = try? JSONEncoder().encode(credential) {
            store.set(data, forKey: Keys.credential)
        } else {
            store.removeObject(forKey: Keys.credential)
        }
    }

    // MARK: 搜索记录

    func noteSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = recentSearches.filter { $0 != trimmed }
        list.insert(trimmed, at: 0)
        recentSearches = Array(list.prefix(30))
        store?.set(recentSearches, forKey: Keys.recentSearches)
    }

    func removeSearch(_ text: String) {
        recentSearches.removeAll { $0 == text }
        store?.set(recentSearches, forKey: Keys.recentSearches)
    }

    func clearSearches() {
        recentSearches = []
        store?.set(recentSearches, forKey: Keys.recentSearches)
    }

    #if DEBUG
    /// 界面测试用：接口换成假数据，状态只放在内存里，不读也不写保存着的登录凭据和设置。
    func enterProbeMode(service: any NHService) {
        store = nil
        isProbe = true
        self.service = service
        credential = nil
        user = nil
        notice = nil
        readingMode = .vertical
        prefersJapaneseTitle = false
        recentSearches = []
        selectedTab = .home
        homePath = []
        favoritesPath = []
        searchPath = []
        settingsPath = []
    }
    #endif
}

// MARK: - 语言和分类标签

/// 列表里的作品只带着标签的编号。语言、分类这两类标签一共没几个，进来时各取一次，
/// 列表里就能照 EhPanda 那样标出分类和语言，不用每本再取一次详情。
@Observable
final class NHTagCatalog {
    static let shared = NHTagCatalog()

    private(set) var tags: [Int: NHTag] = [:]
    @ObservationIgnored private var hasLoaded = false

    func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        for type in ["language", "category"] {
            if let list = try? await NHSession.shared.service.tags(type: type, perPage: 100) {
                for tag in list {
                    tags[tag.id] = tag
                }
            }
        }
    }

    /// 这本作品的分类（同人志、漫画……）。
    func category(of ids: [Int]?) -> NHTag? {
        ids?.lazy.compactMap { self.tags[$0] }.first { $0.type == "category" }
    }

    /// 这本作品的语言。「翻译」不算一种语言，排在最后才用。
    func language(of ids: [Int]?) -> NHTag? {
        let languages = ids?.compactMap { tags[$0] }.filter { $0.type == "language" } ?? []
        return languages.first { $0.name != "translated" } ?? languages.first
    }

    #if DEBUG
    func enterProbeMode() {
        tags = [:]
        hasLoaded = false
    }
    #endif
}

// MARK: - 浏览历史和阅读进度

/// 看过的一本作品，以及看到了哪里。
nonisolated struct NHHistoryEntry: Codable, Identifiable, Hashable, Sendable {
    var gallery: NHGallerySummary
    /// 看到第几张，0 起。还没开始看是 nil。
    var pageIndex: Int?
    var date: Date

    var id: Int {
        gallery.id
    }
}

/// 浏览历史。只存在本机，最近看的排在最前。
@Observable
final class NHHistory {
    static let shared = NHHistory()

    private static let key = "hub.nhentai.history"
    private static let limit = 300

    private(set) var entries: [NHHistoryEntry] = []

    @ObservationIgnored private var store: UserDefaults? = .standard

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([NHHistoryEntry].self, from: data) {
            entries = saved
        }
    }

    func entry(for id: Int) -> NHHistoryEntry? {
        entries.first { $0.id == id }
    }

    /// 打开了一本作品：挪到最前面。以前看到哪里保持不变。
    func visit(_ gallery: NHGallerySummary) {
        var item = entry(for: gallery.id) ?? NHHistoryEntry(gallery: gallery, date: Date())
        item.gallery = gallery
        item.date = Date()
        put(item)
    }

    /// 记下看到了第几张。没打开过详情页的作品不记。
    func saveProgress(galleryID: Int, pageIndex: Int) {
        guard var item = entry(for: galleryID) else { return }
        guard item.pageIndex != pageIndex else { return }
        item.pageIndex = pageIndex
        item.date = Date()
        put(item)
    }

    func remove(_ id: Int) {
        entries.removeAll { $0.id == id }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func put(_ entry: NHHistoryEntry) {
        var updated = entries.filter { $0.id != entry.id }
        updated.insert(entry, at: 0)
        if updated.count > Self.limit {
            updated.removeLast(updated.count - Self.limit)
        }
        entries = updated
        save()
    }

    private func save() {
        guard let store, let data = try? JSONEncoder().encode(entries) else { return }
        store.set(data, forKey: Self.key)
    }

    #if DEBUG
    func enterProbeMode() {
        store = nil
        entries = []
    }
    #endif
}
