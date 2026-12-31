// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppFeature 模块，只新增接口，不改动上游代码。

import AppModels
import ComposableArchitecture
import CookieClient
import NetworkingFeature
import Sharing
public import SwiftUI

#if DEBUG
import DetailFeature
import HomeFeature
import ParserFeature
#endif

extension AppDelegate {
    /// 把宿主观察到的场景阶段变化交给 EhPanda 处理。
    ///
    /// EhPanda 自己的界面挂载着的时候，由它的 `TabBarView` 上报场景阶段；界面没挂载时（用户正在
    /// 用别的模块）就没人上报，进入后台的通知到不了下载模块。宿主只在后一种情况下调用这个方法，
    /// 两边同时上报会让回到前台的处理执行两遍。
    public func hubForward(scenePhase: ScenePhase) {
        store.send(.onScenePhaseChange(scenePhase))
    }
}

/// 账号里的「我的标签」（订阅、屏蔽）。宿主在 EhPanda 的界面出现时调一次 `start()`（App/Modules/EhPandaModule.swift）。
public enum HubEhPandaMyTags {
    /// 装上去站点读写的那一层；登录了的话，离上次刷新超过十分钟就从站点刷新一遍。
    @MainActor
    public static func start() async {
        let myTags = HubMyTags.shared
        if myTags.backend == nil {
            myTags.backend = HubMyTagsLiveBackend {
                @Shared(.setting) var setting
                return setting.galleryHost
            }
        }
        @Dependency(\.cookieClient) var cookieClient
        guard cookieClient.didLogin else { return }
        await myTags.refresh()
    }
}

#if DEBUG
/// 宿主的测试页面（App/Hub/HubProbe.swift）要用到的 EhPanda 这一侧的东西。只在调试构建里有。
public enum HubEhPandaProbes {
    /// 收藏书签的测试页面：先过一遍解析的自检，再摆出几个假画廊。
    @MainActor
    public static func favoriteMark() -> AnyView {
        AnyView(HubFavoriteProbeView(selfCheck: { await HubFavoriteSelfCheck.run() }))
    }

    /// 订阅、屏蔽的测试页面：先过一遍「我的标签」的自检，再摆出两个假标签，接上假站点。
    @MainActor
    public static func myTags() -> AnyView {
        AnyView(HubMyTagsProbeView(selfCheck: { await HubMyTagsSelfCheck.run() }))
    }

    /// 本地收藏的测试页面：两个假画廊的爱心按钮，下面是真的收藏页。
    @MainActor
    public static func localFavorites() -> AnyView {
        AnyView(HubLocalFavoritesProbeView())
    }
}
#endif
