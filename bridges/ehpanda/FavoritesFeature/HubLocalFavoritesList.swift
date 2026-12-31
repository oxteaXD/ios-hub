// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 FavoritesFeature 模块：收藏页选中「本地收藏」时的列表。
// 用它的地方（FavoritesView）由 patches/ehpanda/hub-local-favorites.patch 改出来。

import AppComponents
import AppModels
import ComposableArchitecture
import GalleryListComponents
import SFSafeSymbols
import SwiftUI
import TagTranslationFeature

/// 数据直接读 `HubLocalFavorites`，不联网、不用登录；在详情页收藏或取消之后，这里自己会跟着变。
/// 搜索框里打字就筛选，不用等按下搜索。
struct HubLocalFavoritesList: View {
    let store: StoreOf<FavoritesReducer>

    var body: some View {
        let favorites = HubLocalFavorites.shared
        let galleries = favorites.galleries(matching: store.keyword)
        GalleryList(
            displayMode: store.setting.galleryListPresentation[.favorites],
            showsGridRating: false,
            galleries: galleries,
            pageNumber: nil,
            loadingState: loadingState(hasNoMatch: galleries.isEmpty && !favorites.isEmpty),
            footerLoadingState: .idle,
            navigateAction: { store.send(.galleryTapped($0)) },
            readAction: { store.send(.openReading($0)) },
            translateAction: {
                store.tagTranslator.lookup(word: $0, returnOriginal: !store.setting.translateTags)
            },
            downloadBadges: store.downloadBadges
        )
        .accessibilityIdentifier("hub.localFavorites.list")
        // 这里全是已收藏的，不画收藏书签。
        .environment(\.hubShowsFavoriteRibbon, false)
        .overlay {
            if favorites.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text(verbatim: "还没有本地收藏")
                    } icon: {
                        Image(systemSymbol: .heart)
                    }
                } description: {
                    Text(verbatim: "在画廊详情页点爱心，选「本地收藏」")
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func loadingState(hasNoMatch: Bool) -> LoadingState {
        if store.readingRequestID != nil { return .loading }
        return hasNoMatch ? .failed(.notFound) : .idle
    }
}
