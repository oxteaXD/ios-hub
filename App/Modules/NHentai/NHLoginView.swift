import SwiftUI
import WebKit

/// 登录页：在应用里打开 nhentai 的网页登录。
///
/// 新版接口的登录要先过 Cloudflare 的人机验证，再在本机算一道题，应用自己发登录请求做不到，
/// 所以让网页自己去登录：网页登录成功后，会把登录令牌存在它的本地存储或者 Cookie 里，
/// 这边隔一会儿去网页里找一遍，找到像令牌的东西就拿它向接口要一次自己的资料，要得到就算登录成功。
///
/// 网页具体把令牌存在哪儿、叫什么名字，云端测不了（要真的登录），所以找的时候不认名字，只认样子；
/// 实在找不到的话，可以改用在网站设置里生成的 API Key 登录。
struct NHLoginView: View {
    @Environment(\.dismiss) private var dismiss
    private let session = NHSession.shared

    @State private var usesAPIKey = false
    @State private var webStatus = NHWebLoginStatus.waiting
    @State private var checkTrigger = 0

    @State private var apiKey = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if usesAPIKey {
                    apiKeyForm
                } else {
                    webLogin
                }
            }
            .navigationTitle("登录 nhentai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(usesAPIKey ? "网页登录" : "用 API Key") {
                        errorMessage = nil
                        usesAPIKey.toggle()
                    }
                    .accessibilityIdentifier("nh.login.switch")
                }
            }
        }
        .onAppear {
            #if DEBUG
            // 界面测试用假数据时不打开真的网页。
            if session.isProbe {
                usesAPIKey = true
            }
            #endif
        }
        .onChange(of: session.isSignedIn) { _, signedIn in
            if signedIn {
                dismiss()
            }
        }
    }

    // MARK: 网页登录

    private var webLogin: some View {
        NHWebLoginPage(status: $webStatus, checkTrigger: checkTrigger)
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    if webStatus == .checking {
                        ProgressView()
                    }
                    Text(webStatus.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("我已登录") {
                        checkTrigger += 1
                    }
                    .buttonStyle(.bordered)
                    .disabled(webStatus == .checking)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
    }

    // MARK: API Key

    private var apiKeyForm: some View {
        Form {
            Section {
                SecureField("API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { signInWithKey() }
                    .accessibilityIdentifier("nh.login.apiKey")
            } footer: {
                Text("在 nhentai 网页上登录后，到「设置」里的 API Keys 一栏生成一个，复制过来。API Key 只存在这台设备上。")
            }

            Section {
                Button {
                    signInWithKey()
                } label: {
                    HStack {
                        Text("登录")
                        if isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
                .accessibilityIdentifier("nh.login.submit")
            } footer: {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("nh.login.error")
                }
            }
        }
    }

    private func signInWithKey() {
        var key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        // 有人会连前面的「Key 」一起复制过来。
        if key.lowercased().hasPrefix("key ") {
            key = String(key.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        }
        guard !key.isEmpty, !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await session.signIn(with: .apiKey(key))
            } catch is CancellationError {
            } catch NHError.unauthorized {
                errorMessage = "这个 API Key 不对，或者已经被撤销了"
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

// MARK: - 网页

nonisolated enum NHWebLoginStatus: Equatable, Sendable {
    case waiting
    case checking
    case notFound

    var message: String {
        switch self {
        case .waiting: "在上面的网页里登录，登录成功后会自动回到这里。"
        case .checking: "正在确认登录状态……"
        case .notFound: "还没有找到登录状态。确认已经登录了，再点「我已登录」；还不行的话可以改用 API Key。"
        }
    }
}

/// 打开 nhentai 登录页的网页，定时在网页的本地存储和 Cookie 里找登录令牌。
private struct NHWebLoginPage: UIViewRepresentable {
    @Binding var status: NHWebLoginStatus
    /// 每加一，立刻找一遍（「我已登录」按钮）。
    let checkTrigger: Int

    func makeCoordinator() -> NHWebLogin {
        NHWebLogin()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // 用系统默认的网页数据：Cloudflare 的验证结果和登录状态留着，下次不用再验证。
        configuration.websiteDataStore = .default()
        // 让网页把它当成 Safari，Cloudflare 对认不出来的浏览器更严。
        configuration.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.attach(webView) { newStatus in
            status = newStatus
        }
        if let url = URL(string: NHAPI.site + "/login/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.manualCheck(trigger: checkTrigger)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: NHWebLogin) {
        coordinator.stop()
    }
}

/// 在网页里找登录令牌、拿去验证的那一部分。
final class NHWebLogin: NSObject, WKNavigationDelegate {
    private weak var webView: WKWebView?
    private var report: ((NHWebLoginStatus) -> Void)?
    private var timer: Timer?
    private var isChecking = false
    private var lastTrigger = 0
    /// 上一次找到的那些候选。没变的话不再拿去验证，免得反复请求接口。
    private var lastFingerprint: Set<String> = []

    func attach(_ webView: WKWebView, report: @escaping (NHWebLoginStatus) -> Void) {
        self.webView = webView
        self.report = report
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.check(manual: false)
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func manualCheck(trigger: Int) {
        guard trigger != lastTrigger else { return }
        lastTrigger = trigger
        check(manual: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        check(manual: false)
    }

    private func check(manual: Bool) {
        guard !isChecking, let webView, !NHSession.shared.isSignedIn else { return }
        isChecking = true
        if manual {
            report?(.checking)
        }
        Task {
            let found = await Self.collect(from: webView)
            let fingerprint = Set(found.map { "\($0.name)=\($0.value)" })
            var signedIn = false
            if manual || fingerprint != lastFingerprint {
                lastFingerprint = fingerprint
                signedIn = await tryCandidates(found, includeCookies: manual)
            }
            isChecking = false
            if manual, !signedIn {
                report?(.notFound)
            }
        }
    }

    /// 拿找到的候选一个个去向接口要自己的资料，要得到就算登录成功。
    private func tryCandidates(_ found: [NHWebValue], includeCookies: Bool) async -> Bool {
        let session = NHSession.shared
        let tokens = Self.tokenCandidates(in: found)
        let refresh = tokens.first { $0.name.lowercased().contains("refresh") }?.value
        // 名字里带 refresh 的是换新用的，排在最后试。
        let ordered = tokens.filter { !$0.name.lowercased().contains("refresh") } + tokens.filter { $0.name.lowercased().contains("refresh") }
        for candidate in ordered.prefix(6) {
            if (try? await session.signIn(with: .user(access: candidate.value, refresh: candidate.value == refresh ? nil : refresh))) != nil {
                return true
            }
        }
        // 找不到令牌时，看看接口认不认网页的 Cookie。这一步只在点了「我已登录」时做。
        let cookies = found.filter { $0.source == .cookie }
        if includeCookies, !cookies.isEmpty {
            let header = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            if (try? await session.signIn(with: .cookies(header))) != nil {
                return true
            }
        }
        return false
    }

    // MARK: 在网页里找

    private static let storageScript = """
        (function () {
          var result = [];
          function dump(storage, source) {
            try {
              for (var i = 0; i < storage.length; i++) {
                var key = storage.key(i);
                result.push([source, key, String(storage.getItem(key))]);
              }
            } catch (e) {}
          }
          dump(window.localStorage, "local");
          dump(window.sessionStorage, "session");
          return JSON.stringify(result);
        })()
        """

    /// 网页本地存储里的每一项，和 nhentai 的每个 Cookie（包括网页脚本读不到的那些）。
    private static func collect(from webView: WKWebView) async -> [NHWebValue] {
        var values: [NHWebValue] = []

        let json: String? = await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(storageScript) { result, _ in
                continuation.resume(returning: result as? String)
            }
        }
        if let json, let data = json.data(using: .utf8),
           let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]] {
            for row in rows where row.count == 3 {
                values.append(NHWebValue(source: .storage, name: row[1], value: row[2]))
            }
        }

        let cookies: [(String, String, String)] = await withCheckedContinuation { continuation in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies.map { ($0.name, $0.value, $0.domain) })
            }
        }
        for (name, value, domain) in cookies where domain.contains("nhentai") {
            values.append(NHWebValue(source: .cookie, name: name, value: value))
        }
        return values
    }

    /// 从网页存的东西里挑出像令牌的：JWT 的样子（三段用点隔开、以 eyJ 开头），
    /// 或者名字里带 token、access、auth 的一长串。存的值本身是 JSON 的话，往里面找。
    nonisolated static func tokenCandidates(in values: [NHWebValue]) -> [NHWebValue] {
        var result: [NHWebValue] = []
        var seen = Set<String>()

        func add(_ name: String, _ value: String) {
            var token = value.trimmingCharacters(in: .whitespacesAndNewlines)
            token = token.removingPercentEncoding ?? token
            if token.lowercased().hasPrefix("bearer ") || token.lowercased().hasPrefix("user ") {
                token = String(token.split(separator: " ", maxSplits: 1).last ?? "")
            }
            guard token.count >= 20, token.count <= 4096,
                  !token.contains(" "), !token.contains("\""), !token.hasPrefix("{"), !token.hasPrefix("["),
                  seen.insert(token).inserted else { return }
            result.append(NHWebValue(source: .storage, name: name, value: token))
        }

        func visit(_ name: String, _ object: Any) {
            if let text = object as? String {
                // 存的是 JSON 的话往里面找，这样能用上里面各项自己的名字（分得出哪个是换新用的）。
                if let data = text.data(using: .utf8),
                   let nested = try? JSONSerialization.jsonObject(with: data),
                   nested is [String: Any] || nested is [Any] {
                    visit(name, nested)
                    return
                }
                for match in text.matches(of: #/eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+/#) {
                    add(name, String(match.output))
                }
                let lower = name.lowercased()
                if lower.contains("token") || lower.contains("access") || lower.contains("auth") {
                    add(name, text)
                }
            } else if let dictionary = object as? [String: Any] {
                for (key, value) in dictionary {
                    visit(key, value)
                }
            } else if let list = object as? [Any] {
                for item in list {
                    visit(name, item)
                }
            }
        }

        for value in values {
            visit(value.name, value.value)
        }
        return result
    }

    /// 退出登录时把网页留下的 nhentai 数据（Cookie、本地存储）清掉，下次网页登录从头来。
    static func clearWebData() {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let mine = records.filter { $0.displayName.contains("nhentai") }
            store.removeData(ofTypes: types, for: mine) {}
        }
    }
}

/// 网页里存着的一项。
nonisolated struct NHWebValue: Hashable, Sendable {
    nonisolated enum Source: Hashable, Sendable {
        case storage
        case cookie
    }

    var source: Source
    var name: String
    var value: String
}
