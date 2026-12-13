import Kingfisher
import Observation
import SwiftUI
import UIKit

// nhentai 各个页面共用的小部件。

// MARK: - 图片

enum NHImages {
    /// 单独的下载器和缓存：EhPanda 和 Pixiv 都改过 Kingfisher 默认下载器的配置，这里不沾它们的。
    /// 缓存也分开，设置里「清除图片缓存」只清这里的。
    static let downloader: ImageDownloader = {
        let downloader = ImageDownloader(name: "hub.nhentai")
        downloader.downloadTimeout = 30
        return downloader
    }()

    static let cache: ImageCache = {
        let cache = ImageCache(name: "hub.nhentai")
        // 硬盘上最多留 500 MB，放一个星期。
        cache.diskStorage.config.sizeLimit = 500 * 1024 * 1024
        cache.diskStorage.config.expiration = .days(7)
        return cache
    }()

    /// 预取用的设置：和阅读页里显示图片用的是同一个下载器、同一个缓存，取回来的图显示时直接从缓存里拿。
    static let prefetchOptions: KingfisherOptionsInfo = [
        .downloader(downloader),
        .targetCache(cache),
        .requestModifier(AnyModifier { request in
            var request = request
            request.setValue(NHAPI.userAgent, forHTTPHeaderField: "User-Agent")
            return request
        }),
        .backgroundDecode,
    ]

    /// 请求图片时带上和接口一样的 User-Agent。
    static let modifier: @Sendable (inout URLRequest) -> Void = { request in
        request.setValue(NHAPI.userAgent, forHTTPHeaderField: "User-Agent")
    }
}

/// 一张网络图片：没出来之前是一块浅灰。
struct NHRemoteImage: View {
    let url: URL?
    var contentMode: SwiftUI.ContentMode = .fill
    var placeholderColor = Color(uiColor: .secondarySystemFill)

    var body: some View {
        KFImage(url)
            .placeholder {
                placeholderColor
            }
            .downloader(NHImages.downloader)
            .targetCache(NHImages.cache)
            .requestModifier(NHImages.modifier)
            .fade(duration: 0.2)
            .resizable()
            .aspectRatio(contentMode: contentMode)
    }
}

/// 一张封面：固定宽度，高度按缩略图自己的比例（限制在常见的范围里），统一的小圆角和淡阴影。
struct NHCover: View {
    let gallery: NHGallerySummary
    let width: CGFloat

    private var servers: NHServers {
        NHServers.shared
    }

    var body: some View {
        let aspect = min(max(gallery.thumbnailAspect, 0.6), 0.85)
        NHRemoteImage(url: servers.thumb(gallery.thumbnail, galleryID: gallery.id))
            .frame(width: width, height: (width / aspect).rounded())
            .hubCover()
            .accessibilityHidden(true)
            .nhFavoriteRibbon(id: gallery.id, width: width >= 110 ? 15 : 12)
    }
}

// MARK: - 标签的名字

/// 标签显示的名字：有中文译名时是「中文 + 灰色的英文原名」，没有时只有原名。
/// 语言、分类用自己的短名字（「中文」「同人志」），作者、社团不翻译。
struct NHTagLabel: View {
    let tag: NHTag
    /// 后面要不要跟着作品数。
    var showsCount = false

    var body: some View {
        HStack(spacing: 4) {
            if let translated = NHTagText.translated(tag) {
                Text(translated)
                Text(tag.name)
                    .foregroundStyle(.secondary)
            } else {
                Text(tag.name)
            }
            if showsCount, let count = tag.count, count > 0 {
                Text(NHFormat.count(count))
                    .foregroundStyle(.tertiary)
            }
        }
        .lineLimit(1)
    }
}

enum NHTagText {
    /// 中文名：语言、分类用自己的短名字，其余的查译名表。没有就是 nil。
    static func translated(_ tag: NHTag) -> String? {
        translated(type: tag.type, name: tag.name)
    }

    static func translated(type: String, name: String) -> String? {
        switch type {
        case "language":
            let short = NHTagNames.language(name)
            return short != name ? short : NHTranslations.shared.translation(type: type, name: name)
        case "category":
            let short = NHTagNames.category(name)
            return short != name ? short : NHTranslations.shared.translation(type: type, name: name)
        default:
            return NHTranslations.shared.translation(type: type, name: name)
        }
    }

    /// 一行字的写法（导航栏标题这种放不下两种颜色的地方）：「巨乳 big breasts」。
    static func plain(_ tag: NHTag) -> String {
        if let translated = translated(tag) {
            return "\(translated) \(tag.name)"
        }
        return tag.name
    }
}

// MARK: - 分类的颜色

/// 分类的小色块，颜色照 EhPanda 里同名分类的颜色。
struct NHCategoryBadge: View {
    let tag: NHTag

    var body: some View {
        Text(NHTagNames.category(tag.name))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Self.color(for: tag.name), in: .rect(cornerRadius: 3))
    }

    static func color(for name: String) -> Color {
        switch name.lowercased() {
        case "doujinshi": Color(red: 0.95, green: 0.26, blue: 0.21)
        case "manga": Color(red: 1.0, green: 0.60, blue: 0.0)
        case "artistcg", "artist cg": Color(red: 0.93, green: 0.76, blue: 0.0)
        case "gamecg", "game cg": Color(red: 0.30, green: 0.69, blue: 0.31)
        case "western": Color(red: 0.55, green: 0.76, blue: 0.29)
        case "non-h": Color(red: 0.13, green: 0.59, blue: 0.95)
        case "imageset", "image set": Color(red: 0.25, green: 0.32, blue: 0.71)
        case "cosplay": Color(red: 0.61, green: 0.15, blue: 0.69)
        case "asianporn", "asian porn": Color(red: 0.91, green: 0.12, blue: 0.39)
        default: Color(red: 0.62, green: 0.62, blue: 0.62)
        }
    }
}

// MARK: - 列表里的一本

/// 列表里的一行，排版照 EhPanda 的列表：左边封面，右边标题、分类和语言、页数和收藏数。
struct NHGalleryRow: View {
    let gallery: NHGallerySummary
    /// 排名，从 1 开始；不是排行就是 nil。
    var rank: Int?

    private let session = NHSession.shared
    private let catalog = NHTagCatalog.shared
    private let history = NHHistory.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let rank {
                Text(String(rank))
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(rank <= 3 ? Color.accentColor : Color.secondary)
                    .frame(minWidth: 24, alignment: .center)
                    .padding(.top, 2)
            }

            NHCover(gallery: gallery, width: 80)

            VStack(alignment: .leading, spacing: 6) {
                Text(session.title(english: gallery.englishTitle, japanese: gallery.japaneseTitle))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    if let category = catalog.category(of: gallery.tagIds) {
                        NHCategoryBadge(tag: category)
                    }
                    if let language = catalog.language(of: gallery.tagIds) {
                        Text(NHTagNames.language(language.name))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 12) {
                    if let pages = gallery.numPages {
                        NHStat(systemImage: "photo.on.rectangle", text: "\(pages) 页")
                    }
                    if let favorites = gallery.numFavorites, favorites > 0 {
                        NHStat(systemImage: "heart", text: NHFormat.count(favorites))
                    }
                    Spacer(minLength: 0)
                    if let index = history.entry(for: gallery.id)?.pageIndex {
                        Text("看到第 \(index + 1) 页")
                            .foregroundStyle(.tint)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }
}

/// 一个小图标加一个数字。
struct NHStat: View {
    let systemImage: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
                .imageScale(.small)
            Text(text)
        }
    }
}

/// 封面加两行标题，横着排的那种（热门、相关作品）。
struct NHGalleryTile: View {
    let gallery: NHGallerySummary
    var width: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NHCover(gallery: gallery, width: width)
            Text(NHSession.shared.title(english: gallery.englishTitle, japanese: gallery.japaneseTitle))
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
        }
    }
}

nonisolated enum NHFormat {
    /// 一万以上写成「1.2 万」。
    static func count(_ value: Int) -> String {
        guard value >= 10_000 else { return String(value) }
        let wan = Double(value) / 10_000
        return String(format: wan >= 100 ? "%.0f 万" : "%.1f 万", wan)
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
    }
}

// MARK: - 加载中、出错

/// 没加载出来：说明原因，给一个重试按钮。
struct NHFailureView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("没有加载出来", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("重试", action: retry)
                .buttonStyle(.bordered)
        }
        .accessibilityIdentifier("nh.failure")
    }
}

/// 一页一页往下取的列表：现在有哪些、取到第几页、在不在取、出没出错。作品列表和评论都用它。
@Observable
final class NHPager<Item: Codable & Sendable & Identifiable> where Item.ID == Int {
    private(set) var items: [Item] = []
    /// 已经取到第几页；还没取过是 0。
    private(set) var page = 0
    private(set) var pages = 1
    private(set) var total: Int?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    @ObservationIgnored private var fetch: @MainActor (Int) async throws -> NHPage<Item>
    /// 每换一次内容（重新加载、换排序）加一，迟到的旧结果靠它认出来丢掉。
    @ObservationIgnored private var generation = 0

    init(fetch: @escaping @MainActor (Int) async throws -> NHPage<Item>) {
        self.fetch = fetch
    }

    var hasLoaded: Bool {
        page > 0
    }

    var hasMore: Bool {
        page < pages
    }

    /// 从第一页重新取。`fetch` 传了就换成新的取法（比如换了排序）。
    func reload(fetch newFetch: (@MainActor (Int) async throws -> NHPage<Item>)? = nil) async {
        if let newFetch {
            fetch = newFetch
        }
        generation += 1
        items = []
        page = 0
        pages = 1
        total = nil
        errorMessage = nil
        isLoading = false
        await loadMore()
    }

    /// 取下一页。正在取、或者已经没有下一页时什么都不做。
    func loadMore() async {
        guard !isLoading, page == 0 || hasMore else { return }
        let current = generation
        isLoading = true
        errorMessage = nil
        do {
            let result = try await fetch(page + 1)
            guard current == generation else { return }
            let known = Set(items.map(\.id))
            items += result.result.filter { !known.contains($0.id) }
            page += 1
            // 一页也没取到新的，就当到底了，免得一直空转。
            pages = result.result.isEmpty ? page : max(result.numPages, page)
            total = result.total
        } catch is CancellationError {
            // 页面离开了，不算出错。
        } catch {
            guard current == generation else { return }
            errorMessage = error.localizedDescription
        }
        if current == generation {
            isLoading = false
        }
    }
}

/// 分页列表最下面的那一行：正在取下一页、取失败了可以重试、或者已经到底。它一露出来就去取下一页。
struct NHPagerFooter<Item: Codable & Sendable & Identifiable>: View where Item.ID == Int {
    let pager: NHPager<Item>

    var body: some View {
        Group {
            if let message = pager.errorMessage {
                // 第一页就没取到的话，由页面自己整页提示，这里不重复。
                if pager.hasLoaded {
                    VStack(spacing: 8) {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") {
                            Task { await pager.loadMore() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else if pager.hasMore || pager.isLoading {
                ProgressView()
                    // 每取完一页就再看一次：一页的内容不满一屏时，这一行一直露着，不会「再次出现」。
                    .task(id: pager.page) {
                        await pager.loadMore()
                    }
            } else if pager.hasLoaded, !pager.items.isEmpty {
                Text(pager.total.map { "到底了，共 \($0) 项" } ?? "到底了")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}

/// 一列作品：一行一本，滑到底自动取下一页。首页、搜索结果、标签页、收藏夹都用它。
struct NHGalleryList<Header: View>: View {
    let pager: NHPager<NHGallerySummary>
    var emptyText = "这里没有作品"
    /// 每一行前面标上名次（热门页面用）。
    var showsRank = false
    @ViewBuilder var header: () -> Header

    var body: some View {
        List {
            header()

            ForEach(Array(pager.items.enumerated()), id: \.element.id) { index, gallery in
                NavigationLink(value: NHRoute.detail(gallery)) {
                    NHGalleryRow(gallery: gallery, rank: showsRank ? index + 1 : nil)
                }
                .accessibilityIdentifier("nh.gallery.\(gallery.id)")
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
                    ContentUnavailableView(emptyText, systemImage: "tray")
                        .accessibilityIdentifier("nh.list.empty")
                }
            }
        }
    }
}

extension NHGalleryList where Header == EmptyView {
    init(pager: NHPager<NHGallerySummary>, emptyText: String = "这里没有作品", showsRank: Bool = false) {
        self.pager = pager
        self.emptyText = emptyText
        self.showsRank = showsRank
        self.header = { EmptyView() }
    }
}

// MARK: - 已收藏的书签

/// 已收藏的作品有哪些。
///
/// 接口的列表里不带收藏状态，所以和 EhPanda 一样边看边记：收藏夹里取回来的、详情页里看到收藏着的、
/// 自己点了收藏的记下来；详情页里看到没收藏的、点了取消收藏的去掉。存在本机，退出登录时清掉。
/// 没在这台设备上见过的收藏（比如在网页上收藏、还没在收藏夹里翻到的）标不出来。
@Observable
final class NHFavoriteMarks {
    static let shared = NHFavoriteMarks()

    private static let key = "hub.nhentai.favoriteIDs"

    private(set) var ids: Set<Int> = []
    @ObservationIgnored private var store: UserDefaults? = .standard

    private init() {
        ids = Set(UserDefaults.standard.array(forKey: Self.key) as? [Int] ?? [])
    }

    func contains(_ id: Int) -> Bool {
        ids.contains(id)
    }

    func set(_ id: Int, favorited: Bool) {
        if favorited {
            guard !ids.contains(id) else { return }
            ids.insert(id)
        } else {
            guard ids.contains(id) else { return }
            ids.remove(id)
        }
        save()
    }

    func insert(_ list: [Int]) {
        let fresh = Set(list).subtracting(ids)
        guard !fresh.isEmpty else { return }
        ids.formUnion(fresh)
        save()
    }

    func clear() {
        ids = []
        save()
    }

    private func save() {
        store?.set(Array(ids), forKey: Self.key)
    }

    #if DEBUG
    func enterProbeMode() {
        store = nil
        ids = []
    }
    #endif
}

extension EnvironmentValues {
    /// 设成 false 的那一片界面不画收藏书签：收藏夹里全是已收藏的，每一本都画没有意义。
    @Entry var nhShowsFavoriteRibbon: Bool = true
}

extension View {
    /// 这本作品已经收藏的话，在封面右上角垂一条黄色书签，样子和 EhPanda 里的一样。加在已经裁好圆角的封面上。
    func nhFavoriteRibbon(id: Int, width: CGFloat = 12) -> some View {
        modifier(NHFavoriteRibbonModifier(id: id, width: width))
    }
}

private struct NHFavoriteRibbonModifier: ViewModifier {
    @Environment(\.nhShowsFavoriteRibbon) private var isEnabled

    let id: Int
    let width: CGFloat

    func body(content: Content) -> some View {
        let isFavorited = isEnabled && NHFavoriteMarks.shared.contains(id)
        content
            .overlay(alignment: .topTrailing) {
                if isFavorited {
                    NHRibbonShape()
                        .fill(Color.nhFavoriteRed)
                        .frame(width: width, height: (width * 1.9).rounded())
                        // 封面什么颜色都有，垫一点阴影，浅色的封面上也分得出丝带的边。
                        .shadow(color: .black.opacity(0.28), radius: 1.5, x: 0, y: 1)
                        .padding(.horizontal, 9)
                        // 比封面的上边高出一小截，像夹在书里露出来的书签。
                        .offset(y: -3)
                        .transition(.opacity)
                        .accessibilityElement()
                        .accessibilityLabel(Text("已收藏"))
                        .accessibilityIdentifier("nh.favorite.\(id)")
                }
            }
            .animation(.easeOut(duration: 0.2), value: isFavorited)
    }
}

/// 书签本体：一条竖着的丝带，下端剪出一个燕尾。和 EhPanda 那边（bridges/ehpanda/AppComponents/HubFavoriteRibbon.swift）一样。
nonisolated private struct NHRibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width * 0.42))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

extension Color {
    /// 收藏书签的红色：nhentai 自己的主色 #ED2553。
    static let nhFavoriteRed = NHModule.accent

    /// 订阅了的作者、社团前面那个小铃铛的黄色，和 EhPanda 里的一样：浅色界面 #F5B300，深色界面 #FFD60A。
    static let nhSubscribedYellow = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.84, blue: 0.04, alpha: 1)
            : UIColor(red: 0.96, green: 0.70, blue: 0.0, alpha: 1)
    })
}
