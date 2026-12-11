import SwiftUI

/// nhentai 的接入层。
///
/// 和哔咔一样，这一套界面是在这里用 SwiftUI 自己写的，不带任何上游代码；排版照着 EhPanda 来
/// （四个标签页、列表里封面在左、详情页里分组的标签和预览），接口用的是 nhentai 2026 年的新版公开接口
/// （见 `NHAPI` 的说明）。浏览不用登录，收藏要在应用里打开网页登录（见 `NHLoginView`）。
enum NHModule {
    static let id = "nhentai"

    /// nhentai 网站的主题色（#ED2553）。
    static let accent = Color(red: 237.0 / 255.0, green: 37.0 / 255.0, blue: 83.0 / 255.0)

    static let descriptor = HubModule(
        id: id,
        title: "nhentai",
        subtitle: "nhentai 同人志客户端",
        systemImage: "book.closed.fill",
        // 比强调色深一些：封面上印的是白字。
        cardColor: Color(red: 0.72, green: 0.11, blue: 0.27),
        accent: accent,
        // 和哔咔一样在 iPhone 上只开竖屏。
        portraitOnlyOnPhone: true,
        urlSchemes: [],
        start: {},
        makeRootView: {
            AnyView(NHRootView())
        },
        scenePhaseDidChange: nil
    )
}
