// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppComponents 模块：「关注」页右上角铃铛打开的订阅列表。
// 打开它的地方由 patches/ehpanda/hub-my-tags.patch 改出来（WatchedView），数据在 AppModels 的 HubMyTags 里。

public import AppModels
import SFSafeSymbols
public import SwiftUI

/// 账号里订阅和屏蔽的全部标签，以及站点设置里屏蔽的上传者。
///
/// 点订阅的那一行：关掉列表，在「关注」里搜这个标签。左滑（从右往左）取消订阅、取消屏蔽；
/// 只用行尾那一侧的滑动操作，从左边缘往右滑还是返回。下拉从站点重新读一遍。
public struct HubMyTagsListView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsFailure = false
    @State private var failureMessage = ""

    private let translateAction: (String) -> TagTranslationLookup
    private let searchAction: (String) -> Void

    /// - Parameters:
    ///   - translateAction: 把「命名空间:标签」译成显示用的文字，和列表页用的是同一个。
    ///   - searchAction: 点了订阅的那一行，传回搜这个标签用的关键词。列表由调用的地方关掉。
    public init(
        translateAction: @escaping (String) -> TagTranslationLookup,
        searchAction: @escaping (String) -> Void
    ) {
        self.translateAction = translateAction
        self.searchAction = searchAction
    }

    private var myTags: HubMyTags { .shared }

    public var body: some View {
        NavigationStack {
            List {
                if myTags.refreshFailed {
                    Section {
                        Text(verbatim: "没能从站点读到最新的名单，下拉再试一次。")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    if myTags.watchedTags.isEmpty {
                        Text(verbatim: "还没有订阅的标签。在画廊详情页里长按标签就能订阅。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(myTags.watchedTags) { tag in
                        Button {
                            searchAction(HubTagName.searchKeyword(for: tag.name))
                        } label: {
                            row(tag, symbol: .bellFill, symbolColor: .hubFavoriteYellow)
                        }
                        .accessibilityIdentifier("hub.myTags.row.\(tag.name)")
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                unset(tag.name)
                            } label: {
                                Label { Text(verbatim: "取消订阅") } icon: { Image(systemSymbol: .bellSlash) }
                            }
                        }
                    }
                } header: {
                    Text(verbatim: "订阅")
                } footer: {
                    Text(verbatim: "订阅的标签出了新画廊，会出现在「关注」里。")
                }
                Section {
                    if myTags.hiddenTags.isEmpty {
                        Text(verbatim: "还没有屏蔽的标签。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(myTags.hiddenTags) { tag in
                        row(tag, symbol: .eyeSlash, symbolColor: .secondary)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("hub.myTags.row.\(tag.name)")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    unset(tag.name)
                                } label: {
                                    Label { Text(verbatim: "取消屏蔽") } icon: { Image(systemSymbol: .eye) }
                                }
                            }
                    }
                } header: {
                    Text(verbatim: "屏蔽")
                } footer: {
                    Text(verbatim: "屏蔽的标签不会出现在搜索结果里。排行榜和热门里也会去掉，要等它们刷新一次。")
                }
                Section {
                    if myTags.excludedUploaders.isEmpty {
                        Text(verbatim: "还没有屏蔽的上传者。在画廊详情页里长按上传者的名字就能屏蔽。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(myTags.excludedUploaders, id: \.self) { name in
                        uploaderRow(name)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("hub.myTags.uploader.\(name)")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    unsetUploader(name)
                                } label: {
                                    Label { Text(verbatim: "取消屏蔽") } icon: { Image(systemSymbol: .eye) }
                                }
                            }
                    }
                } header: {
                    Text(verbatim: "屏蔽的上传者")
                } footer: {
                    Text(verbatim: "存在站点设置的「屏蔽的上传者」里，和 EhPanda 设置页里那个名单是同一份。搜索、首页、关注里不会再出现他们的画廊，排行榜和热门要等刷新一次。这份名单跟着 EhPanda 自己的设置档，网页和别的 App 默认不跟着变。")
                }
            }
            .overlay {
                if myTags.isRefreshing, myTags.watchedTags.isEmpty, myTags.hiddenTags.isEmpty,
                   myTags.excludedUploaders.isEmpty {
                    ProgressView()
                }
            }
            .refreshable { await myTags.refresh(force: true) }
            .task { await myTags.refresh() }
            .alert(Text(verbatim: "没能改成"), isPresented: $showsFailure) {
                Button(role: .cancel) {} label: { Text(verbatim: "好") }
            } message: {
                Text(verbatim: failureMessage)
            }
            .navigationTitle(Text(verbatim: "我的标签"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label { Text(verbatim: "关闭") } icon: { Image(systemSymbol: .xmark) }
                    }
                }
            }
        }
    }

    /// 取消订阅或屏蔽。没改成就弹提示框说原因。
    private func unset(_ name: String) {
        Task {
            if let failure = await myTags.set(name, to: .none) {
                failureMessage = failure
                showsFailure = true
            }
        }
    }

    /// 把上传者移出站点设置里的「屏蔽的上传者」。没改成就弹提示框说原因。
    private func unsetUploader(_ name: String) {
        Task {
            if let failure = await myTags.setUploader(name, excluded: false) {
                failureMessage = failure
                showsFailure = true
            }
        }
    }

    private func uploaderRow(_ name: String) -> some View {
        HStack(spacing: 12) {
            Image(systemSymbol: .personCropCircleFillBadgeXmark)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .foregroundStyle(.primary)
        }
        .opacity(myTags.isUploaderPending(name) ? 0.4 : 1)
    }

    @ViewBuilder
    private func row(_ tag: HubUserTag, symbol: SFSymbol, symbolColor: Color) -> some View {
        let lookup = translateAction(tag.name)
        HStack(spacing: 12) {
            Image(systemSymbol: symbol)
                .foregroundStyle(symbolColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: lookup.text)
                    .foregroundStyle(.primary)
                if lookup.translation != nil {
                    Text(verbatim: tag.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .opacity(myTags.isPending(tag.name) ? 0.4 : 1)
    }
}
