import Kingfisher
import SwiftUI

/// 设置：账号、阅读、显示、浏览历史、图片缓存。
struct NHSettingsView: View {
    @Bindable private var session = NHSession.shared
    @State private var showsLogin = false
    @State private var confirmsSignOut = false
    @State private var cacheSize: String?

    var body: some View {
        Form {
            Section {
                if session.isSignedIn {
                    LabeledContent("账号") {
                        Text(session.user?.username ?? "已登录")
                    }
                    .accessibilityIdentifier("nh.settings.user")
                    if let credential = session.credential {
                        LabeledContent("登录方式", value: credential.kindTitle)
                    }
                    Button("退出登录", role: .destructive) {
                        confirmsSignOut = true
                    }
                    .accessibilityIdentifier("nh.settings.signOut")
                } else {
                    Button {
                        showsLogin = true
                    } label: {
                        Label("登录 nhentai", systemImage: "person.crop.circle")
                    }
                    .accessibilityIdentifier("nh.settings.login")
                }
            } header: {
                Text("账号")
            } footer: {
                if let notice = session.notice, !session.isSignedIn {
                    Text(notice)
                } else if !session.isSignedIn {
                    Text("不登录也能浏览、搜索和看评论；收藏要登录。")
                }
            }

            Section("阅读") {
                Picker("翻页方式", selection: $session.readingMode) {
                    ForEach(NHReadingMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .accessibilityIdentifier("nh.settings.readingMode")
            }

            Section("显示") {
                Toggle("标题优先显示日文", isOn: $session.prefersJapaneseTitle)
            }

            Section {
                NavigationLink(value: NHRoute.subscriptions) {
                    LabeledContent {
                        Text("\(NHSubscriptions.shared.tags.count)")
                    } label: {
                        Label("订阅的作者", systemImage: "bell")
                    }
                }
                .accessibilityIdentifier("nh.settings.subscriptions")
                NavigationLink(value: NHRoute.history) {
                    Label("浏览历史", systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("nh.settings.history")

                Button {
                    Task {
                        NHImages.cache.clearMemoryCache()
                        await NHImages.cache.clearDiskCache()
                        await updateCacheSize()
                    }
                } label: {
                    LabeledContent("清除图片缓存") {
                        Text(cacheSize ?? "")
                    }
                }
            } footer: {
                Text("浏览历史和看到第几页只存在这台设备上。")
            }
        }
        .navigationTitle("设置")
        .task {
            await updateCacheSize()
        }
        .sheet(isPresented: $showsLogin) {
            NHLoginView()
        }
        .confirmationDialog("退出 nhentai 的登录？", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                session.signOut()
                NHWebLogin.clearWebData()
            }
        }
    }

    private func updateCacheSize() async {
        let bytes = (try? await NHImages.cache.diskStorageSize) ?? 0
        cacheSize = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
