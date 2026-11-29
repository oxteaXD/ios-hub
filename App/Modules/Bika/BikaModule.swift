import SwiftUI

/// 哔咔的接入层。
///
/// 这一套界面是照着开源客户端 Pica 的接口用 SwiftUI 写的：接口的地址、请求头、签名照搬它（`BikaAPI`），
/// 界面是自己的，和另外两个应用一个风格，用的都是系统的颜色，深浅色跟着系统走。
/// 源码直接编在宿主里，不依赖 Pica 的任何代码和界面库。
///
/// 早先这里是把 Pica 整个搬进来的（Objective-C 加 QMUI）。它在新系统上适配得不好，界面上的问题很难靠修补改干净，
/// 2026-11-30 去掉了，只留下这一套。登录令牌沿用的还是它的键名，在那时登录过的不用重新登录。
enum BikaModule {
    static let id = "bika"

    /// 哔咔的粉色，取自 Pica 的主题色 `PCColorHotPink`（255, 105, 180）。
    static let accent = Color(red: 1.0, green: 105.0 / 255.0, blue: 180.0 / 255.0)

    static let descriptor = HubModule(
        id: id,
        title: "哔咔",
        subtitle: "哔咔漫画客户端",
        systemImage: "books.vertical.fill",
        // 比强调色深一些：封面上印的是白字。
        cardColor: Color(red: 0.84, green: 0.27, blue: 0.50),
        accent: accent,
        // 漫画是竖着看的，和 Pixiv 一样在 iPhone 上只开竖屏。
        portraitOnlyOnPhone: true,
        urlSchemes: [],
        start: {},
        makeRootView: {
            AnyView(BikaRootView())
        },
        scenePhaseDidChange: nil
    )
}
