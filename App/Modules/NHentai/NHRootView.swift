import Observation
import SwiftUI

/// nhentai 界面的入口：和 EhPanda 一样四个标签页——首页、收藏、搜索、设置。浏览不用登录。
struct NHRootView: View {
    @Bindable private var session = NHSession.shared

    var body: some View {
        TabView(selection: $session.selectedTab) {
            Tab("首页", systemImage: "house.fill", value: NHTab.home) {
                NavigationStack(path: $session.homePath) {
                    NHHomeView()
                        .nhDestinations()
                }
            }
            Tab("收藏", systemImage: "heart.fill", value: NHTab.favorites) {
                NavigationStack(path: $session.favoritesPath) {
                    NHFavoritesView()
                        .nhDestinations()
                }
            }
            Tab("搜索", systemImage: "magnifyingglass", value: NHTab.search) {
                NavigationStack(path: $session.searchPath) {
                    NHSearchView()
                        .nhDestinations()
                }
            }
            Tab("设置", systemImage: "gearshape.fill", value: NHTab.settings) {
                NavigationStack(path: $session.settingsPath) {
                    NHSettingsView()
                        .nhDestinations()
                }
            }
        }
        .task {
            await NHServers.shared.load()
            await NHTagCatalog.shared.load()
            await NHTranslations.shared.updateIfNeeded()
        }
        .task(id: session.isSignedIn) {
            if session.isSignedIn, session.user == nil {
                await session.refreshProfile()
            }
        }
    }
}

extension View {
    /// 导航栈里各种页面的去处。加在每个标签页的根页面上。
    func nhDestinations() -> some View {
        navigationDestination(for: NHRoute.self) { route in
            switch route {
            case .list(let query):
                NHQueryListView(query: query)
            case .detail(let gallery):
                NHDetailView(gallery: gallery)
            case .galleryID(let id):
                NHDetailView(galleryID: id)
            case .reader(let target):
                NHReaderView(target: target)
            case .comments(let galleryID, let title):
                NHCommentsView(galleryID: galleryID, title: title)
            case .history:
                NHHistoryView()
            case .popular:
                NHPopularView()
            case .subscriptions:
                NHSubscriptionsView()
            }
        }
    }
}

// MARK: - 首页

/// 首页上面切换的两栏：最新上传的，和订阅的作者、社团的作品。
nonisolated enum NHHomeFeed: Hashable, Sendable {
    case latest
    case subscriptions
}

/// 首页的数据：热门和最新。放在这里而不是页面上，切到别的应用再回来不用重新取（热门一分钟只让取几次）。
@Observable
final class NHHomeModel {
    static let shared = NHHomeModel()

    var feed = NHHomeFeed.latest

    private(set) var popular: [NHGallerySummary] = []
    private(set) var popularError: String?
    let latest = NHPager<NHGallerySummary> { page in
        try await NHSession.shared.service.latest(page: page)
    }

    func loadPopular() async {
        do {
            popular = try await NHSession.shared.service.popular()
            popularError = nil
        } catch is CancellationError {
        } catch {
            popularError = error.localizedDescription
        }
    }

    func refresh() async {
        await loadPopular()
        await latest.reload()
    }

    #if DEBUG
    func enterProbeMode() {
        popular = []
        popularError = nil
        feed = .latest
    }
    #endif
}

/// 首页：顶上切换「最新」「订阅」。「最新」是上面一排热门、下面最新上传的，滑到底自动取下一页；
/// 「订阅」是订阅的作者、社团的作品合在一起（见 `NHSubscriptionFeedView`）。
struct NHHomeView: View {
    @Bindable private var model = NHHomeModel.shared
    @State private var isOpeningRandom = false
    @State private var randomError: String?

    var body: some View {
        Group {
            switch model.feed {
            case .latest:
                latestList
            case .subscriptions:
                NHSubscriptionFeedView()
            }
        }
        .navigationTitle("nhentai")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("首页内容", selection: $model.feed) {
                    Text("最新").tag(NHHomeFeed.latest)
                    Text("订阅").tag(NHHomeFeed.subscriptions)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
                .accessibilityIdentifier("nh.home.feed")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: NHRoute.history) {
                    Label("浏览历史", systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("nh.home.history")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    openRandom()
                } label: {
                    Label("随便看一本", systemImage: "dice")
                }
                .disabled(isOpeningRandom)
                .accessibilityIdentifier("nh.home.random")
            }
        }
        .alert("没有成功", isPresented: Binding(
            get: { randomError != nil },
            set: { if !$0 { randomError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(randomError ?? "")
        }
    }

    private var latestList: some View {
        NHGalleryList(pager: model.latest) {
            Section {
                popularStrip
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)

                HubSectionTitle("最新")
                    .padding(.top, 6)
                    .listRowSeparator(.hidden)
            }
        }
        .task {
            if model.popular.isEmpty {
                await model.loadPopular()
            }
            if !model.latest.hasLoaded {
                await model.latest.loadMore()
            }
        }
        .refreshable {
            await model.refresh()
        }
    }

    @ViewBuilder
    private var popularStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HubSectionTitle("热门")
                // 最右边一个箭头，点进热门页面。点的范围放大到一指宽。
                // 用按钮往导航栈里推，不用 NavigationLink：列表里带 NavigationLink 的一行，系统会在最右边再加一个箭头。
                Button {
                    NHSession.shared.homePath.append(.popular)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 36, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("查看全部热门"))
                .accessibilityIdentifier("nh.home.popularAll")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            if model.popular.isEmpty {
                Group {
                    if let message = model.popularError {
                        Button {
                            Task { await model.loadPopular() }
                        } label: {
                            Label(message, systemImage: "arrow.clockwise")
                                .font(.footnote)
                                .lineLimit(3)
                        }
                        .buttonStyle(.borderless)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(model.popular) { gallery in
                            NavigationLink(value: NHRoute.detail(gallery)) {
                                NHGalleryTile(gallery: gallery)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("nh.popular.\(gallery.id)")
                        }
                    }
                    // 给封面的阴影留出位置，不然会被横向滚动的边界裁掉。
                    .padding(.vertical, 8)
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func openRandom() {
        isOpeningRandom = true
        Task {
            do {
                let id = try await NHSession.shared.service.random()
                NHSession.shared.homePath.append(.galleryID(id))
            } catch is CancellationError {
            } catch {
                randomError = error.localizedDescription
            }
            isOpeningRandom = false
        }
    }
}

// MARK: - 搜索结果和标签页

/// 搜索结果，或者某个标签下的作品。右上角可以换排序。
///
/// 上面一排是现在的搜索条件：从详情页点标签进来时就是那一个标签。后面的「添加标签」可以再加标签
/// （包含或者排除），每个条件都能去掉，列表按全部条件一起搜。
struct NHQueryListView: View {
    @State private var conditions: [NHCondition]
    @State private var sort = NHSort.date
    @State private var pager: NHPager<NHGallerySummary>
    @State private var showsAddCondition = false

    init(query: NHQuery) {
        let initial: [NHCondition]
        switch query {
        case .search(let text):
            initial = [NHCondition(text: text)]
        case .tag(let tag):
            initial = [NHCondition(tag: tag, title: NHTagText.translated(tag) ?? tag.name)]
        }
        _conditions = State(initialValue: initial)
        _pager = State(initialValue: NHPager(fetch: Self.fetcher(initial, sort: .date)))
    }

    private static func fetcher(_ conditions: [NHCondition], sort: NHSort) -> @MainActor (Int) async throws -> NHPage<NHGallerySummary> {
        { page in
            let service = NHSession.shared.service
            // 只有一个标签时走标签的接口；加了别的条件就拼成搜索词，和网站的写法一样。
            if conditions.count == 1, let tag = conditions[0].tag, !conditions[0].negated {
                return try await service.tagged(tagID: tag.id, sort: sort, page: page)
            }
            let query = conditions.map(\.queryText).joined(separator: " ")
            return try await service.search(query, sort: sort, page: page)
        }
    }

    var body: some View {
        NHGalleryList(pager: pager, emptyText: "没有找到作品") {
            Section {
                conditionRow
                    .listRowSeparator(.hidden)
            }
        }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("排序", selection: $sort) {
                            ForEach(NHSort.allCases, id: \.self) { option in
                                Text(option.title).tag(option)
                            }
                        }
                    } label: {
                        Label("排序", systemImage: "arrow.up.arrow.down")
                    }
                    .accessibilityIdentifier("nh.list.sort")
                }
                if let tag = subscribableTag {
                    ToolbarItem(placement: .topBarTrailing) {
                        NHSubscribeButton(tag: tag)
                    }
                }
            }
            .task {
                if !pager.hasLoaded {
                    await pager.loadMore()
                }
            }
            .onChange(of: sort) { _, _ in
                reload()
            }
            .onChange(of: conditions) { _, _ in
                reload()
            }
            .refreshable {
                await pager.reload()
            }
            .sheet(isPresented: $showsAddCondition) {
                NHAddConditionSheet { condition in
                    if !conditions.contains(where: { $0.queryText == condition.queryText }) {
                        conditions.append(condition)
                    }
                }
            }
    }

    private func reload() {
        let fetch = Self.fetcher(conditions, sort: sort)
        Task {
            await pager.reload(fetch: fetch)
        }
    }

    // MARK: 条件那一排

    /// 列表最上面一行：现在的搜索条件，每个带 ×（只剩一个时不能去掉），最后是「添加标签」。条件多了自动换行。
    ///
    /// 以前是放在导航栏下面的一条（`safeAreaInset`），iOS 27 上那一条只剩灰底、里面的东西看不见，所以挪进列表里。
    private var conditionRow: some View {
        NHFlowLayout(spacing: 8) {
            ForEach(Array(conditions.enumerated()), id: \.element.id) { index, condition in
                HStack(spacing: 6) {
                    if condition.negated {
                        Text("排除")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.red)
                    }
                    Text(condition.title)
                        .lineLimit(1)
                    if conditions.count > 1 {
                        Button {
                            withAnimation {
                                conditions.removeAll { $0.id == condition.id }
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("去掉这个条件"))
                        .accessibilityIdentifier("nh.condition.remove.\(index)")
                    }
                }
                .font(.subheadline)
                .padding(.leading, 12)
                .padding(.trailing, conditions.count > 1 ? 8 : 12)
                .padding(.vertical, 7)
                .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                .accessibilityElement(children: .contain)
                // 读屏时整个条件读成一句，比如「排除 测试标签」；里面的 × 还是单独一个按钮。
                .accessibilityLabel(Text(condition.negated ? "排除 \(condition.title)" : condition.title))
                .accessibilityIdentifier("nh.condition.\(index)")
            }

            Button {
                showsAddCondition = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("添加标签")
                }
                .font(.subheadline)
                .foregroundStyle(.tint)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(TintShapeStyle().opacity(0.14), in: Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("添加标签"))
            .accessibilityIdentifier("nh.condition.add")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    /// 只按一个作者、社团看的时候，右上角可以订阅它。
    private var subscribableTag: NHTag? {
        guard conditions.count == 1, let tag = conditions[0].tag, !conditions[0].negated,
              NHSubscriptions.canSubscribe(tag) else { return nil }
        return tag
    }

    private var navigationTitle: String {
        if conditions.count == 1 {
            let condition = conditions[0]
            if let tag = condition.tag, !condition.negated {
                return "\(NHTagNames.typeTitle(tag.type))：\(NHTagText.plain(tag))"
            }
            return condition.title
        }
        return "\(conditions.count) 个条件"
    }
}

/// 一个搜索条件：一个标签（包含或者排除），或者一段直接写的搜索词。
nonisolated struct NHCondition: Hashable, Identifiable, Sendable {
    /// 写进搜索词里的样子，不带前面的减号，比如 `tag:"big breasts"`。
    var token: String
    /// 条件那一排上显示的字。
    var title: String
    /// 从详情页点进来的那个标签：只有它一个条件时走标签的接口。
    var tag: NHTag?
    var negated = false

    var id: String {
        queryText
    }

    /// 拼进搜索词里的样子。
    var queryText: String {
        negated ? "-" + token : token
    }

    /// `title` 由调用的地方给（中文译名或者原名）：查译名要在主线程上。
    init(tag: NHTag, title: String) {
        token = NHTagSuggestion(type: tag.type, name: tag.name).queryToken
        self.title = title
        self.tag = tag
    }

    init(text: String) {
        token = text
        title = text
    }

    init(suggestion: NHTagSuggestion, negated: Bool) {
        token = suggestion.queryToken
        title = suggestion.translation ?? suggestion.name
        self.negated = negated
    }
}

/// 「添加标签」：带联想的搜索框，选「包含」或者「排除」，点一个联想就加进条件。
/// 也可以不选联想，直接按搜索键，把打的字整个当成一个条件。
private struct NHAddConditionSheet: View {
    let onAdd: (NHCondition) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var negated = false
    @State private var suggestions: [NHTagSuggestion] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("方式", selection: $negated) {
                        Text("包含").tag(false)
                        Text("排除").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("nh.add.mode")
                } footer: {
                    Text("打英文或中文都会联想；不选联想直接按搜索键，打的字整个当成一个条件。")
                }

                Section {
                    ForEach(suggestions) { suggestion in
                        Button {
                            add(NHCondition(suggestion: suggestion, negated: negated))
                        } label: {
                            NHSuggestionRow(suggestion: suggestion)
                        }
                        .accessibilityIdentifier("nh.add.suggestion.\(suggestion.id)")
                    }
                }
            }
            .navigationTitle("添加标签")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "标签名，中文或英文")
            .onSubmit(of: .search) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                var condition = NHCondition(text: trimmed)
                condition.negated = negated
                add(condition)
            }
            .task(id: text) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                if let loaded = await NHSuggestions.load(for: text) {
                    suggestions = loaded
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func add(_ condition: NHCondition) {
        onAdd(condition)
        dismiss()
    }
}

// MARK: - 热门

/// 热门页面的数据：今日、本周、本月、全部时间各一个列表，切过去再切回来不用重新取。
@Observable
final class NHPopularModel {
    static let shared = NHPopularModel()

    static let ranges: [NHSort] = [.popularToday, .popularWeek, .popularMonth, .popular]

    var range = NHSort.popularToday
    @ObservationIgnored private var pagers: [NHSort: NHPager<NHGallerySummary>] = [:]

    /// 接口的搜索一定要有搜索词。「页数大于 0」等于不加限制，配上热门排序就是全站的热门。
    /// 每种排序最多给 20 页（500 本）。
    nonisolated static let everythingQuery = "pages:>0"

    func pager(for range: NHSort) -> NHPager<NHGallerySummary> {
        if let pager = pagers[range] {
            return pager
        }
        let pager = NHPager<NHGallerySummary> { page in
            try await NHSession.shared.service.search(Self.everythingQuery, sort: range, page: page)
        }
        pagers[range] = pager
        return pager
    }

    #if DEBUG
    func enterProbeMode() {
        range = .popularToday
        pagers = [:]
    }
    #endif
}

/// 热门页面：上面一排切换今日、本周、本月、全部时间，下面是带名次的列表，滑到底自动取下一页。
struct NHPopularView: View {
    @Bindable private var model = NHPopularModel.shared

    var body: some View {
        let pager = model.pager(for: model.range)
        NHGalleryList(pager: pager, emptyText: "没有热门作品", showsRank: true)
            .navigationTitle("热门")
            .navigationBarTitleDisplayMode(.inline)
            // 时间范围放在导航栏正中。以前放在导航栏下面的一条（safeAreaInset），iOS 27 上那一条里的东西看不见。
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("时间范围", selection: $model.range) {
                        ForEach(NHPopularModel.ranges, id: \.self) { range in
                            Text(Self.shortTitle(range)).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                    .accessibilityIdentifier("nh.popular.range")
                }
            }
            .task(id: model.range) {
                if !pager.hasLoaded {
                    await pager.loadMore()
                }
            }
            .refreshable {
                await pager.reload()
            }
    }

    private static func shortTitle(_ range: NHSort) -> String {
        switch range {
        case .popularToday: "今日"
        case .popularWeek: "本周"
        case .popularMonth: "本月"
        default: "全部"
        }
    }
}

// MARK: - 换行排列

/// 一个挨一个往右排、排不下就换行。每个按它自己想要的大小摆（太宽的才压到一行宽）。
///
/// 不用 Pixiv 那边的 `FlowLayout`：它摆的时候给子视图的高度是「不限」，带背景的按钮会被拉得很高。
struct NHFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: usedWidth, height: y + lineHeight), frames)
    }
}
