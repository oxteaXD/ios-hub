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
            let result = try await NHSession.shared.service.favorites(query: query, sort: sort, page: page)
            NHFavoriteMarks.shared.insert(result.result.map(\.id))
            return result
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
                    .environment(\.nhShowsFavoriteRibbon, false)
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
    @State private var suggestions: [NHTagSuggestion] = []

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
                                NHTagLabel(tag: tag)
                                    .font(.footnote)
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
        .searchSuggestions {
            ForEach(suggestions) { suggestion in
                NHSuggestionRow(suggestion: suggestion)
                    .searchCompletion(NHSearchToken.complete(text, with: suggestion))
                    .accessibilityIdentifier("nh.suggestion.\(suggestion.id)")
            }
        }
        .onSubmit(of: .search) {
            submit()
        }
        .task(id: text) {
            // 停手 0.3 秒再去要联想，打字时不每个字都发一次请求（接口一分钟只让要 30 次）。
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await loadSuggestions()
        }
        .task {
            if popularTags.isEmpty {
                await loadTags()
            }
        }
    }

    /// 和网站一样，按搜索框里正在打的那个词联想标签。打的是中文就在本机的译名里找。
    private func loadSuggestions() async {
        if let loaded = await NHSuggestions.load(for: text) {
            suggestions = loaded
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

// MARK: - 搜索联想

/// 按搜索框里正在打的那个词要联想。搜索页和「添加标签」都用它。
enum NHSuggestions {
    /// 打的是中文就在本机的译名里找，否则和网站一样向接口要。页面离开了（请求被取消）返回 nil，别的错误当作没有联想。
    static func load(for text: String) async -> [NHTagSuggestion]? {
        let token = NHSearchToken.current(in: text)
        let word = token.word
        guard !word.isEmpty else { return [] }
        if NHSearchToken.containsCJK(word) {
            return Array(
                NHTranslations.shared.search(chinese: word, limit: 30)
                    .filter { token.type == nil || $0.type == token.type }
                    .prefix(15)
            )
        }
        guard word.count >= 2 else { return [] }
        do {
            let tags = try await NHSession.shared.service.searchTags(word, type: token.type, limit: 15)
            return tags.map {
                NHTagSuggestion(type: $0.type, name: $0.name, translation: NHTagText.translated($0), count: $0.count)
            }
        } catch is CancellationError {
            return nil
        } catch {
            // 联想没要到不提示，照样能搜。
            return []
        }
    }
}

/// 联想里的一行：中文名（没有就是原名）、英文原名，右边是类型和作品数。
struct NHSuggestionRow: View {
    let suggestion: NHTagSuggestion

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.translation ?? suggestion.name)
                    .foregroundStyle(.primary)
                if suggestion.translation != nil {
                    Text(suggestion.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(NHTagNames.typeTitle(suggestion.type))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let count = suggestion.count {
                    Text(NHFormat.count(count))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// 搜索框里的文字怎么拆：最后那个词是正在打的，联想只管它；选了联想就把它换成 `类型:名字`。
nonisolated enum NHSearchToken {
    nonisolated struct Token {
        /// 正在打的词之前的那一段，原样保留。
        var prefix: String
        /// 前面带着减号（排除）。
        var negated: Bool
        /// 写了 `artist:` 这种前缀时的类型。
        var type: String?
        /// 去掉前缀和引号之后的词。
        var word: String
    }

    static let types: Set<String> = ["tag", "artist", "parody", "character", "group", "language", "category"]

    static func current(in text: String) -> Token {
        // 找最后一个不在引号里的空格。
        var start = text.startIndex
        var inQuotes = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "\"" {
                inQuotes.toggle()
            } else if character == " ", !inQuotes {
                start = text.index(after: index)
            }
            index = text.index(after: index)
        }
        var token = String(text[start...])
        let prefix = String(text[..<start])
        let negated = token.hasPrefix("-")
        if negated {
            token.removeFirst()
        }
        var type: String?
        if let colon = token.firstIndex(of: ":") {
            let name = token[..<colon].lowercased()
            if types.contains(name) {
                type = name
                token = String(token[token.index(after: colon)...])
            }
        }
        let word = token.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased()
        return Token(prefix: prefix, negated: negated, type: type, word: word)
    }

    /// 选了一个联想之后搜索框里的样子：前面的照旧，正在打的词换成 `类型:名字`，后面留一个空格好接着打。
    static func complete(_ text: String, with suggestion: NHTagSuggestion) -> String {
        let token = current(in: text)
        return token.prefix + (token.negated ? "-" : "") + suggestion.queryToken + " "
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
                || (0x3040...0x30FF).contains(scalar.value)
        }
    }
}
