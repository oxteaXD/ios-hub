#if DEBUG
import AppFeature
import Foundation
import SwiftUI

/// 只在调试构建里存在的测试页面，界面测试用启动参数 `-hub.probe <名字>` 打开。
///
/// 有些交互只出现在登录之后的页面里，界面测试到不了那里。这里把同样的界面结构单独搭出来，
/// 让界面测试能在模拟器上真正验证它。安装包（Release 构建）里没有这些代码。
enum HubProbe {
    /// 启动参数要求打开的测试页面；没有要求时是 nil。
    static var requested: AnyView? {
        switch UserDefaults.standard.string(forKey: "hub.probe") ?? "" {
        case "pagerEdgeGuard":
            return AnyView(PagerEdgeGuardProbe(hasGuard: true))
        case "pagerWithoutGuard":
            return AnyView(PagerEdgeGuardProbe(hasGuard: false))
        case "pixivPageJump":
            // Pixiv 详情页多图翻页右下角的页码列表；图片区够高，列表往上开。页面本身在 HubPixivProbes。
            return HubPixivProbes.pageJump(imageHeight: 360)
        case "pixivPageJumpShort":
            // 同上，图片区很矮（像很宽的长条图），列表往下开。
            return HubPixivProbes.pageJump(imageHeight: 120)
        case "pixivFullscreenAspect":
            // Pixiv 全屏看图：三页宽高比各不相同，传进去的比例却都一样，看会不会被拉变形。
            return HubPixivProbes.fullscreenAspect()
        case "pixivTransfer":
            // Pixiv 动图压缩包的读取：同一份假文件，逐字节读和整块读各要多久，内容对不对。
            return HubPixivProbes.transfer()
        case "ehFavoriteMark":
            // EhPanda 列表里已收藏画廊的黄色书签。页面本身在 EhPanda 那一侧（bridges/ehpanda）。
            return HubEhPandaProbes.favoriteMark()
        case "ehMyTags":
            // EhPanda 长按标签的「订阅」「屏蔽」和「我的标签」列表，接的是假站点。页面本身在 EhPanda 那一侧。
            return HubEhPandaProbes.myTags()
        case "ehLocalFavorites":
            // EhPanda 的本地收藏：爱心菜单、收藏页里的「本地收藏」。页面本身在 EhPanda 那一侧。
            return HubEhPandaProbes.localFavorites()
        case "bikaFlow":
            // 哔咔的界面，接口换成假数据，从登录页开始。
            return BikaProbe.flow()
        case "nhFlow":
            // nhentai 的界面，接口换成假数据，从首页开始。
            return NHProbe.flow()
        case "nhTranslations":
            // nhentai 的标签译名：安装包里带没带、清理 Markdown 对不对、常见标签查不查得到。只报数量和对错。
            return NHProbe.translations()
        case "nhTokenScan":
            // nhentai 网页登录：从网页存的东西里挑登录令牌的那一步，拿几组假的存储内容试。
            return NHProbe.tokenScan()
        case "bikaSignature":
            // 哔咔的请求签名：拿几组固定的输入，和记下的答案对。
            return BikaProbe.signature()
        default:
            return nil
        }
    }
}

/// 和 Pixiv 插画详情页同样的结构：导航栈里推入一页，页面上下滚动，顶部是左右翻页的图片区，
/// 图片区左侧盖着 `PixivPagerEdgeGuard`。`hasGuard` 为 false 时不盖，用来做对照。
private struct PagerEdgeGuardProbe: View {
    let hasGuard: Bool
    /// 一打开就停在推入的那一页上，这样右滑返回有地方可回。
    @State private var path: [Int] = [1]

    var body: some View {
        NavigationStack(path: $path) {
            Text(verbatim: "测试首页")
                .accessibilityIdentifier("probe.root")
                .navigationDestination(for: Int.self) { _ in
                    PagerEdgeGuardProbeDetail(hasGuard: hasGuard)
                }
        }
    }
}

private struct PagerEdgeGuardProbeDetail: View {
    let hasGuard: Bool
    @State private var page = 0
    @State private var guardTaps = 0
    @State private var imageTaps = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                pager
                    .frame(height: 360)
                    .clipped()
                    .contextMenu {
                        Button {
                        } label: {
                            Text(verbatim: "测试菜单")
                        }
                    }

                // 界面测试靠这三个数字判断发生了什么。
                Text(verbatim: "\(page + 1)")
                    .accessibilityIdentifier("probe.page")
                Text(verbatim: "\(guardTaps)")
                    .accessibilityIdentifier("probe.guardTaps")
                Text(verbatim: "\(imageTaps)")
                    .accessibilityIdentifier("probe.imageTaps")

                // 让页面能上下滚动，和详情页一样。
                ForEach(0..<30, id: \.self) { row in
                    Text(verbatim: "第 \(row + 1) 行")
                }
            }
            .padding(.bottom)
        }
        .navigationTitle(Text(verbatim: "测试详情"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var pager: some View {
        let pages = TabView(selection: $page) {
            ForEach(0..<3, id: \.self) { index in
                Button {
                    imageTaps += 1
                } label: {
                    Color(hue: Double(index) / 3, saturation: 0.45, brightness: 0.85)
                }
                .buttonStyle(.plain)
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))

        if hasGuard {
            pages.overlay(alignment: .leading) {
                PixivPagerEdgeGuard { guardTaps += 1 }
            }
        } else {
            pages
        }
    }
}
#endif
