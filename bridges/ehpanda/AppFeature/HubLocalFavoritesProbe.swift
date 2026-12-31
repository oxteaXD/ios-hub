// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppFeature 模块，只在调试构建里有内容：
// 给宿主的界面测试用的页面。上面是两个假画廊的爱心按钮（一个当作没登录，一个当作登录了），
// 下面是真的收藏页，没登录，从「全部」开始。

#if DEBUG
import AppModels
import ComposableArchitecture
import DetailFeature
import FavoritesFeature
import Foundation
import SwiftUI

struct HubLocalFavoritesProbeView: View {
    @State private var selfCheckResult = ""
    @State private var store = Store(initialState: FavoritesReducer.State()) { FavoritesReducer() }

    var body: some View {
        VStack(spacing: 8) {
            Text(verbatim: selfCheckResult)
                .font(.footnote)
                .accessibilityIdentifier("probe.localFavorites.selfCheck")
            HubFavoriteButtonProbe(gallery: Self.gallery(gid: "9100001", title: "本地收藏甲"), didLogin: false)
            HubFavoriteButtonProbe(gallery: Self.gallery(gid: "9100002", title: "本地收藏乙"), didLogin: true)
            FavoritesView(store: store, showsCategoryControls: true)
        }
        .padding(.top, 8)
        .task {
            // 上一次测试留下的先去掉。
            for gid in ["9100001", "9100002"] {
                try? HubLocalFavorites.shared.remove(gid)
            }
            selfCheckResult = HubLocalFavorites.selfCheck()
        }
    }

    private static func gallery(gid: String, title: String) -> Gallery {
        Gallery(
            gid: gid, token: "probe", title: title, rating: 4, tags: [], category: .doujinshi,
            uploader: "测试", pageCount: 32, postedDate: Date(timeIntervalSince1970: 1_700_000_000),
            coverURL: nil, galleryURL: nil
        )
    }
}
#endif
