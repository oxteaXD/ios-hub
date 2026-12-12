import Observation
import SwiftUI

// 订阅作者、社团。nhentai 网站上没有订阅（接口里只有收藏和黑名单），所以订阅只记在本机，
// 首页切到「订阅」时，把订阅的每个作者、社团各自最新的作品取回来，按作品编号从新到旧合成一个列表。

/// 本机记着的订阅：作者和社团的标签，后订阅的排在前面。
@Observable
final class NHSubscriptions {
    static let shared = NHSubscriptions()

    private static let key = "hub.nhentai.subscriptions"
    /// 能订阅的标签种类。
    nonisolated static let types: Set<String> = ["artist", "group"]

    private(set) var tags: [NHTag] = []
    @ObservationIgnored private var store: UserDefaults? = .standard

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([NHTag].self, from: data) {
            tags = saved
        }
    }

    nonisolated static func canSubscribe(_ tag: NHTag) -> Bool {
        types.contains(tag.type)
    }

    func contains(_ tagID: Int) -> Bool {
        tags.contains { $0.id == tagID }
    }

    /// 订阅的标签编号，排好序：订阅变了没有，拿它比。
    var key: [Int] {
        tags.map(\.id).sorted()
    }

    func toggle(_ tag: NHTag) {
        if contains(tag.id) {
            remove(tag.id)
        } else if Self.canSubscribe(tag) {
            tags.insert(tag, at: 0)
            save()
        }
    }

    func remove(_ tagID: Int) {
        tags.removeAll { $0.id == tagID }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tags) {
            store?.set(data, forKey: Self.key)
        }
    }

    #if DEBUG
    /// 界面测试：从空的开始，只放在内存里。
    func enterProbeMode() {
        store = nil
        tags = []
    }
    #endif
}

extension NHTagNames {
    /// 菜单、按钮上用的「作者」「社团」。
    nonisolated static func subscriptionNoun(_ type: String) -> String {
        type == "group" ? "社团" : "作者"
    }
}

// MARK: - 合并几个作者的作品

/// 把订阅的几个标签下的作品按编号从新到旧合起来，一次给出一页。
///
/// 每个标签单独按上传时间一页一页地取，先放进各自的缓冲里。一个还有下一页的标签，没取到的作品一定比它
/// 缓冲里最旧的那一本还旧，所以只要一本作品不比「各个还有下一页的标签缓冲里最旧的那一本」里最新的那个旧，
/// 就可以放心排出去；排不出去了再给缓冲空了的标签取下一页。一本作品同时挂着两个订阅的标签时只出现一次。
final class NHSubscriptionMerger {
    private struct Source {
        let tag: NHTag
        /// 从新到旧。
        var buffer: [NHGallerySummary] = []
        var nextPage = 1
        /// 取过第一页才知道；没取过当作还有。
        var pageCount = 1

        var hasMorePages: Bool {
            nextPage <= pageCount
        }
    }

    /// 一页最多给多少本。
    static let pageSize = 25
    /// 同时去取几个标签。接口限流比较紧，不一下子全发出去。
    static let concurrency = 3

    let key: [Int]
    private var sources: [Source]
    private var emitted = Set<Int>()

    init(tags: [NHTag]) {
        key = tags.map(\.id).sorted()
        sources = tags.map { Source(tag: $0) }
    }

    /// 还没排出过任何作品：第一页没取成时重试可以接着用，已经取到的标签不用再取一遍。
    var hasEmitted: Bool {
        !emitted.isEmpty
    }

    var hasMore: Bool {
        sources.contains { !$0.buffer.isEmpty || $0.hasMorePages }
    }

    func next() async throws -> [NHGallerySummary] {
        var output: [NHGallerySummary] = []
        while output.count < Self.pageSize {
            let empty = sources.indices.filter { sources[$0].buffer.isEmpty && sources[$0].hasMorePages }
            if !empty.isEmpty {
                try await fill(empty)
            }
            guard sources.contains(where: { !$0.buffer.isEmpty }) else { break }

            // 还有下一页的标签里，缓冲最旧的那一本；比它新（或者就是它）的都能排出去。
            let threshold = sources.filter { $0.hasMorePages }.compactMap { $0.buffer.last?.id }.max() ?? Int.min
            while output.count < Self.pageSize {
                guard let index = sources.indices
                    .filter({ !sources[$0].buffer.isEmpty })
                    .max(by: { sources[$0].buffer[0].id < sources[$1].buffer[0].id }),
                    sources[index].buffer[0].id >= threshold
                else { break }
                let gallery = sources[index].buffer.removeFirst()
                if emitted.insert(gallery.id).inserted {
                    output.append(gallery)
                }
            }
        }
        return output
    }

    /// 给这几个标签各取下一页。有的没取成也先把取成的放进去，最后再报错，重试时只取没取成的。
    private func fill(_ indices: [Int]) async throws {
        var firstError: (any Error)?
        var start = 0
        while start < indices.count, firstError == nil {
            let batch = Array(indices[start..<min(start + Self.concurrency, indices.count)])
            start += Self.concurrency
            let tasks = batch.map { index in
                let tagID = sources[index].tag.id
                let page = sources[index].nextPage
                return (index, Task { @MainActor in
                    try await NHSession.shared.service.tagged(tagID: tagID, sort: .date, page: page)
                })
            }
            for (index, task) in tasks {
                do {
                    let result = try await task.value
                    let fresh = result.result.sorted { $0.id > $1.id }
                    sources[index].buffer = fresh
                    sources[index].pageCount = fresh.isEmpty ? sources[index].nextPage - 1 : max(result.numPages, sources[index].nextPage)
                    sources[index].nextPage += 1
                } catch {
                    firstError = firstError ?? error
                }
            }
        }
        if let firstError {
            throw firstError
        }
    }
}

/// 首页「订阅」那一栏的数据。放在这里，切回「最新」再切回来不用重新取。
@Observable
final class NHSubscriptionFeed {
    static let shared = NHSubscriptionFeed()

    @ObservationIgnored private var merger: NHSubscriptionMerger?
    /// 上次排列表时订阅的是哪些：订阅变了就从头排。
    private(set) var loadedKey: [Int]?

    let pager: NHPager<NHGallerySummary>

    private init() {
        pager = NHPager<NHGallerySummary> { page in
            try await NHSubscriptionFeed.shared.fetch(page: page)
        }
    }

    fileprivate func fetch(page: Int) async throws -> NHPage<NHGallerySummary> {
        let tags = NHSubscriptions.shared.tags
        let key = tags.map(\.id).sorted()
        if page == 1 {
            // 第一页没取成时重试：已经取到的标签留着，只补没取到的。
            let canResume = merger?.key == key && merger?.hasEmitted == false
            if !canResume {
                merger = NHSubscriptionMerger(tags: tags)
            }
            loadedKey = key
        }
        guard let merger else {
            return NHPage(result: [], numPages: page)
        }
        let items = try await merger.next()
        return NHPage(result: items, numPages: merger.hasMore ? page + 1 : page)
    }

    /// 从头排：订阅变了，或者下拉刷新。
    func reload() async {
        merger = nil
        await pager.reload()
    }

    #if DEBUG
    func enterProbeMode() {
        merger = nil
        loadedKey = nil
    }
    #endif
}

// MARK: - 页面

/// 首页的「订阅」：订阅的作者、社团的作品合在一起，从新到旧。最上面一行进订阅管理。
struct NHSubscriptionFeedView: View {
    private let feed = NHSubscriptionFeed.shared
    private let subscriptions = NHSubscriptions.shared

    var body: some View {
        if subscriptions.tags.isEmpty {
            ContentUnavailableView {
                Label("还没有订阅", systemImage: "bell")
            } description: {
                Text("在作品详情里长按作者或社团的标签，或者在作者的标签页右上角点铃铛，就能订阅。订阅的作者、社团的作品会按从新到旧出现在这里。")
            }
            .accessibilityIdentifier("nh.feed.empty")
        } else {
            NHGalleryList(pager: feed.pager, emptyText: "订阅的作者还没有作品") {
                Section {
                    NavigationLink(value: NHRoute.subscriptions) {
                        Label("订阅了 \(subscriptions.tags.count) 个作者、社团", systemImage: "bell.fill")
                            .font(.subheadline)
                    }
                    .accessibilityIdentifier("nh.feed.manage")
                }
            }
            .task(id: subscriptions.key) {
                let hasLoaded: Bool = feed.pager.hasLoaded
                if feed.loadedKey != subscriptions.key || !hasLoaded {
                    await feed.reload()
                }
            }
            .refreshable {
                await feed.reload()
            }
        }
    }
}

/// 订阅管理：订阅了哪些作者、社团。点进去是那个标签下的作品，往左滑取消订阅。
struct NHSubscriptionsView: View {
    private let subscriptions = NHSubscriptions.shared

    var body: some View {
        List {
            ForEach(subscriptions.tags) { tag in
                NavigationLink(value: NHRoute.list(.tag(tag))) {
                    HStack(spacing: 10) {
                        Text(NHTagNames.subscriptionNoun(tag.type))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, alignment: .leading)
                        Text(verbatim: NHTagText.plain(tag))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if let count = tag.count {
                            Text("\(count) 本")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("取消订阅", role: .destructive) {
                        withAnimation {
                            subscriptions.remove(tag.id)
                        }
                    }
                }
                .accessibilityIdentifier("nh.subscription.\(tag.id)")
            }
        }
        .listStyle(.plain)
        .overlay {
            if subscriptions.tags.isEmpty {
                ContentUnavailableView(
                    "还没有订阅",
                    systemImage: "bell",
                    description: Text("在作品详情里长按作者或社团的标签，或者在作者的标签页右上角点铃铛，就能订阅。")
                )
            }
        }
        .navigationTitle("订阅的作者")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 标签页右上角的铃铛：这个作者、社团订阅了没有，点一下切换。
struct NHSubscribeButton: View {
    let tag: NHTag
    private let subscriptions = NHSubscriptions.shared

    var body: some View {
        let subscribed = subscriptions.contains(tag.id)
        Button {
            subscriptions.toggle(tag)
        } label: {
            Label(subscribed ? "已订阅" : "订阅", systemImage: subscribed ? "bell.fill" : "bell")
        }
        .accessibilityIdentifier("nh.list.subscribe")
    }
}
