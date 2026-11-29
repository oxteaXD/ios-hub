#if DEBUG
import Foundation
import SwiftUI

// 只在调试构建里有：给界面测试用的假接口和自检。真的接口要登录，云端测不了，
// 所以用一份假数据把「登录 → 首页 → 列表 → 详情 → 阅读」走一遍；请求签名则拿几组固定的输入，和记下的答案对。
// 入口在 `HubProbe`（启动参数 `-hub.probe bikaFlow` / `bikaSignature`）。

enum BikaProbe {
    private static var hasEnteredFlow = false

    /// 用假数据从登录页开始。状态只放在内存里，不碰保存着的登录令牌、设置和历史。
    static func flow() -> AnyView {
        // 宿主的根视图可能被重建，这里只在第一次把状态换成假的，之后不再重置。
        if !hasEnteredFlow {
            hasEnteredFlow = true
            BikaSession.shared.enterProbeMode(service: BikaMockService(), signedIn: false)
            BikaHistory.shared.enterProbeMode()
        }
        return AnyView(BikaRootView().tint(BikaModule.accent))
    }

    /// 请求签名的自检页。
    static func signature() -> AnyView {
        AnyView(BikaSignatureProbeView())
    }
}

// MARK: - 假接口

/// 一份假的哔咔接口。里面没有任何真实内容：漫画叫「测试漫画 1」「测试漫画 2」……图片都是空的。
/// 每个请求都故意慢一点，让「正在取」的状态也走到。
final class BikaMockService: BikaService {
    static let account = "probe"
    static let password = "probe"
    /// 列表一页 20 本，一共 3 页。
    static let comicsPerPage = 20
    static let comicPages = 3
    /// 一话的图片一页 4 张，一共 3 页。
    static let picturesPerPage = 4
    static let picturePages = 3

    private var favourites: Set<String> = []
    private var liked: Set<String> = []
    private var hasPunched = false

    private func delay() async throws {
        try await Task.sleep(for: .milliseconds(150))
    }

    private static func comic(_ number: Int) -> BikaComic {
        BikaComic(
            id: "mock-\(number)", title: "测试漫画 \(number)", author: "测试作者",
            categories: ["测试分类甲"], tags: ["标签一", "标签二"],
            pagesCount: picturesPerPage * picturePages * 2, epsCount: 2,
            finished: number.isMultiple(of: 2), likesCount: 100 + number,
            summary: "这是一段测试用的简介，没有实际内容。"
        )
    }

    private static func number(from comicID: String) -> Int {
        Int(comicID.replacingOccurrences(of: "mock-", with: "")) ?? 0
    }

    func signIn(account: String, password: String) async throws -> String {
        try await delay()
        guard account == Self.account, password == Self.password else {
            throw BikaError.server(status: 400, code: "1004", message: "invalid email or password", detail: nil)
        }
        return "probe-token"
    }

    func profile() async throws -> BikaUser {
        try await delay()
        return BikaUser(id: "mock-user", name: "测试用户", title: "萌新", level: 3, isPunched: hasPunched)
    }

    func punchIn() async throws -> Bool {
        try await delay()
        let isNew = !hasPunched
        hasPunched = true
        return isNew
    }

    func categories() async throws -> [BikaCategory] {
        try await delay()
        return ["甲", "乙", "丙"].enumerated().map { index, name in
            BikaCategory(id: "mock-category-\(index + 1)", title: "测试分类\(name)")
        }
    }

    func keywords() async throws -> [String] {
        try await delay()
        return ["测试词一", "测试词二"]
    }

    func comics(_ query: BikaComicQuery, sort: BikaSort, page: Int) async throws -> BikaPage<BikaComic> {
        try await delay()
        switch query.kind {
        case .random:
            return BikaPage(docs: (1...5).map { Self.comic(500 + $0) })
        case .favourites:
            let docs = favourites.map { Self.number(from: $0) }.sorted().map { Self.comic($0) }
            return BikaPage(docs: docs)
        default:
            let start = (page - 1) * Self.comicsPerPage
            let docs = (1...Self.comicsPerPage).map { Self.comic(start + $0) }
            return BikaPage(
                docs: docs, page: page, pages: Self.comicPages, total: Self.comicsPerPage * Self.comicPages
            )
        }
    }

    func leaderboard(_ range: BikaRankRange) async throws -> [BikaComic] {
        try await delay()
        return (1...5).map { Self.comic(700 + $0) }
    }

    func knightLeaderboard() async throws -> [BikaUser] {
        try await delay()
        return (1...3).map { BikaUser(id: "mock-knight-\($0)", name: "测试骑士 \($0)", title: "骑士", level: 9) }
    }

    func comic(id: String) async throws -> BikaComic {
        try await delay()
        var comic = Self.comic(Self.number(from: id))
        comic.isFavourite = favourites.contains(id)
        comic.isLiked = liked.contains(id)
        comic.commentsCount = 4
        return comic
    }

    func recommendations(comicID: String) async throws -> [BikaComic] {
        try await delay()
        return [Self.comic(901), Self.comic(902)]
    }

    func episodes(comicID: String, page: Int) async throws -> BikaPage<BikaEpisode> {
        try await delay()
        // 和真的接口一样，新的一话排在前面。
        return BikaPage(docs: [
            BikaEpisode(id: "\(comicID)-episode-2", title: "第二话", order: 2),
            BikaEpisode(id: "\(comicID)-episode-1", title: "第一话", order: 1),
        ])
    }

    func pictures(comicID: String, order: Int, page: Int) async throws -> BikaPage<BikaPicture> {
        try await delay()
        let start = (page - 1) * Self.picturesPerPage
        let docs = (0..<Self.picturesPerPage).map { BikaPicture(id: "\(comicID)-\(order)-\(start + $0)") }
        return BikaPage(
            docs: docs, page: page, pages: Self.picturePages, total: Self.picturesPerPage * Self.picturePages
        )
    }

    func toggleFavourite(comicID: String) async throws -> Bool {
        try await delay()
        if favourites.remove(comicID) != nil {
            return false
        }
        favourites.insert(comicID)
        return true
    }

    func toggleLike(comicID: String) async throws -> Bool {
        try await delay()
        if liked.remove(comicID) != nil {
            return false
        }
        liked.insert(comicID)
        return true
    }

    func comments(comicID: String, page: Int) async throws -> (top: [BikaComment], page: BikaPage<BikaComment>) {
        try await delay()
        let user = BikaUser(id: "mock-user-2", name: "测试读者", level: 2)
        let top = [BikaComment(id: "mock-comment-top", content: "这是一条置顶的测试评论。", user: user, isTop: true)]
        let docs = (1...3).map { BikaComment(id: "mock-comment-\($0)", content: "测试评论 \($0)", user: user) }
        return (top, BikaPage(docs: docs))
    }
}

// MARK: - 请求签名的自检

enum BikaSignatureCheck {
    /// 一组固定的输入和它的答案。`moment` 带着小数，连同「时间四舍五入成整数秒」这一步一起对。
    private struct Answer {
        let path: String
        let method: String
        let moment: TimeInterval
        let nonce: String
        let channel: String
        let imageQuality: String
        let token: String?
        let time: String
        let signature: String
    }

    private static let answers = [
        Answer(
            path: "auth/sign-in", method: "POST", moment: 1_700_000_000.4,
            nonce: "0123456789abcdef0123456789abcdef", channel: "1", imageQuality: "original", token: nil,
            time: "1700000000",
            signature: "76ee79364bce0cbac8a3315df284361ed7ac4279060d9095294e298f8b711fe8"
        ),
        Answer(
            path: "comics?page=2&s=ld&c=%E5%85%A8%E5%BD%A9", method: "GET", moment: 1_700_001_000.6,
            nonce: "fedcba9876543210fedcba9876543210", channel: "2", imageQuality: "high", token: "probe-token",
            time: "1700001001",
            signature: "cbe72f214a7e578740f8fb8c17d281a17dac555f02de46ba600d16c7d7610597"
        ),
        Answer(
            path: "comics/5822a6e3ad7ede654696e482/order/1/pages?page=3", method: "GET", moment: 1_700_002_000.25,
            nonce: "00112233445566778899aabbccddeeff", channel: "3", imageQuality: "low", token: "probe-token",
            time: "1700002000",
            signature: "9a9a21fe31a860b6e4aacf6c0c523f1bbe48a871204085a323f275db90e86eb6"
        ),
    ]

    /// 拿几组固定的输入算请求头，和记下的答案逐项比较。返回一句给界面测试读的结论。
    ///
    /// 答案的来历：上游客户端的代码还在安装包里的时候，拿它的实现和这里的实现对同样的输入各算一遍，
    /// 包括签名在内每一项都一样（2026-11-27）。它去掉之后没有东西可对了，就把同一个算法用 Python 标准库
    /// 算出来的签名记在这里，请求头的其余各项照当时对过的样子另写一份。
    /// 以后这里的实现要是被改动了，算出来的就对不上这几组答案。
    static func run() -> String {
        var lines: [String] = []

        // 一、文字的编码。只有文字和空格时，应当和系统给查询串编码的结果一样（上游用的就是系统的）。
        let sample = "全彩 Love Live"
        let system = sample.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        lines.append("文字编码和系统的一样：\(BikaAPI.encode(sample) == system ? "是" : "否")")

        // 二、请求头。
        var mismatches: [String] = []
        for (index, answer) in answers.enumerated() {
            let mine = BikaAPI.headers(
                path: answer.path, method: answer.method, time: Date(timeIntervalSince1970: answer.moment),
                nonce: answer.nonce, channel: answer.channel, imageQuality: answer.imageQuality, token: answer.token
            )
            var expected = [
                "api-key": "C69BAF41DA5ABD1FFEDC6D2FEA56B",
                "accept": "application/vnd.picacomic.com.v1+json",
                "app-channel": answer.channel,
                "time": answer.time,
                "nonce": answer.nonce,
                "signature": answer.signature,
                "app-version": "2.2.1.3.3.4",
                "app-platform": "android",
                "app-build-version": "45",
                "Content-Type": "application/json; charset=UTF-8",
                "User-Agent": "okhttp/3.8.1",
                "image-quality": answer.imageQuality,
                "accept-encoding": "gzip",
            ]
            if let token = answer.token {
                expected["authorization"] = token
            }
            // 设备标识每次启动随机生成，只看它在不在。
            if mine["app-uuid"]?.isEmpty != false {
                mismatches.append("第 \(index + 1) 组没有 app-uuid")
            }
            // 只报是哪一项不一样，不把值写出来。
            let names = Set(expected.keys).union(mine.keys).subtracting(["app-uuid"])
            for name in names.sorted() where expected[name] != mine[name] {
                mismatches.append("第 \(index + 1) 组的 \(name)")
            }
        }
        if mismatches.isEmpty {
            lines.append("请求头和记下的答案：\(answers.count) 组全部一样（含签名）")
        } else {
            lines.append("请求头和记下的答案不一样的地方：" + mismatches.joined(separator: "、"))
        }
        return lines.joined(separator: "；")
    }
}

private struct BikaSignatureProbeView: View {
    @State private var result = ""

    var body: some View {
        ScrollView {
            Text(verbatim: result)
                .font(.footnote)
                .padding()
                .accessibilityIdentifier("probe.bika.signature")
        }
        .task {
            result = BikaSignatureCheck.run()
        }
    }
}
#endif
