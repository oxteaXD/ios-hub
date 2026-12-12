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
            }
        }
    }
}

// MARK: - 首页

/// 首页的数据：热门和最新。放在这里而不是页面上，切到别的应用再回来不用重新取（热门一分钟只让取几次）。
@Observable
final class NHHomeModel {
    static let shared = NHHomeModel()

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
    }
    #endif
}

/// 首页：上面一排热门，下面是最新上传的，滑到底自动取下一页。
struct NHHomeView: View {
    private let model = NHHomeModel.shared
    @State private var isOpeningRandom = false
    @State private var randomError: String?

    var body: some View {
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
        .navigationTitle("nhentai")
        .toolbar {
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
        .alert("没有成功", isPresented: Binding(
            get: { randomError != nil },
            set: { if !$0 { randomError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(randomError ?? "")
        }
    }

    @ViewBuilder
    private var popularStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                HubSectionTitle("热门")
                NavigationLink(value: NHRoute.popular) {
                    HStack(spacing: 2) {
                        Text("查看全部")
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                    }
                    .font(.subheadline)
                    .fixedSize()
                }
                .buttonStyle(.borderless)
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
struct NHQueryListView: View {
    let query: NHQuery

    @State private var sort = NHSort.date
    @State private var pager: NHPager<NHGallerySummary>

    init(query: NHQuery) {
        self.query = query
        _pager = State(initialValue: NHPager(fetch: Self.fetcher(query, sort: .date)))
    }

    private static func fetcher(_ query: NHQuery, sort: NHSort) -> @MainActor (Int) async throws -> NHPage<NHGallerySummary> {
        { page in
            let service = NHSession.shared.service
            switch query {
            case .search(let text):
                return try await service.search(text, sort: sort, page: page)
            case .tag(let tag):
                return try await service.tagged(tagID: tag.id, sort: sort, page: page)
            }
        }
    }

    var body: some View {
        NHGalleryList(pager: pager, emptyText: "没有找到作品")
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
            }
            .task {
                if !pager.hasLoaded {
                    await pager.loadMore()
                }
            }
            .onChange(of: sort) { _, newSort in
                Task {
                    await pager.reload(fetch: Self.fetcher(query, sort: newSort))
                }
            }
            .refreshable {
                await pager.reload()
            }
    }

    private var navigationTitle: String {
        switch query {
        case .search(let text):
            text
        case .tag(let tag):
            "\(NHTagNames.typeTitle(tag.type))：\(NHTagText.plain(tag))"
        }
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
            .safeAreaInset(edge: .top) {
                Picker("时间范围", selection: $model.range) {
                    ForEach(NHPopularModel.ranges, id: \.self) { range in
                        Text(Self.shortTitle(range)).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
                .accessibilityIdentifier("nh.popular.range")
            }
            .navigationTitle("热门")
            .navigationBarTitleDisplayMode(.inline)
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
