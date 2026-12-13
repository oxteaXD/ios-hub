import Observation
import SwiftUI
import UIKit

/// 详情页要用的数据：作品的全部信息（连同前几条评论和相关作品），以及收藏这个开关。
@Observable
final class NHDetailModel {
    let galleryID: Int
    /// 列表里带过来的那一份。详情取回来之前先用它显示封面和标题。
    private(set) var summary: NHGallerySummary?
    private(set) var gallery: NHGallery?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private(set) var isFavorited = false
    private(set) var isUpdatingFavorite = false
    /// 收藏没成功时的原因，页面用一个提示框显示。
    var actionError: String?

    init(summary: NHGallerySummary) {
        galleryID = summary.id
        self.summary = summary
    }

    init(galleryID: Int) {
        self.galleryID = galleryID
    }

    func load() async {
        guard !isLoading, gallery == nil else { return }
        isLoading = true
        errorMessage = nil
        // 先按手头的信息记进历史，详情取回来再补全。
        if let summary {
            NHHistory.shared.visit(summary)
        }
        do {
            let detail = try await NHSession.shared.service.gallery(id: galleryID)
            gallery = detail
            summary = detail.summary
            isFavorited = detail.isFavorited ?? false
            // 登录了服务器才给收藏状态；没给的话不动记下的。
            if let favorited = detail.isFavorited, NHSession.shared.isSignedIn {
                NHFavoriteMarks.shared.set(galleryID, favorited: favorited)
            }
            NHHistory.shared.visit(detail.summary)
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func toggleFavorite() async {
        guard !isUpdatingFavorite else { return }
        guard NHSession.shared.isSignedIn else {
            actionError = NHError.notSignedIn.localizedDescription
            return
        }
        isUpdatingFavorite = true
        do {
            let state = try await NHSession.shared.service.setFavorite(!isFavorited, galleryID: galleryID)
            isFavorited = state.favorited
            NHFavoriteMarks.shared.set(galleryID, favorited: state.favorited)
            if let count = state.numFavorites {
                gallery?.numFavorites = count
            }
            NHFavoritesModel.shared.needsReload = true
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
        isUpdatingFavorite = false
    }

    func readingTarget(startIndex: Int) -> NHReadingTarget? {
        guard let gallery, !gallery.pages.isEmpty else { return nil }
        let title = NHSession.shared.title(english: gallery.title.english, japanese: gallery.title.japanese)
        let index = min(max(startIndex, 0), gallery.pages.count - 1)
        return NHReadingTarget(galleryID: gallery.id, title: title, pages: gallery.pages, startIndex: index)
    }
}

/// 详情页，排版照 EhPanda 的画廊详情：封面和标题、阅读和收藏、一排信息、分组的标签、预览、评论、相关作品。
struct NHDetailView: View {
    @State private var model: NHDetailModel
    @State private var showsAllPreviews = false

    private let session = NHSession.shared
    private let history = NHHistory.shared
    private let servers = NHServers.shared
    private let previewColumns = [GridItem(.adaptive(minimum: 76, maximum: 120), spacing: 10, alignment: .top)]
    /// 预览一开始只排这么多张，其余的点「显示全部」再排。
    private let previewLimit = 12

    init(gallery: NHGallerySummary) {
        _model = State(initialValue: NHDetailModel(summary: gallery))
    }

    init(galleryID: Int) {
        _model = State(initialValue: NHDetailModel(galleryID: galleryID))
    }

    private var gallery: NHGallery? {
        model.gallery
    }

    private var title: String {
        if let gallery {
            return session.title(english: gallery.title.english, japanese: gallery.title.japanese)
        }
        if let summary = model.summary {
            return session.title(english: summary.englishTitle, japanese: summary.japaneseTitle)
        }
        return "#\(model.galleryID)"
    }

    /// 另一种语言的标题，显示在主标题下面。
    private var subtitle: String? {
        guard let gallery else { return nil }
        let other = session.prefersJapaneseTitle ? gallery.title.english : gallery.title.japanese
        guard let other, !other.isEmpty, other != title else { return nil }
        return other
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                actions

                if let message = model.errorMessage {
                    NHFailureView(message: message) {
                        Task { await model.load() }
                    }
                } else if gallery == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                }

                if let gallery {
                    infoStrip(gallery)
                    if !gallery.tags.isEmpty {
                        tagSection(gallery)
                    }
                    if !gallery.pages.isEmpty {
                        previewSection(gallery)
                    }
                    commentSection(gallery)
                    if let related = gallery.related, !related.isEmpty {
                        relatedSection(related)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: URL(string: "\(NHAPI.site)/g/\(model.galleryID)/")!) {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
            }
        }
        .task {
            await model.load()
        }
        .alert(
            "没有成功",
            isPresented: Binding(
                get: { model.actionError != nil },
                set: { if !$0 { model.actionError = nil } }
            )
        ) {
            Button("好") {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    // MARK: 封面和标题

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            if let summary = model.summary {
                NHCover(gallery: summary, width: 120)
            } else {
                Color(uiColor: .secondarySystemFill)
                    .frame(width: 120, height: 168)
                    .hubCover()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.headline)
                    .lineLimit(6)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("nh.detail.title")

                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }

                if let gallery {
                    let artists = gallery.tags.filter { $0.type == "artist" || $0.type == "group" }
                    if let first = artists.first {
                        NavigationLink(value: NHRoute.list(.tag(first))) {
                            Text(artists.map(\.name).joined(separator: "、"))
                                .font(.subheadline)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    if let category = gallery.tags.first(where: { $0.type == "category" }) {
                        NHCategoryBadge(tag: category)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 阅读、收藏

    private var resumeIndex: Int {
        history.entry(for: model.galleryID)?.pageIndex ?? 0
    }

    private var readTitle: String {
        if let index = history.entry(for: model.galleryID)?.pageIndex {
            return "接着看（第 \(index + 1) 页）"
        }
        return "开始阅读"
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Group {
                if let target = model.readingTarget(startIndex: resumeIndex) {
                    NavigationLink(value: NHRoute.reader(target)) {
                        Label(readTitle, systemImage: "book.fill")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    Button {} label: {
                        Label(readTitle, systemImage: "book.fill")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(true)
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("nh.detail.read")

            Button {
                Task { await model.toggleFavorite() }
            } label: {
                Label(
                    model.isFavorited ? "已收藏" : "收藏",
                    systemImage: model.isFavorited ? "heart.fill" : "heart"
                )
                .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .disabled(model.isUpdatingFavorite || gallery == nil)
            .accessibilityIdentifier("nh.detail.favorite")
        }
        .controlSize(.large)
    }

    // MARK: 一排信息

    private func infoStrip(_ gallery: NHGallery) -> some View {
        let language = gallery.tags.first { $0.type == "language" && $0.name != "translated" }
        return HStack(spacing: 0) {
            infoCell(title: "语言", value: language.map { NHTagNames.language($0.name) } ?? "—")
            Divider().frame(height: 28)
            infoCell(title: "页数", value: String(gallery.numPages))
            Divider().frame(height: 28)
            infoCell(title: "收藏", value: gallery.numFavorites.map { NHFormat.count($0) } ?? "—")
            Divider().frame(height: 28)
            infoCell(title: "上传", value: gallery.uploaded.map { NHFormat.day($0) } ?? "—")
        }
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 12))
    }

    private func infoCell(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 标签

    private func tagSection(_ gallery: NHGallery) -> some View {
        let groups = Dictionary(grouping: gallery.tags, by: \.type)
        let types = NHTagNames.typeOrder.filter { groups[$0] != nil }
            + groups.keys.filter { !NHTagNames.typeOrder.contains($0) }.sorted()
        return VStack(alignment: .leading, spacing: 12) {
            HubSectionTitle("标签")

            ForEach(types, id: \.self) { type in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(NHTagNames.typeTitle(type))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .leading)

                    FlowLayout(spacing: 6) {
                        ForEach(groups[type] ?? []) { tag in
                            tagChip(tag)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func tagChip(_ tag: NHTag) -> some View {
        let subscriptions = NHSubscriptions.shared
        let subscribed = subscriptions.contains(tag.id)
        return NavigationLink(value: NHRoute.list(.tag(tag))) {
            HStack(spacing: 4) {
                // 订阅了的作者、社团前面加一个黄色小铃铛，和 EhPanda 的「我的标签」一样。
                if subscribed {
                    Image(systemName: "bell.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.nhSubscribedYellow)
                        .accessibilityLabel(Text("已订阅"))
                }
                NHTagLabel(tag: tag, showsCount: true)
            }
            .font(.footnote)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if NHSubscriptions.canSubscribe(tag) {
                let noun = NHTagNames.subscriptionNoun(tag.type)
                Button {
                    subscriptions.toggle(tag)
                } label: {
                    if subscribed {
                        Label("取消订阅这个\(noun)", systemImage: "bell.slash")
                    } else {
                        Label("订阅这个\(noun)", systemImage: "bell")
                    }
                }
            }
            Button {
                UIPasteboard.general.string = tag.name
            } label: {
                Label("拷贝原名「\(tag.name)」", systemImage: "doc.on.doc")
            }
            if let translated = NHTagText.translated(tag) {
                Button {
                    UIPasteboard.general.string = translated
                } label: {
                    Label("拷贝中文名「\(translated)」", systemImage: "doc.on.doc")
                }
            }
            Button {
                session.selectedTab = .search
                session.searchPath = [.list(.search("\(tag.type):\"\(tag.name)\""))]
            } label: {
                Label("在搜索里打开", systemImage: "magnifyingglass")
            }
        }
        .accessibilityIdentifier("nh.tag.\(tag.id)")
    }

    // MARK: 预览

    private func previewSection(_ gallery: NHGallery) -> some View {
        let shown = showsAllPreviews ? gallery.pages : Array(gallery.pages.prefix(previewLimit))
        return VStack(alignment: .leading, spacing: 10) {
            HubSectionTitle("预览")

            LazyVGrid(columns: previewColumns, alignment: .leading, spacing: 12) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, page in
                    if let target = model.readingTarget(startIndex: index) {
                        NavigationLink(value: NHRoute.reader(target)) {
                            VStack(spacing: 4) {
                                // 先摆一个固定比例的格子，图片整张放在格子里面。
                                // 以前是图片自己按「铺满」排，出来之后会比格子大，压到旁边几格上。
                                Color(uiColor: .tertiarySystemFill)
                                    .aspectRatio(0.7, contentMode: .fit)
                                    .overlay {
                                        NHRemoteImage(
                                            url: servers.thumb(page.thumbnail, galleryID: gallery.id),
                                            contentMode: .fit,
                                            placeholderColor: .clear
                                        )
                                    }
                                    .hubCover()
                                Text(String(index + 1))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("第 \(index + 1) 页"))
                        .accessibilityIdentifier("nh.preview.\(index)")
                    }
                }
            }

            if gallery.pages.count > previewLimit {
                Button(showsAllPreviews ? "收起" : "显示全部 \(gallery.pages.count) 页") {
                    withAnimation {
                        showsAllPreviews.toggle()
                    }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: 评论

    private func commentSection(_ gallery: NHGallery) -> some View {
        let comments = gallery.comments ?? []
        let count = gallery.commentCount ?? comments.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                HubSectionTitle("评论")
                if count > 0 {
                    NavigationLink(value: NHRoute.comments(galleryID: gallery.id, title: title)) {
                        Text("全部 \(count) 条")
                            .font(.subheadline)
                            .fixedSize()
                    }
                    .accessibilityIdentifier("nh.detail.comments")
                }
            }

            if comments.isEmpty {
                Text("还没有评论")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(comments.prefix(3)) { comment in
                    NHCommentRow(comment: comment, lineLimit: 4)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 12))
                }
            }
        }
    }

    // MARK: 相关作品

    private func relatedSection(_ related: [NHGallerySummary]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HubSectionTitle("相关作品")

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(related.filter { $0.id != model.galleryID }) { other in
                        NavigationLink(value: NHRoute.detail(other)) {
                            NHGalleryTile(gallery: other, width: 96)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -20)
        }
    }
}

// MARK: - 评论

/// 一条评论：谁、什么时候、说了什么。
struct NHCommentRow: View {
    let comment: NHComment
    var lineLimit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(comment.poster.username)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(comment.date, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Text(comment.body)
                .font(.subheadline)
                .lineLimit(lineLimit)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
        }
    }
}

/// 一本作品的全部评论，滑到底自动取下一页。这里只能看，不能发。
struct NHCommentsView: View {
    let galleryID: Int
    let title: String

    @State private var pager: NHPager<NHComment>

    init(galleryID: Int, title: String) {
        self.galleryID = galleryID
        self.title = title
        _pager = State(initialValue: NHPager { page in
            try await NHSession.shared.service.comments(galleryID: galleryID, page: page)
        })
    }

    var body: some View {
        List {
            ForEach(pager.items) { comment in
                NHCommentRow(comment: comment)
                    .padding(.vertical, 4)
            }
            NHPagerFooter(pager: pager)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .overlay {
            if pager.items.isEmpty {
                if let message = pager.errorMessage {
                    NHFailureView(message: message) {
                        Task { await pager.loadMore() }
                    }
                } else if pager.hasLoaded, !pager.isLoading {
                    ContentUnavailableView("还没有评论", systemImage: "bubble.left")
                }
            }
        }
        .navigationTitle("评论")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !pager.hasLoaded {
                await pager.loadMore()
            }
        }
        .refreshable {
            await pager.reload()
        }
    }
}
