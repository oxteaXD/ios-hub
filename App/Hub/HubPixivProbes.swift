#if DEBUG
import Kingfisher
import SwiftUI
import UIKit

/// Pixiv 那一侧的测试页面，界面测试用启动参数 `-hub.probe <名字>` 打开（见 `HubProbe`）。
/// 用的都是假数据：色块代替图片，不联网、不登录。
enum HubPixivProbes {
    /// 详情页多图翻页右下角的页码列表。`imageHeight` 是图片区的高度：够高时列表往上开，很矮时往下开。
    static func pageJump(imageHeight: CGFloat) -> AnyView {
        AnyView(PageJumpProbe(imageHeight: imageHeight))
    }

    /// 全屏看图：三页图片的宽高比各不相同，传进去的比例却都是第一页的（多页作品就是这样），
    /// 用来看每一页是不是按自己的比例显示、没有被拉变形。
    static func fullscreenAspect() -> AnyView {
        FullscreenAspectProbe.prepareImages()
        return AnyView(FullscreenAspectProbe())
    }
}

/// 和 Pixiv 插画详情页同样的结构：导航栈里推入一页，页面上下滚动，顶部是左右翻页的图片区。
/// 图片区有和「翻译图片」一样的长按菜单，页码放在菜单外面，图片区画在下面内容的上层。
private struct PageJumpProbe: View {
    let imageHeight: CGFloat
    /// 一打开就停在推入的那一页上，和详情页一样有上一级可回。
    @State private var path: [Int] = [1]

    var body: some View {
        NavigationStack(path: $path) {
            Text(verbatim: "测试首页")
                .accessibilityIdentifier("probe.root")
                .navigationDestination(for: Int.self) { _ in
                    PageJumpProbeDetail(imageHeight: imageHeight)
                }
        }
    }
}

private struct PageJumpProbeDetail: View {
    static let pageCount = 40
    let imageHeight: CGFloat
    @State private var page = 0
    @State private var imageTaps = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                pager
                    .frame(height: imageHeight)
                    .clipped()
                    .contextMenu {
                        Button {
                        } label: {
                            Text(verbatim: "测试菜单")
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        PixivPageJumpIndicator(currentPage: $page, pageCount: Self.pageCount)
                    }
                    .zIndex(1)

                VStack(alignment: .leading, spacing: 12) {
                    // 界面测试靠这两个数字判断发生了什么。
                    Text(verbatim: "\(page + 1)")
                        .accessibilityIdentifier("probe.page")
                    Text(verbatim: "\(imageTaps)")
                        .accessibilityIdentifier("probe.imageTaps")

                    // 让页面能上下滚动，和详情页一样。
                    ForEach(0..<30, id: \.self) { row in
                        Text(verbatim: "第 \(row + 1) 行")
                    }
                }
                .padding()
            }
        }
        .navigationTitle(Text(verbatim: "测试详情"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var pager: some View {
        TabView(selection: $page) {
            ForEach(0..<Self.pageCount, id: \.self) { index in
                Button {
                    imageTaps += 1
                } label: {
                    Color(hue: Double(index % 10) / 10, saturation: 0.45, brightness: 0.85)
                }
                .buttonStyle(.plain)
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
}

/// 一打开就是全屏看图，停在第 2 页（很宽的长条图）。
private struct FullscreenAspectProbe: View {
    /// 三页图片的尺寸：和传进去的比例一样的竖图、很宽的长条图、很高的长条图。
    static let imageSizes = [
        CGSize(width: 600, height: 800),
        CGSize(width: 900, height: 300),
        CGSize(width: 400, height: 1200),
    ]
    static let imageURLs = imageSizes.indices.map { "hub-probe://pixiv/fullscreen/\($0)" }

    /// 把三页图片放进图片的内存缓存。全屏看图先拿内存缓存里的图来显示，所以不会去联网。
    static func prepareImages() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for (index, size) in imageSizes.enumerated() {
            let hue = CGFloat(index) / CGFloat(imageSizes.count)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(hue: hue, saturation: 0.5, brightness: 0.85, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            ImageCache.default.store(image, forKey: imageURLs[index], toDisk: false)
        }
    }

    @State private var page = 1
    @State private var isPresented = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: "全屏看图测试")
                .accessibilityIdentifier("probe.root")

            if isPresented {
                FullscreenImageView(
                    imageURLs: Self.imageURLs,
                    fallbackImageURLs: [],
                    // 多页作品传进来的每一页都是第一页的比例。
                    aspectRatios: Array(repeating: 0.75, count: Self.imageURLs.count),
                    initialPage: $page,
                    isPresented: $isPresented
                )
            }

            // 界面测试靠它知道翻到了第几页。
            Text(verbatim: "\(page + 1)")
                .foregroundStyle(.white)
                .padding(.top, 70)
                .padding(.leading, 20)
                .allowsHitTesting(false)
                .accessibilityIdentifier("probe.page")
        }
    }
}
#endif
