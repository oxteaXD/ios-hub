// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 DetailFeature 模块，只在调试构建里有内容：
// 给宿主的界面测试用的页面，摆出详情页里那一节标签（两个假标签）和上传者的名字（一个假上传者），
// 接上假站点（HubFakeMyTagsSite），测试长按菜单里的「订阅」「屏蔽」「屏蔽上传者」、标签和名字上的标记，
// 以及「我的标签」列表。
// 不设假的登录 cookie（会影响别的测试），而是打开 HubMyTags 的探针开关，让没登录也显示这两项菜单。

#if DEBUG
import AppComponents
import AppModels
public import SwiftUI

public struct HubMyTagsProbeView: View {
    private let selfCheck: @MainActor () async -> String

    @State private var selfCheckResult = ""
    @State private var isReady = false
    @State private var showsList = false
    @State private var lastSearch = ""

    /// - Parameter selfCheck: 解析、请求那一侧的自检（在 NetworkingFeature 里），由调用的地方传进来。
    public init(selfCheck: @escaping @MainActor () async -> String) {
        self.selfCheck = selfCheck
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 界面测试靠这几行字知道自检的结论、页面准备好了没有、列表里点了哪个标签。
                    Group {
                        Text(verbatim: selfCheckResult)
                            .accessibilityIdentifier("probe.myTags.selfCheck")
                        Text(verbatim: isReady ? "已就绪" : "准备中")
                            .accessibilityIdentifier("probe.myTags.state")
                        Text(verbatim: lastSearch.isEmpty ? "还没搜过" : "搜索：\(lastSearch)")
                            .accessibilityIdentifier("probe.myTags.lastSearch")
                    }
                    .font(.footnote)
                    .padding(.horizontal, 20)

                    Button {
                        showsList = true
                    } label: {
                        Text(verbatim: "打开我的标签")
                    }
                    .accessibilityIdentifier("probe.myTags.openList")
                    .padding(.horizontal, 20)

                    if isReady {
                        TagsSection(
                            tags: Self.tags,
                            showsImages: false,
                            voteTagAction: { _, _ in },
                            navigateSearchAction: { _, _ in },
                            navigateTagDetailAction: { _ in },
                            translateAction: { .init(text: $0, translation: nil) }
                        )
                        // 详情页顶部上传者的名字，样式照 HeaderSection 里那样。
                        HubUploaderButton(name: "hub probe uploader", action: {})
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle(Text(verbatim: "订阅和屏蔽"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showsList) {
            HubMyTagsListView(
                translateAction: { .init(text: $0, translation: nil) },
                searchAction: { keyword in
                    showsList = false
                    lastSearch = keyword
                }
            )
        }
        .task {
            let myTags = HubMyTags.shared
            myTags.removeAll()
            // 每个请求等一会儿，测试才看得到「改的时候变淡」，也更像真站点。
            myTags.backend = HubFakeMyTagsSite(delay: .milliseconds(600))
            myTags.showsMenuWithoutLogin = true
            selfCheckResult = await selfCheck()
            isReady = true
        }
    }

    private static let tags = [
        GalleryTag(rawNamespace: "female", contents: [
            GalleryTag.Content(rawNamespace: "female", text: "hub probe one", isVotedUp: false, isVotedDown: false),
            GalleryTag.Content(rawNamespace: "female", text: "hub probe two", isVotedUp: false, isVotedDown: false)
        ])
    ]
}
#endif
