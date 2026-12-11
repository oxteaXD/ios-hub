import Observation
import SwiftUI

/// 收藏夹的数据。放在这里而不是页面上：切到别的应用再回来不用重新取，详情页里改了收藏也能通知它重新取。
@Observable
final class NHFavoritesModel {
    static let shared = NHFavoritesModel()

    var sort = NHFavoriteSort.favorited
    /// 在收藏里找的词；空的就是全部。
    private(set) var query = ""
    /// 详情页里加了或者去掉了收藏，下次露面时从头取。
    var needsReload = false
    private(set) var pager: NHPager<NHGallerySummary>

    private init() {
        pager = NHPager(fetch: Self.fetcher(sort: .favorited, query: ""))
    }

    private static func fetcher(sort: NHFavoriteSort, query: String) -> @MainActor (Int) async throws -> NHPage<NHGallerySummary> {
        { page in
            try await NHSession.shared.service.favorites(query: query, sort: sort, page: page)
        }
    }

    func reload(query newQuery: String? = nil) async {
        if let newQuery {
            query = newQuery
        }
        needsReload = false
        await pager.reload(fetch: Self.fetcher(sort: sort, query: query))
    }

    /// 退出登录时清掉，免得换了账号还看到上一个的收藏。
    func reset() {
        sort = .favorited
        query = ""
        needsReload = false
        pager = NHPager(fetch: Self.fetcher(sort: .favorited, query: ""))
    }
}

/// 收藏夹。没登录时说明一句，给一个去登录的按钮。
struct NHFavoritesView: View {
    @Bindable private var model = NHFavoritesModel.shared
    private let session = NHSession.shared
    @State private var searchText = ""
    @State private var showsLogin = false

    var body: some View {
        Group {
            if session.isSignedIn {
                NHGalleryList(pager: model.pager, emptyText: model.query.isEmpty ? "收藏夹是空的" : "没有找到作品")
                    .searchable(text: $searchText, prompt: "在收藏里找")
                    .onSubmit(of: .search) {
                        Task { await model.reload(query: searchText) }
                    }
                    .onChange(of: searchText) { _, newValue in
                        // 清空了搜索框就回到全部。
                        if newValue.isEmpty, !model.query.isEmpty {
                            Task { await model.reload(query: "") }
                        }
                    }
                    .refreshable {
                        await model.reload()
                    }
                    .task(id: session.isSignedIn) {
                        if !model.pager.hasLoaded || model.needsReload {
                            await model.reload()
                        }
                    }
                    .onAppear {
                        if model.needsReload {
                            Task { await model.reload() }
                        }
                    }
            } else {
                ContentUnavailableView {
                    Label("登录后才能看收藏", systemImage: "heart")
                } description: {
                    Text(session.notice ?? "收藏夹存在 nhentai 的账号里，和网页上的是同一份。")
                } actions: {
                    Button("登录") {
                        showsLogin = true
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("nh.favorites.login")
                }
            }
        }
        .navigationTitle("收藏")
        .toolbar {
            if session.isSignedIn {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("排序", selection: $model.sort) {
                            ForEach(NHFavoriteSort.allCases, id: \.self) { option in
                                Text(option.title).tag(option)
                            }
                        }
                    } label: {
                        Label("排序", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
        }
        .onChange(of: model.sort) { _, _ in
            Task { await model.reload() }
        }
        .sheet(isPresented: $showsLogin) {
            NHLoginView()
        }
    }
}

// MARK: - 搜索

/// 搜索页：上面是搜索框，下面是最近搜过的词和热门标签。搜索框里可以用站点的写法，
/// 比如 `language:chinese`、`-tag:"xxx"`、`pages:>20`，下面有说明。
struct NHSearchView: View {
    private let session = NHSession.shared
    @State private var text = ""
    @State private var popularTags: [NHTag] = []
    @State private var tagError: String?

    var body: some View {
        List {
            if !session.recentSearches.isEmpty {
                Section {
                    ForEach(session.recentSearches, id: \.self) { keyword in
                        NavigationLink(value: NHRoute.list(.search(keyword))) {
                            Label(keyword, systemImage: "clock")
                                .lineLimit(1)
                        }
                        .simultaneousGesture(TapGesture().onEnded {
                            session.noteSearch(keyword)
                        })
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) {
                                session.removeSearch(keyword)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("最近搜过")
                        Spacer()
                        Button("清除") {
                            session.clearSearches()
                        }
                        .font(.footnote)
                    }
                }
            }

            Section("热门标签") {
                if popularTags.isEmpty {
                    if let tagError {
                        Button {
                            Task { await loadTags() }
                        } label: {
                            Label(tagError, systemImage: "arrow.clockwise")
                                .font(.footnote)
                        }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    FlowLayout(spacing: 6) {
                        ForEach(popularTags) { tag in
                            NavigationLink(value: NHRoute.list(.tag(tag))) {
                                Text(tag.name)
                                    .font(.footnote)
                                    .lineLimit(1)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("搜索的写法") {
                Text("""
                    空格隔开几个词，要同时满足；词前面加 - 是排除。
                    language:chinese　只看中文
                    tag:"big breasts"　按标签，带空格的加引号
                    artist:名字、parody:名字、group:名字
                    pages:>20　页数　　uploaded:<7d　七天内上传
                    """)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("搜索")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "关键词、标签或作品编号")
        .onSubmit(of: .search) {
            submit()
        }
        .task {
            if popularTags.isEmpty {
                await loadTags()
            }
        }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        session.noteSearch(trimmed)
        // 只写了一串数字，就当作品编号直接打开。
        if let id = Int(trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "#"))), id > 0 {
            session.searchPath.append(.galleryID(id))
        } else {
            session.searchPath.append(.list(.search(trimmed)))
        }
    }

    private func loadTags() async {
        do {
            popularTags = try await session.service.tags(type: "tag", perPage: 40)
            tagError = nil
        } catch is CancellationError {
        } catch {
            tagError = error.localizedDescription
        }
    }
}

// MARK: - 浏览历史

/// 浏览历史：最近看的在最前，左滑删除。只存在本机。
struct NHHistoryView: View {
    private let history = NHHistory.shared
    @State private var confirmsClear = false

    var body: some View {
        List {
            ForEach(history.entries) { entry in
                NavigationLink(value: NHRoute.detail(entry.gallery)) {
                    NHGalleryRow(gallery: entry.gallery)
                }
                .swipeActions(edge: .trailing) {
                    Button("删除", role: .destructive) {
                        history.remove(entry.id)
                    }
                }
                .accessibilityIdentifier("nh.history.\(entry.id)")
            }
        }
        .listStyle(.plain)
        .overlay {
            if history.entries.isEmpty {
                ContentUnavailableView("还没有看过的作品", systemImage: "clock")
            }
        }
        .navigationTitle("浏览历史")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !history.entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清除") {
                        confirmsClear = true
                    }
                }
            }
        }
        .confirmationDialog("清除全部浏览历史？", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                history.clear()
            }
        }
    }
}
