// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 DetailFeature 模块：详情页顶部的爱心按钮。
// 用它的地方（HeaderSection）由 patches/ehpanda/hub-local-favorites.patch 改出来，样式照上游原来的按钮。

public import AppModels
import Dependencies
import HapticsClient
import SFSafeSymbols
public import SwiftUI

/// 点爱心弹出菜单：第一行是本地收藏，下面是网站的收藏夹；已经收藏的那一边换成取消。两边互不影响。
struct HubFavoriteButton: View {
    @Dependency(\.hapticsClient) private var hapticsClient
    @State var showsFailure = false
    @State var failureMessage = ""

    let gallery: Gallery
    let detail: GalleryDetail
    let tags: [GalleryTag]
    /// 没登录时网站的收藏夹用不了，菜单里只有本地收藏。
    let didLogin: Bool
    let user: User
    let iconFont: Font
    let iconSize: CGFloat
    let favorAction: (Int) -> Void
    let unfavorAction: () -> Void

    private var isLocal: Bool { HubLocalFavorites.shared.contains(gallery.gid) }
    private var isFavorited: Bool { isLocal || detail.isFavorited }

    var body: some View {
        Menu {
            Section {
                Button {
                    setLocal(!isLocal)
                } label: {
                    Text(verbatim: isLocal ? "取消本地收藏" : "本地收藏")
                }
            }
            if didLogin {
                Section {
                    if detail.isFavorited {
                        Button(action: unfavorAction) {
                            Text(verbatim: "取消网站收藏")
                        }
                    } else {
                        ForEach(0..<10, id: \.self) { index in
                            Button(user.getFavoriteCategory(index: index)) { favorAction(index) }
                        }
                    }
                }
            }
        } label: {
            Image(systemSymbol: isFavorited ? .heartFill : .heart)
                .font(iconFont)
                .frame(width: iconSize, height: iconSize)
        }
        // 菜单往上弹的时候系统会把顺序倒过来，这里固定住，本地收藏始终在第一行。
        .menuOrder(.fixed)
        .buttonStyle(.glass(.regular.interactive()))
        .buttonBorderShape(.circle)
        .tint(.accentColor)
        .disabled(gallery.gid.isEmpty)
        .accessibilityLabel(Text(verbatim: "收藏"))
        .accessibilityValue(Text(verbatim: isFavorited ? "已收藏" : "未收藏"))
        .alert(Text(verbatim: "没能改成"), isPresented: $showsFailure) {
            Button(role: .cancel) {} label: { Text(verbatim: "好") }
        } message: {
            Text(verbatim: failureMessage)
        }
    }

    private func setLocal(_ isFavorited: Bool) {
        do {
            if isFavorited {
                try HubLocalFavorites.shared.add(.init(gallery: gallery, detail: detail, tags: tags))
            } else {
                try HubLocalFavorites.shared.remove(gallery.gid)
            }
            hapticsClient.generateNotificationFeedback(.success)
        } catch {
            hapticsClient.generateNotificationFeedback(.error)
            failureMessage = error.localizedDescription
            showsFailure = true
        }
    }
}

#if DEBUG
/// 给界面测试用的一行：一个假画廊的爱心按钮。网站那一边不联网，点了只改这一行自己的状态。
public struct HubFavoriteButtonProbe: View {
    private let gallery: Gallery
    private let didLogin: Bool
    @State private var siteFolder: Int?

    public init(gallery: Gallery, didLogin: Bool) {
        self.gallery = gallery
        self.didLogin = didLogin
    }

    public var body: some View {
        HStack {
            HubFavoriteButton(
                gallery: gallery, detail: detail, tags: [], didLogin: didLogin,
                user: User(favoriteCategories: [0: "测试收藏夹零"]),
                iconFont: .callout, iconSize: 32,
                favorAction: { siteFolder = $0 }, unfavorAction: { siteFolder = nil }
            )
            .accessibilityIdentifier("probe.localFavorites.heart.\(gallery.gid)")
            Text(verbatim: siteFolder.map { "网站收藏夹 \($0)" } ?? "网站没收藏")
                .font(.footnote)
                .accessibilityIdentifier("probe.localFavorites.site.\(gallery.gid)")
            Spacer()
        }
    }

    private var detail: GalleryDetail {
        var detail = GalleryDetail.empty
        detail.isFavorited = siteFolder != nil
        return detail
    }
}
#endif
