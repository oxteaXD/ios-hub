import Kingfisher
import SwiftUI

/// 阅读页。两种翻页方式，在设置里或者右上角换：
/// - 上下滚动：各页从上到下连着排，宽度铺满；
/// - 左右翻页：一页一屏横着翻。屏幕最左边留出一指宽不归翻页管，从那里右滑是系统的返回。
///
/// 各页的尺寸在详情里就有了，图片出来之前就按真实的比例占好位置，滑动时不会跳。
/// 导航栏一直留着，从屏幕左边缘右滑随时能返回。轻点画面收起或者露出底部的进度条。
struct NHReaderView: View {
    let target: NHReadingTarget

    @Bindable private var session = NHSession.shared
    @State private var showsControls = true
    /// 现在看的是第几张，0 起。上下滚动时是排在屏幕最上面的那张。
    @State private var position: Int?
    /// 拖进度条时停在第几张。松手才跳过去，拖的时候只改文字。
    @State private var sliderValue: Double = 0
    @State private var isDraggingSlider = false
    /// 进来之后有没有跳到过开始的那一张。跳之前不记进度，免得把上次的位置冲掉。
    @State private var hasRestoredPosition = false
    /// 往后预取的那几张（见 `prefetch`）。
    @State private var prefetch = NHReaderPrefetch()

    private let servers = NHServers.shared

    private var pages: [NHPageInfo] {
        target.pages
    }

    private var currentIndex: Int {
        min(max(position ?? target.startIndex, 0), max(pages.count - 1, 0))
    }

    var body: some View {
        Group {
            switch session.readingMode {
            case .vertical:
                verticalReader
            case .horizontal:
                horizontalReader
            }
        }
        .background(Color(uiColor: .systemBackground))
        .overlay(alignment: .bottom) {
            if showsControls, !pages.isEmpty {
                controls
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationTitle(target.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("翻页方式", selection: $session.readingMode) {
                        ForEach(NHReadingMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } label: {
                    Label("翻页方式", systemImage: "book.pages")
                }
                .accessibilityIdentifier("nh.reader.mode")
            }
        }
        .task {
            await restorePosition()
        }
        .onChange(of: session.readingMode) { _, _ in
            // 换了翻页方式，停在同一张上。
            let index = currentIndex
            hasRestoredPosition = false
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                position = index
                hasRestoredPosition = true
            }
        }
        .onChange(of: position) { _, _ in
            if !isDraggingSlider {
                sliderValue = Double(currentIndex)
            }
            saveProgress()
            prefetch.ahead(of: currentIndex, urls: url(at:), count: pages.count)
        }
        .onAppear {
            prefetch.ahead(of: target.startIndex, urls: url(at:), count: pages.count)
        }
        .onDisappear {
            saveProgress()
            prefetch.stop()
        }
    }

    // MARK: 上下滚动

    private var verticalReader: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(pages.indices, id: \.self) { index in
                    NHReaderPage(url: url(at: index), aspect: pages[index].aspect, index: index)
                        .id(index)
                }

                Text("看完了")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 32)
                    // 给底部的进度条留出位置。
                    .padding(.bottom, 96)
                    .accessibilityIdentifier("nh.reader.end")
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $position, anchor: .top)
        .onTapGesture {
            toggleControls()
        }
    }

    // MARK: 左右翻页

    private var horizontalReader: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages.indices, id: \.self) { index in
                    NHReaderPage(url: url(at: index), aspect: pages[index].aspect, index: index)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .containerRelativeFrame([.horizontal, .vertical])
                        // 页面里面照常从左往右排，只有翻页的方向反过来。
                        .environment(\.layoutDirection, .leftToRight)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $position)
        // 和日本漫画一样从右往左翻：第 1 页在最右边，往右滑是下一页。
        .environment(\.layoutDirection, .rightToLeft)
        .onTapGesture {
            toggleControls()
        }
        // 最左边一指宽不归翻页管：从那里开始的右滑交给系统的返回手势，轻点照样收起、露出进度条。
        .overlay(alignment: .leading) {
            PixivPagerEdgeGuard {
                toggleControls()
            }
        }
    }

    // MARK: 底部的进度条

    private var controls: some View {
        HStack(spacing: 12) {
            Text(progressText)
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .accessibilityIdentifier("nh.reader.progress")

            if pages.count > 1 {
                Slider(
                    value: $sliderValue,
                    in: 0...Double(pages.count - 1),
                    step: 1,
                    onEditingChanged: { editing in
                        isDraggingSlider = editing
                        if !editing {
                            jump(to: Int(sliderValue.rounded()))
                        }
                    }
                )
                .accessibilityLabel(Text("跳到第几页"))
                .accessibilityIdentifier("nh.reader.slider")
                // 从右往左翻页时，进度条也从右往左走。
                .environment(\.layoutDirection, session.readingMode == .horizontal ? .rightToLeft : .leftToRight)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }

    private var progressText: String {
        let index = isDraggingSlider ? Int(sliderValue.rounded()) : currentIndex
        return "\(index + 1) / \(pages.count)"
    }

    // MARK: 位置和进度

    private func url(at index: Int) -> URL? {
        servers.image(pages[index].path, galleryID: target.galleryID)
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showsControls.toggle()
        }
    }

    private func jump(to index: Int) {
        guard pages.indices.contains(index) else { return }
        position = index
    }

    private func restorePosition() async {
        guard !hasRestoredPosition else { return }
        sliderValue = Double(target.startIndex)
        if target.startIndex > 0 {
            // 等第一次排版完成再跳，不然懒加载的列表里还没有那一张。
            try? await Task.sleep(for: .milliseconds(80))
            position = target.startIndex
        }
        hasRestoredPosition = true
    }

    private func saveProgress() {
        guard hasRestoredPosition, !pages.isEmpty else { return }
        NHHistory.shared.saveProgress(galleryID: target.galleryID, pageIndex: currentIndex)
    }
}

/// 阅读页里的一张图：按这一页自己的比例摆，没出来之前是一块浅灰，中间是页码。
private struct NHReaderPage: View {
    let url: URL?
    let aspect: CGFloat
    let index: Int

    var body: some View {
        Group {
            if let url {
                KFImage(url)
                    .placeholder {
                        pageNumberPlate
                    }
                    .downloader(NHImages.downloader)
                    .targetCache(NHImages.cache)
                    .requestModifier(NHImages.modifier)
                    // 在后台解码，大图出来的那一下不卡滑动。
                    .backgroundDecode()
                    .retry(maxCount: 2, interval: .seconds(1))
                    .fade(duration: 0.15)
                    .resizable()
                    .aspectRatio(aspect, contentMode: .fit)
            } else {
                pageNumberPlate
                    .aspectRatio(aspect, contentMode: .fit)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(Text("第 \(index + 1) 页"))
        .accessibilityIdentifier("nh.reader.page.\(index)")
    }

    private var pageNumberPlate: some View {
        Color(uiColor: .secondarySystemBackground)
            .overlay {
                Text(String(index + 1))
                    .font(.title.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
    }
}

/// 阅读页的预取：看到第几张，就把后面几张先下载进缓存，翻到时直接显示。
///
/// 以前只有露出来的那几张才开始下载，翻得快时每一张都要等。现在往后提前取 `ahead` 张，
/// 同时最多下 3 张；跳页之后从新的位置接着取，已经要过的不再要。
final class NHReaderPrefetch {
    static let ahead = 6

    private var requested = Set<Int>()
    private var running: [ImagePrefetcher] = []

    func ahead(of index: Int, urls: (Int) -> URL?, count: Int) {
        guard count > 0 else { return }
        let upper = min(index + Self.ahead, count - 1)
        guard index + 1 <= upper else { return }
        let wanted = (index + 1...upper).filter { !requested.contains($0) }
        guard !wanted.isEmpty else { return }
        requested.formUnion(wanted)
        let list = wanted.compactMap(urls)
        guard !list.isEmpty else { return }
        // 只留最近几批的引用（跳页时用来停掉）；更早的那些多半已经取完了。
        if running.count > 8 {
            running.removeFirst(running.count - 8)
        }
        let prefetcher = ImagePrefetcher(urls: list, options: NHImages.prefetchOptions)
        prefetcher.maxConcurrentDownloads = 3
        prefetcher.start()
        running.append(prefetcher)
    }

    func stop() {
        running.forEach { $0.stop() }
        running = []
    }
}
