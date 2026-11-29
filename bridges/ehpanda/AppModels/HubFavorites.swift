// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppModels 模块，记的是「哪些画廊已经收藏了」。
// 往里记的地方由 patches/ehpanda/hub-favorite-mark.patch 改出来（列表页和详情页的解析、收藏和取消收藏的请求、
// 登录和退出登录），读它的是 AppComponents 里的 HubFavoriteRibbon（封面上的黄色书签）。

import Foundation
public import Observation

/// 已经知道「收藏了」的画廊。
///
/// 上游的列表数据（`Gallery`）里没有收藏状态，只有进了详情页才知道。这里把各处能确定下来的攒到一起，
/// 列表里就能给已收藏的画廊画上标记。
///
/// 怎么知道一个画廊「收藏了」：
/// - 列表页里，已收藏的画廊「发布时间」那一格会多一圈收藏夹颜色的边框；
/// - 详情页里的收藏按钮；
/// - 在这里点了收藏。
///
/// 怎么知道一个画廊「没收藏」，只认明确的几种：详情页里的收藏按钮、在这里取消了收藏、登录或退出登录。
/// **列表页里没有那圈边框不算数。** 不是每种列表页都带个人的收藏标记：排行榜的页面不跟个人设置走
/// （连显示模式都是固定的），登录过期时拿到的页面也没有标记。早先的做法是「没有边框就记成没收藏」，
/// 结果进一次排行榜，榜上那些画廊在别处记下的收藏就全被抹掉，回到首页标记也跟着消失。
///
/// 记录存在本机，下次打开还在：排行榜这类自己不带标记的页面，靠的就是以前在收藏夹、详情页里记下的。
/// 代价是在别的设备或网页上取消的收藏，这里要等进了那个画廊的详情页才会知道。
@MainActor
@Observable
public final class HubFavorites {
    public static let shared = HubFavorites(defaults: .standard, key: "hub.ehpanda.favoritedGIDs")

    private var favoritedGIDs: Set<String>

    private let defaults: UserDefaults
    private let key: String
    /// 攒着还没写进存储的那一次保存。
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init(defaults: UserDefaults, key: String) {
        self.defaults = defaults
        self.key = key
        favoritedGIDs = Set(defaults.stringArray(forKey: key) ?? [])
    }

    public func contains(_ gid: String) -> Bool {
        favoritedGIDs.contains(gid)
    }

    public func set(_ gid: String, isFavorited: Bool) {
        // 没变就不动，免得读过它的界面白白重画一遍。
        guard favoritedGIDs.contains(gid) != isFavorited else { return }
        if isFavorited {
            favoritedGIDs.insert(gid)
            // 解析一页会连着记下几十个，攒到一起只写一次。
            saveSoon()
        } else {
            favoritedGIDs.remove(gid)
            // 去掉的马上写：晚一步、App 又正好被关掉的话，下次打开标记还在。
            saveNow()
        }
    }

    /// 全部忘掉。登录、退出登录时用：换了账号，上一个账号的收藏不能留着。
    public func removeAll() {
        guard !favoritedGIDs.isEmpty else { return }
        favoritedGIDs.removeAll()
        saveNow()
    }

    private func saveSoon() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        if favoritedGIDs.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(Array(favoritedGIDs), forKey: key)
        }
    }
}

extension HubFavorites {
    /// 记下一个画廊有没有被收藏。只在确实知道的时候调用：详情页，收藏或取消收藏成功之后。
    /// 解析和请求都在后台做，所以这个方法从哪个线程调用都可以。
    public nonisolated static func note(gid: String, isFavorited: Bool) {
        Task { @MainActor in
            shared.set(gid, isFavorited: isFavorited)
        }
    }

    /// 从列表页的一个元素里认出收藏标记，有的话记下来。
    ///
    /// 列表页里每个画廊都有一格「发布时间」，它的 id 是 `posted_<画廊编号>`（带悬浮预览的排版另有一份
    /// `postedpop_<画廊编号>`）。画廊已经收藏时，这一格带着 `style="border-color:…"`（收藏夹的颜色）。
    /// 没有这个标记时什么都不做，原因见上面类型的说明。
    /// 不是这一格的元素传进来会被直接忽略，调用的地方不用自己先挑。
    public nonisolated static func noteListCell(id: String?, style: String?) {
        guard let id, style?.contains("border-color") == true else { return }
        for prefix in ["posted_", "postedpop_"] where id.hasPrefix(prefix) {
            let gid = id.dropFirst(prefix.count)
            guard !gid.isEmpty, gid.allSatisfy({ $0.isASCII && $0.isNumber }) else { return }
            note(gid: String(gid), isFavorited: true)
            return
        }
    }

    /// 全部忘掉（登录、退出登录时）。从哪个线程调用都可以。
    public nonisolated static func forgetAll() {
        Task { @MainActor in
            shared.removeAll()
        }
    }
}

#if DEBUG
extension HubFavorites {
    /// 存盘的自检，给界面测试用：拿一份单独的存储走一遍「记下、去掉、全部忘掉」，
    /// 每一步之后都从存储里重新读一份出来，看读到的对不对。返回一句结论。
    public static func storageSelfCheck() async -> String {
        let suite = "hub.ehpanda.favorites.selfcheck"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return "存盘：没能建出测试用的存储"
        }
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "gids"
        func reloaded() -> HubFavorites {
            HubFavorites(defaults: defaults, key: key)
        }

        let favorites = HubFavorites(defaults: defaults, key: key)
        favorites.set("1", isFavorited: true)
        favorites.set("2", isFavorited: true)
        // 记下的是攒着写的，等它落进存储。
        var attempts = 0
        while !reloaded().contains("2"), attempts < 50 {
            attempts += 1
            try? await Task.sleep(for: .milliseconds(20))
        }
        var copy = reloaded()
        let kept = copy.contains("1") && copy.contains("2")

        favorites.set("2", isFavorited: false)
        copy = reloaded()
        let removed = copy.contains("1") && !copy.contains("2")

        favorites.removeAll()
        copy = reloaded()
        let cleared = !copy.contains("1") && !copy.contains("2")

        return "存盘：记下的重新读得出来=\(mark(kept))，去掉的读不到了=\(mark(removed))，"
            + "全部忘掉之后是空的=\(mark(cleared))"
    }

    private static func mark(_ flag: Bool) -> String {
        flag ? "是" : "否"
    }
}
#endif
