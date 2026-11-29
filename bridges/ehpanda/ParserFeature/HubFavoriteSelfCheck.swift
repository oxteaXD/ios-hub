// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 ParserFeature 模块，只在调试构建里有内容：
// 界面测试用它确认「解析列表页时把收藏标记记下来」这条路是通的（见 patches/ehpanda/hub-favorite-mark.patch）。

#if DEBUG
import AppModels
import Foundation
import Kanna

public enum HubFavoriteSelfCheck {
    /// 拿两小段照着站点列表页写的页面过一遍解析，再看 `HubFavorites` 里记的对不对。
    ///
    /// 两页里是同样的两个画廊。第一页里甲的「发布时间」那一格带着收藏标记、乙没有；
    /// 第二页整页都不带标记，排行榜就是这样的。要确认的是：
    /// 带标记的被记上；没标记的不会被记上；后来在不带标记的页面里再遇到甲，记下的收藏不会被抹掉
    /// （早先会抹掉，进一次排行榜标记就没了）；明确知道取消了收藏时去得掉。
    ///
    /// 页面里没有任何真实内容。这两行缺封面、评分这些，解析不出画廊来，这里也不需要：只看收藏标记。
    /// 返回一句给界面测试读的结论，后面接着存盘那一侧的自检结论。
    @MainActor
    public static func run() async -> String {
        let favoritedGID = "9100001"
        let plainGID = "9100002"
        let favorites = HubFavorites.shared
        // 先都设成没收藏，这样最后的结果只可能是解析时记下来的。
        favorites.set(favoritedGID, isFavorited: false)
        favorites.set(plainGID, isFavorited: false)
        defer {
            favorites.set(favoritedGID, isFavorited: false)
            favorites.set(plainGID, isFavorited: false)
        }

        let favoriteMark = #"style="border-color:#f00;background-color:rgba(240,0,0,.1)" title="Favorites 1""#
        let markedPage = [
            row(gid: favoritedGID, attributes: favoriteMark, title: "甲"),
            row(gid: plainGID, attributes: "", title: "乙")
        ]
        guard parse(rows: markedPage) else {
            return "收藏标记自检：没能把测试用的页面读进来"
        }
        // 记录是转到主线程上排队做的，等它落地。
        await waitUntil { favorites.contains(favoritedGID) }
        let noted = favorites.contains(favoritedGID)
        let plainLeftAlone = !favorites.contains(plainGID)

        let unmarkedPage = [
            row(gid: favoritedGID, attributes: "", title: "甲"),
            row(gid: plainGID, attributes: "", title: "乙")
        ]
        guard parse(rows: unmarkedPage) else {
            return "收藏标记自检：没能把测试用的第二个页面读进来"
        }
        // 这里等的是「没有发生的事」：真有谁去抹的话，等这一会儿也该落地了。
        try? await Task.sleep(for: .milliseconds(400))
        let survived = favorites.contains(favoritedGID)

        HubFavorites.note(gid: favoritedGID, isFavorited: false)
        await waitUntil { !favorites.contains(favoritedGID) }
        let cleared = !favorites.contains(favoritedGID)

        let storage = await HubFavorites.storageSelfCheck()
        return "收藏标记自检：带标记的记上了=\(mark(noted))，没标记的没被记上=\(mark(plainLeftAlone))，"
            + "再遇到不带标记的页面没被抹掉=\(mark(survived))，明确取消之后去掉了=\(mark(cleared))；\(storage)"
    }

    /// 把几行拼成一页过一遍解析。页面读不进来时返回 false。
    private static func parse(rows: [String]) -> Bool {
        let page = """
        <html><body><table class="itg gltc">
        \(rows.joined(separator: "\n"))
        </table></body></html>
        """
        guard let document = try? Kanna.HTML(html: page, encoding: .utf8) else { return false }
        _ = try? Parser.parseGalleries(doc: document)
        return true
    }

    /// 列表页（紧凑排版）里的一行，只留下解析会去找的那几个元素。
    private static func row(gid: String, attributes: String, title: String) -> String {
        """
        <tr><td class="gl2c"><div><div \(attributes) onclick="popUp('about:blank',675,415)" \
        id="posted_\(gid)">2023-08-09 03:36</div></div></td>\
        <td class="gl3c glname"><div class="glink">\(title)</div></td></tr>
        """
    }

    /// 最多等一秒，等到条件成立。
    @MainActor
    private static func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<50 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func mark(_ flag: Bool) -> String {
        flag ? "是" : "否"
    }
}
#endif
