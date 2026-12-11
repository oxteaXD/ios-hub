import SwiftUI

/// 宿主里的一个子应用。
///
/// 新增子应用时，构造一个 `HubModule` 并登记到 `HubModuleRegistry.all` 即可，宿主的其余部分不需要改。
struct HubModule: Identifiable {
    /// 稳定的标识，会写进偏好设置，定下来之后不要改。
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    /// 启动页上这本「书」封面的颜色。封面上印的是白字，要用深浅色模式下都压得住白字的固定颜色。
    let cardColor: Color
    /// 模块自己的强调色；为 nil 时沿用全局强调色。
    let accent: Color?
    /// 在 iPhone 上是否只允许竖屏，与模块上游工程的设置保持一致。
    let portraitOnlyOnPhone: Bool
    /// 属于这个模块的 URL scheme（小写）。收到这类链接时宿主会先切到该模块。
    let urlSchemes: [String]
    /// 首次进入模块前调用一次，用来做模块自己的启动初始化。
    let start: () -> Void
    let makeRootView: () -> AnyView
    /// 模块已启动但界面没有挂载时，宿主把场景阶段变化转发给它；不需要的模块传 nil。
    let scenePhaseDidChange: ((ScenePhase) -> Void)?
}

enum HubModuleRegistry {
    /// 启动页按这个顺序排列。
    static let all: [HubModule] = [
        EhPandaModule.descriptor,
        PixivModule.descriptor,
        // 哔咔不是整个搬来的上游应用：界面是这里自己写的（App/Modules/Bika），只有接口照着开源客户端来。
        BikaModule.descriptor,
        // nhentai 也是这里自己写的界面（App/Modules/NHentai），排版照 EhPanda，接口是站点的公开接口。
        NHModule.descriptor,
    ]
}
