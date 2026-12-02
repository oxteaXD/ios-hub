// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppModels 模块，只在调试构建里有内容：
// 「我的标签」的假站点，以及改动、存盘、筛选这几件事的自检。界面测试的测试页（DetailFeature 的
// HubMyTagsProbeView）接的就是这个假站点；真站点要登录，测试到不了。

#if DEBUG
import Foundation

/// 记在内存里的假站点，照真站点的规矩办事：同一个标签只留一条；订阅和屏蔽互斥；一组满了就拒绝；改完返回整组。
public final class HubFakeMyTagsSite: HubMyTagsBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var tags: [HubUserTag]
    private var nextID = 100
    private let capacity: Int
    private let delay: Duration

    /// - Parameters:
    ///   - tags: 站点上原有的标签。
    ///   - capacity: 一组最多放几个，加满了就拒绝。
    ///   - delay: 每个请求先等这么久，界面测试才看得到「改的时候变淡」。
    public init(tags: [HubUserTag] = [], capacity: Int = 1000, delay: Duration = .zero) {
        self.tags = tags
        self.capacity = capacity
        self.delay = delay
    }

    /// 站点上现在的全部标签。
    public var snapshot: [HubUserTag] {
        lock.withLock { tags }
    }

    public func fetch(tagSet: Int) async throws -> HubMyTagsPage {
        try await pause()
        return page(tagSet)
    }

    public func add(_ name: String, watch: Bool, hide: Bool, color: String, weight: Int, tagSet: Int) async throws -> HubMyTagsPage {
        try await pause()
        try lock.withLock {
            tags.removeAll { $0.name == name }
            guard tags.filter({ $0.tagSet == tagSet }).count < capacity else {
                throw HubMyTagsSiteError(message: "这一组标签已经满了，先在网页上删掉一些再试")
            }
            tags.append(HubUserTag(
                id: nextID, name: name, isWatched: watch, isHidden: hide && !watch,
                color: color, weight: weight, tagSet: tagSet
            ))
            nextID += 1
        }
        return page(tagSet)
    }

    public func remove(id: Int, tagSet: Int) async throws -> HubMyTagsPage {
        try await pause()
        lock.withLock { tags.removeAll { $0.id == id } }
        return page(tagSet)
    }

    private func page(_ tagSet: Int) -> HubMyTagsPage {
        lock.withLock {
            HubMyTagsPage(tagSet: tagSet, tags: tags.filter { $0.tagSet == tagSet }, tagSets: [1])
        }
    }

    private func pause() async throws {
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
    }
}

extension HubMyTags {
    /// 改动、存盘、筛选的自检：拿一份单独的存储和假站点走一遍，每一步之后看状态对不对。返回一句结论。
    public static func logicSelfCheck() async -> String {
        let suite = "hub.ehpanda.myTags.selfcheck"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return "改动：没能建出测试用的存储"
        }
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let colored = "female:hub colored"
        let plain = "artist:hub plain"
        let site = HubFakeMyTagsSite(tags: [
            HubUserTag(id: 1, name: colored, isWatched: false, isHidden: true, color: "#123456", weight: 7, tagSet: 1)
        ])
        let store = HubMyTags(defaults: defaults, key: "tags", publishesHiddenSnapshot: false)
        store.backend = site
        await store.refresh(force: true)
        let loaded = store.mark(of: colored) == .hidden

        // 屏蔽改成订阅：站点上是先删再加，颜色和权重要带过去。
        let switchFailure = await store.set(colored, to: .watched)
        let switchedEntry = site.snapshot.first(where: { $0.name == colored })
        let switched = switchFailure == nil && store.mark(of: colored) == .watched
            && switchedEntry?.color == "#123456" && switchedEntry?.weight == 7

        await store.set(plain, to: .hidden)
        let hidden = store.mark(of: plain) == .hidden

        let reloaded = HubMyTags(defaults: defaults, key: "tags", publishesHiddenSnapshot: false)
        let persisted = reloaded.mark(of: colored) == .watched && reloaded.mark(of: plain) == .hidden

        // 取消：设过颜色的留一条不订阅也不屏蔽的，没设过颜色的整条删掉。
        await store.set(colored, to: .none)
        await store.set(plain, to: .none)
        let keptColor = store.mark(of: colored) == .none && site.snapshot.contains {
            $0.name == colored && $0.color == "#123456" && !$0.isWatched && !$0.isHidden
        }
        let removedPlain = store.mark(of: plain) == .none && !site.snapshot.contains { $0.name == plain }

        // 站点拒绝（这一组满了）：返回原因，状态不变。
        let fullSite = HubFakeMyTagsSite(
            tags: [HubUserTag(id: 1, name: "other:hub filler", isWatched: true, isHidden: false, color: "", weight: 10, tagSet: 1)],
            capacity: 1
        )
        let fullStore = HubMyTags(defaults: defaults, key: "full", publishesHiddenSnapshot: false)
        fullStore.backend = fullSite
        await fullStore.refresh(force: true)
        let refusal = await fullStore.set("female:hub refused", to: .watched)
        let refused = refusal != nil && fullStore.mark(of: "female:hub refused") == .none

        return "改动：读到站点上的=\(yesNo(loaded))，屏蔽改订阅保住了颜色和权重=\(yesNo(switched))，屏蔽了=\(yesNo(hidden))，"
            + "存盘之后重新读得出来=\(yesNo(persisted))，取消后设过颜色的留着=\(yesNo(keptColor))，"
            + "没设过颜色的删掉了=\(yesNo(removedPlain))，满了会说原因=\(yesNo(refused))；\(hiddenFilterSelfCheck())"
    }

    /// 排行榜、热门的筛选：列表上看得到屏蔽标签的去掉，只在元数据的完整标签里有的也去掉，干净的留着。
    private static func hiddenFilterSelfCheck() -> String {
        let hiddenName = "female:hub hidden probe"
        let saved = HubHiddenTags.names()
        HubHiddenTags.replace(names: [hiddenName])
        defer { HubHiddenTags.replace(names: saved) }

        func tag(_ namespace: String, _ text: String) -> GalleryTag {
            GalleryTag(rawNamespace: namespace, contents: [
                GalleryTag.Content(rawNamespace: namespace, text: text, isVotedUp: false, isVotedDown: false)
            ])
        }
        func gallery(_ gid: String, _ tags: [GalleryTag]) -> Gallery {
            Gallery(
                gid: gid, token: "", title: gid, rating: 0, tags: tags, category: .doujinshi,
                uploader: "", pageCount: 1, postedDate: Date(timeIntervalSince1970: 0),
                coverURL: nil, galleryURL: nil
            )
        }
        // 甲：列表上就看得到屏蔽的标签（大小写和名单里不一样）；乙：干净的；丙：列表上看不到，元数据里有。
        let visible = gallery("9100101", [tag("female", "Hub Hidden Probe")])
        let clean = gallery("9100102", [tag("female", "hub other")])
        let onlyInMetadata = gallery("9100103", [])
        HubGalleryTagIndex.record(gallery("9100103", [tag("female", "hub hidden probe")]))
        let kept = [visible, clean, onlyInMetadata].hubRemovingMyTagsHidden().map(\.gid)
        return "筛选：只剩干净的那个=\(yesNo(kept == ["9100102"]))"
    }

    private static func yesNo(_ flag: Bool) -> String {
        flag ? "是" : "否"
    }
}
#endif
