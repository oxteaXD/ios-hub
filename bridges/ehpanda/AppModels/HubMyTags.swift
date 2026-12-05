// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppModels 模块，记的是 E-Hentai 账号里的「我的标签」：
// 哪些标签订阅了、哪些屏蔽了。这份名单存在站点上，网页、安卓端用的都是它；这里只是本机的一份副本。
// 真正去站点读写的那一层（HubMyTagsBackend 的实现）在 NetworkingFeature 里，由 AppFeature 的 HubBridge 装上。

import Foundation
public import Observation

/// 「我的标签」里的一条。
public struct HubUserTag: Codable, Hashable, Sendable, Identifiable {
    /// 站点给的编号（页面上的 `usertag_<编号>`），删除时要用。
    public var id: Int
    /// 规范化之后的名字，见 `HubTagName`。
    public var name: String
    public var isWatched: Bool
    public var isHidden: Bool
    /// 网页上给这个标签设的颜色，没设是空的。改订阅、屏蔽时原样带上，免得被抹掉。
    public var color: String
    public var weight: Int
    /// 在哪个标签组里。
    public var tagSet: Int

    public init(id: Int, name: String, isWatched: Bool, isHidden: Bool, color: String, weight: Int, tagSet: Int) {
        self.id = id
        self.name = name
        self.isWatched = isWatched
        self.isHidden = isHidden
        self.color = color
        self.weight = weight
        self.tagSet = tagSet
    }
}

/// 读一页「我的标签」得到的东西：这一组里的标签，以及账号里一共有哪些组。
public struct HubMyTagsPage: Sendable {
    public var tagSet: Int
    public var tags: [HubUserTag]
    public var tagSets: [Int]

    public init(tagSet: Int, tags: [HubUserTag], tagSets: [Int]) {
        self.tagSet = tagSet
        self.tags = tags
        self.tagSets = tagSets
    }
}

/// 站点明确拒绝时带回来的那句话（比如这一组标签满了），或者页面根本不是「我的标签」。
public struct HubMyTagsSiteError: Error, Sendable {
    public var message: String

    public init(message: String) {
        self.message = message
    }
}

/// 去站点读写「我的标签」的那一层。真的实现在 NetworkingFeature，调试构建里探针页换成假的。
/// 每个方法都返回改完之后站点给的那一整组，本机副本以它为准。
public protocol HubMyTagsBackend: Sendable {
    func fetch(tagSet: Int) async throws -> HubMyTagsPage
    func add(_ name: String, watch: Bool, hide: Bool, color: String, weight: Int, tagSet: Int) async throws -> HubMyTagsPage
    func remove(id: Int, tagSet: Int) async throws -> HubMyTagsPage
    /// 站点设置（EhPanda 的设置档）里「屏蔽的上传者」那一栏的名单，照站点上的顺序。
    func fetchExcludedUploaders() async throws -> [String]
    /// 把一个上传者加进或移出「屏蔽的上传者」，返回站点改完之后的整份名单。
    func changeExcludedUploader(_ name: String, excluded: Bool) async throws -> [String]
}

/// 一个标签现在的状态。站点上订阅和屏蔽是互斥的。
public enum HubTagMark: Sendable, Equatable {
    case none
    case watched
    case hidden
}

/// 标签名字的统一写法。详情页、列表页、「我的标签」页面各写各的，比较之前都先转成这一种：
/// 小写的「命名空间:标签」；临时标签（temp）没有命名空间，只有标签本身。
public enum HubTagName {
    public static func make(namespace: String?, text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var namespace = namespace?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if namespace.hasSuffix(":") { namespace.removeLast() }
        guard !namespace.isEmpty, namespace != "temp" else { return text }
        return "\(namespace):\(text)"
    }

    /// 把站点上写成「命名空间:标签」的一串转成统一写法。
    public static func normalized(_ title: String) -> String {
        guard let colon = title.firstIndex(of: ":") else {
            return make(namespace: nil, text: title)
        }
        return make(namespace: String(title[..<colon]), text: String(title[title.index(after: colon)...]))
    }

    /// 搜这个标签用的关键词：`female:"big breasts$"`，标签里没有空格时不加引号。
    public static func searchKeyword(for name: String) -> String {
        let namespace: Substring?
        let text: Substring
        if let colon = name.firstIndex(of: ":") {
            namespace = name[..<colon]
            text = name[name.index(after: colon)...]
        } else {
            namespace = nil
            text = name[...]
        }
        let exact = text.contains(" ") ? "\"\(text)$\"" : "\(text)$"
        return namespace.map { "\($0):\(exact)" } ?? exact
    }
}

/// 站点设置里「屏蔽的上传者」那一栏：每行一个用户名，最多 1000 个。站点比较用户名不分大小写。
///
/// 站点设置只能整张表一起交，所以改名单是「读出那一栏的文字 → 加上或去掉一个名字 → 写回去」，
/// 这里只管中间那一步，读和交在 NetworkingFeature 的 HubMyTagsLiveBackend 里。
public enum HubExcludedUploaders {
    /// 站点允许的上限。
    public static let limit = 1000

    /// 比较用的写法：去掉首尾空白、转小写。
    public static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 把那一栏的文字拆成名单：去掉空行和每行首尾的空白，同一个名字（不分大小写）只留第一次出现的。
    public static func names(in text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let name = line.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, seen.insert(key(name)).inserted else { continue }
            result.append(name)
        }
        return result
    }

    /// 加上或去掉一个名字之后，那一栏应该写成的文字。要加的已经在里面，原样返回；满了还要加，返回 nil。
    public static func text(_ current: String, changing name: String, excluded: Bool) -> String? {
        var list = names(in: current)
        let target = key(name)
        if excluded {
            if !list.contains(where: { key($0) == target }) {
                guard list.count < limit else { return nil }
                list.append(name.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        } else {
            list.removeAll { key($0) == target }
        }
        return list.joined(separator: "\n")
    }
}

/// 存本机副本用的键。屏蔽名单的快照（`HubHiddenTags`）在后台线程上也要从这里读，所以放在类外面。
let hubMyTagsDefaultsKey = "hub.ehpanda.myTags"
/// 屏蔽的上传者存在另一个键里（字符串数组），规则是「标签的键 + .uploaders」。
let hubExcludedUploadersDefaultsKey = hubMyTagsDefaultsKey + ".uploaders"

/// 账号里的「我的标签」，本机副本。
///
/// 读：详情页给标签画铃铛、变灰；「关注」里的订阅列表页。
/// 改：长按标签的「订阅」「屏蔽」，列表页里左滑取消。改的时候去站点改，改完以站点返回的页面为准。
/// 站点上没有「把订阅改成屏蔽」这种一步的改法，所以在两者之间切换是先删掉、再加回来，颜色和权重照旧带上。
///
/// 在网页或别的设备上改的，要等下一次从站点刷新（打开 EhPanda、进详情页、打开列表页，离上次超过十分钟）才会同步过来。
///
/// 屏蔽的上传者也记在这里，但它在站点上不属于「我的标签」，而是站点设置（EhPanda 的设置档）里的「屏蔽的上传者」，
/// 和 EhPanda 设置页里那个名单是同一份。刷新时两样一起读。
@MainActor
@Observable
public final class HubMyTags {
    public static let shared = HubMyTags(defaults: .standard, key: hubMyTagsDefaultsKey, publishesHiddenSnapshot: true)

    /// 去站点读写的那一层。没装上的时候只读本机副本，什么都不改。
    @ObservationIgnored public var backend: (any HubMyTagsBackend)?

    #if DEBUG
    /// 探针页打开它：没登录也显示订阅、屏蔽的菜单项。探针页不设假的登录 cookie，免得影响别的测试。
    @ObservationIgnored public var showsMenuWithoutLogin = false
    #else
    public var showsMenuWithoutLogin: Bool { false }
    #endif

    private var tagsByName: [String: HubUserTag]
    /// 站点设置里「屏蔽的上传者」，照站点上的顺序。
    private var uploaders: [String]
    /// 正在改的标签（名字）。界面上让它们变淡，改完再恢复。
    public private(set) var pending: Set<String> = []
    /// 正在改的上传者（比较用的写法，见 `HubExcludedUploaders.key`）。
    public private(set) var pendingUploaders: Set<String> = []
    /// 最近一次从站点刷新有没有失败（列表页上显示）。
    public private(set) var refreshFailed = false
    public private(set) var isRefreshing = false

    @ObservationIgnored private var knownTagSets: [Int] = [1]
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    private let defaults: UserDefaults
    private let key: String
    private let uploadersKey: String
    /// 只有共用的那一份去更新屏蔽名单快照；自检用的单独存储不能动它。
    private let publishesHiddenSnapshot: Bool

    init(defaults: UserDefaults, key: String, publishesHiddenSnapshot: Bool) {
        self.defaults = defaults
        self.key = key
        self.uploadersKey = key + ".uploaders"
        self.publishesHiddenSnapshot = publishesHiddenSnapshot
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([HubUserTag].self, from: $0) } ?? []
        tagsByName = Dictionary(saved.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
        uploaders = defaults.stringArray(forKey: key + ".uploaders") ?? []
    }

    public func mark(of name: String) -> HubTagMark {
        guard let tag = tagsByName[name] else { return .none }
        if tag.isWatched { return .watched }
        if tag.isHidden { return .hidden }
        return .none
    }

    public func isPending(_ name: String) -> Bool {
        pending.contains(name)
    }

    public var watchedTags: [HubUserTag] {
        tagsByName.values.filter(\.isWatched).sorted { $0.name < $1.name }
    }

    public var hiddenTags: [HubUserTag] {
        tagsByName.values.filter { $0.isHidden && !$0.isWatched }.sorted { $0.name < $1.name }
    }

    /// 屏蔽的上传者，按名字排（不分大小写）。
    public var excludedUploaders: [String] {
        uploaders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func isUploaderExcluded(_ name: String) -> Bool {
        let target = HubExcludedUploaders.key(name)
        return !target.isEmpty && uploaders.contains { HubExcludedUploaders.key($0) == target }
    }

    public func isUploaderPending(_ name: String) -> Bool {
        pendingUploaders.contains(HubExcludedUploaders.key(name))
    }

    /// 把一个上传者加进或移出站点设置里的「屏蔽的上传者」。
    ///
    /// 没改成时返回原因，由发起修改的那个界面自己弹提示框；改成了，或者本来就是这样，返回 nil。
    @discardableResult
    public func setUploader(_ name: String, excluded: Bool) async -> String? {
        let target = HubExcludedUploaders.key(name)
        guard let backend, !target.isEmpty, !pendingUploaders.contains(target),
              isUploaderExcluded(name) != excluded
        else { return nil }
        pendingUploaders.insert(target)
        defer { pendingUploaders.remove(target) }
        var failure: String?
        do {
            uploaders = try await backend.changeExcludedUploader(name, excluded: excluded)
            if isUploaderExcluded(name) != excluded {
                failure = "站点没有照改，可以到设置里的「屏蔽的上传者」看一下"
            }
        } catch let error as HubMyTagsSiteError {
            failure = error.message
        } catch {
            failure = "没能连上站点，请稍后再试"
        }
        save()
        return failure
    }

    /// 把一个标签改成订阅、屏蔽，或者都不是。
    ///
    /// 没改成时返回原因，由发起修改的那个界面自己弹提示框（别的页面不跟着弹）；改成了，或者本来就是这样，返回 nil。
    @discardableResult
    public func set(_ name: String, to target: HubTagMark) async -> String? {
        guard let backend, !pending.contains(name), mark(of: name) != target else { return nil }
        pending.insert(name)
        defer { pending.remove(name) }
        var failure: String?
        do {
            let existing = tagsByName[name]
            if let existing {
                let page = try await backend.remove(id: existing.id, tagSet: existing.tagSet)
                apply(page)
            }
            // 取消订阅、屏蔽时，网页上设过颜色的标签留一条不订阅也不屏蔽的，颜色不丢。
            let keepsColoredEntry = target == .none && !(existing?.color.isEmpty ?? true)
            if target != .none || keepsColoredEntry {
                let page = try await backend.add(
                    name,
                    watch: target == .watched,
                    hide: target == .hidden,
                    color: existing?.color ?? "",
                    weight: existing?.weight ?? 10,
                    tagSet: existing?.tagSet ?? knownTagSets.first ?? 1
                )
                apply(page)
            }
            if mark(of: name) != target {
                failure = "站点没有照改，可能这一组标签已经满了"
            }
        } catch let error as HubMyTagsSiteError {
            failure = error.message
        } catch {
            failure = "没能连上站点，请稍后再试"
        }
        save()
        return failure
    }

    /// 从站点重新读一遍。离上次不到十分钟就不读，`force` 时照读；同一时间只读一份。
    public func refresh(force: Bool = false) async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        guard let backend else { return }
        if !force, let lastRefresh, Date.now.timeIntervalSince(lastRefresh) < 600 { return }
        let task = Task { await self.load(from: backend) }
        refreshTask = task
        isRefreshing = true
        await task.value
        refreshTask = nil
        isRefreshing = false
    }

    private func load(from backend: any HubMyTagsBackend) async {
        var failed = false
        do {
            let first = try await backend.fetch(tagSet: 1)
            var pages = [first]
            for tagSet in first.tagSets where tagSet != first.tagSet {
                pages.append(try await backend.fetch(tagSet: tagSet))
            }
            var fresh: [String: HubUserTag] = [:]
            for tag in pages.flatMap(\.tags) {
                fresh[tag.name] = tag
            }
            tagsByName = fresh
            knownTagSets = first.tagSets.isEmpty ? [first.tagSet] : first.tagSets
            lastRefresh = .now
        } catch {
            failed = true
        }
        // 屏蔽的上传者在站点设置里，另外读一次。读不到不影响上面的标签，列表页下拉会再试。
        do {
            uploaders = try await backend.fetchExcludedUploaders()
        } catch {
            failed = true
        }
        refreshFailed = failed
        save()
    }

    /// 用站点返回的一整组替换本机副本里的这一组。
    private func apply(_ page: HubMyTagsPage) {
        tagsByName = tagsByName.filter { $0.value.tagSet != page.tagSet }
        for tag in page.tags {
            tagsByName[tag.name] = tag
        }
        if !page.tagSets.isEmpty {
            knownTagSets = page.tagSets
        }
    }

    /// 全部忘掉。登录、退出登录时用：换了账号，上一个账号的标签不能留着。
    public func removeAll() {
        lastRefresh = nil
        guard !tagsByName.isEmpty || !uploaders.isEmpty else { return }
        tagsByName.removeAll()
        uploaders.removeAll()
        save()
    }

    private func save() {
        if publishesHiddenSnapshot {
            HubHiddenTags.replace(with: tagsByName.values)
            HubHiddenTags.replace(uploaders: uploaders)
        }
        if tagsByName.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(Array(tagsByName.values)) {
            defaults.set(data, forKey: key)
        }
        if uploaders.isEmpty {
            defaults.removeObject(forKey: uploadersKey)
        } else {
            defaults.set(uploaders, forKey: uploadersKey)
        }
    }
}

/// 屏蔽了的标签名字和上传者，给排行榜、热门这些列表筛选用。
/// 筛选在后台线程上做，碰不到主线程上的 `HubMyTags`，所以单独留一份加了锁的快照。
/// 第一次用的时候直接从存储里读，不用等 `HubMyTags` 先建出来。
public enum HubHiddenTags {
    private static let storage = Storage()

    /// 标签和上传者一个都没屏蔽。
    public static var isEmpty: Bool {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.names.isEmpty && storage.uploaders.isEmpty
    }

    /// 这个上传者是不是屏蔽了（不分大小写）。
    public static func containsUploader(_ name: String?) -> Bool {
        guard let name else { return false }
        let target = HubExcludedUploaders.key(name)
        guard !target.isEmpty else { return false }
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.uploaders.contains(target)
    }

    static func replace(uploaders: some Sequence<String>) {
        let keys = Set(uploaders.map(HubExcludedUploaders.key))
        storage.lock.lock()
        storage.uploaders = keys
        storage.lock.unlock()
    }

    static func uploaderKeys() -> Set<String> {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.uploaders
    }

    /// 这些名字（统一写法）里有没有屏蔽了的。
    public static func contains(anyOf names: some Sequence<String>) -> Bool {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        guard !storage.names.isEmpty else { return false }
        return names.contains { storage.names.contains($0) }
    }

    static func replace(with tags: some Sequence<HubUserTag>) {
        replace(names: Set(tags.filter(\.isHidden).map(\.name)))
    }

    static func replace(names: Set<String>) {
        storage.lock.lock()
        storage.names = names
        storage.lock.unlock()
    }

    static func names() -> Set<String> {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.names
    }

    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var names: Set<String>
        /// 屏蔽的上传者，比较用的写法（见 `HubExcludedUploaders.key`）。
        var uploaders: Set<String>

        init() {
            let saved = UserDefaults.standard.data(forKey: hubMyTagsDefaultsKey)
                .flatMap { try? JSONDecoder().decode([HubUserTag].self, from: $0) } ?? []
            names = Set(saved.filter(\.isHidden).map(\.name))
            let savedUploaders = UserDefaults.standard.stringArray(forKey: hubExcludedUploadersDefaultsKey) ?? []
            uploaders = Set(savedUploaders.map(HubExcludedUploaders.key))
        }
    }
}

/// 账号换了（登录、退出登录）：上一个账号记下的收藏和「我的标签」都不能留着。从哪个线程调用都可以。
public enum HubAccountScope {
    public static func forgetAll() {
        Task { @MainActor in
            HubFavorites.shared.removeAll()
            HubMyTags.shared.removeAll()
        }
    }
}
