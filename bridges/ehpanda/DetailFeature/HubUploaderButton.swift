// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 DetailFeature 模块：详情页顶部上传者的名字。
// 用它的地方（HeaderSection）由 patches/ehpanda/hub-uploader-block.patch 改出来；界面测试的测试页
// （HubMyTagsProbeView）摆的也是它。
//
// 点它和原来一样，去搜这个上传者。长按多了「屏蔽上传者」「取消屏蔽上传者」，改的是站点设置（EhPanda 的设置档）
// 里的「屏蔽的上传者」，和 EhPanda 设置页里那个名单是同一份（见 AppModels 的 HubMyTags）。

import AppModels
import ComposableArchitecture
import CookieClient
import Dependencies
import HapticsClient
import SFSafeSymbols
import SwiftUI
import UIKit

struct HubUploaderButton: View {
    @SharedReader(.didLogin) private var didLogin: Bool
    @Dependency(\.hapticsClient) private var hapticsClient
    @State var showsFailure = false
    @State var failureMessage = ""

    let name: String
    let action: () -> Void

    private var myTags: HubMyTags { .shared }
    private var isExcluded: Bool { myTags.isUploaderExcluded(name) }
    /// 没有名字（比如画廊被上传者放弃了）就没什么可屏蔽的；没登录改不了站点设置。
    private var canChange: Bool {
        !HubExcludedUploaders.key(name).isEmpty && (didLogin || myTags.showsMenuWithoutLogin)
    }

    var body: some View {
        Button(action: action) {
            Text(verbatim: name)
                .strikethrough(isExcluded)
        }
        // 正在改的时候先变淡，改完再恢复；读屏时报出屏蔽的状态。
        .opacity(myTags.isUploaderPending(name) ? 0.4 : 1)
        .accessibilityValue(isExcluded ? "已屏蔽" : "")
        .contextMenu {
            if canChange {
                Button {
                    change(to: !isExcluded)
                } label: {
                    Label {
                        Text(verbatim: isExcluded ? "取消屏蔽上传者" : "屏蔽上传者")
                    } icon: {
                        Image(systemSymbol: isExcluded ? .eye : .eyeSlash)
                    }
                }
            }
        }
        .alert(Text(verbatim: "没能改成"), isPresented: $showsFailure) {
            Button(role: .cancel) {} label: { Text(verbatim: "好") }
        } message: {
            Text(verbatim: failureMessage)
        }
    }

    private func change(to excluded: Bool) {
        Task {
            if let failure = await myTags.setUploader(name, excluded: excluded) {
                hapticsClient.generateNotificationFeedback(.error)
                failureMessage = failure
                showsFailure = true
            } else {
                hapticsClient.generateNotificationFeedback(.success)
            }
        }
    }
}
