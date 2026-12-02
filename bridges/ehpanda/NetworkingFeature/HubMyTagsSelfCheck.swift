// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 NetworkingFeature 模块，只在调试构建里有内容：
// 「我的标签」的自检，界面测试的测试页一打开就跑。真站点要登录，测试到不了，这里拿照着站点结构写的页面
// 和写好的答案来对：解析读得对不对、交给站点的表单一字不差、几种标签写法认不认得出是同一个。

#if DEBUG
import AppModels
import Foundation

public enum HubMyTagsSelfCheck {
    /// 返回一句给界面测试读的结论，后面接着改动、存盘、筛选那一侧的自检结论。页面里没有任何真实内容。
    @MainActor
    public static func run() async -> String {
        let logic = await HubMyTags.logicSelfCheck()
        return "我的标签自检：\(parsingCheck())；\(formCheck())；\(nameCheck())；\(logic)"
    }

    private static func parsingCheck() -> String {
        guard case .page(let page) = HubMyTagsRequest.reply(from: Data(samplePage.utf8), requestedTagSet: 1) else {
            return "解析：没能把测试用的页面读成「我的标签」"
        }
        let byName = Dictionary(page.tags.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let watched = byName["female:big breasts"]
        let hidden = byName["other:ai generated"]
        let temp = byName["sample temp tag"]
        let rowsRead = page.tags.count == 3
        let watchedRead = watched?.id == 11 && watched?.isWatched == true && watched?.isHidden == false
            && watched?.color == "#ff0000" && watched?.weight == 25
        let hiddenRead = hidden?.isHidden == true && hidden?.isWatched == false && hidden?.color == ""
        let tempRead = temp?.isWatched == true
        let setsRead = page.tagSets == [1, 2] && page.tagSet == 2 && page.tags.allSatisfy { $0.tagSet == 2 }

        var loggedOutRejected = false
        if case .unreadable = HubMyTagsRequest.reply(from: Data(loggedOutPage.utf8), requestedTagSet: 1) {
            loggedOutRejected = true
        }
        var errorRead = false
        if case .unreadable(let message) = HubMyTagsRequest.reply(from: Data(errorPage.utf8), requestedTagSet: 1) {
            errorRead = message == "Hub probe error."
        }
        var refusalRead = false
        if case .refused = HubMyTagsRequest.reply(from: Data(fullPage.utf8), requestedTagSet: 1) {
            refusalRead = true
        }
        return "解析：三行都读到了=\(yesNo(rowsRead))，订阅那行对=\(yesNo(watchedRead))，屏蔽那行对=\(yesNo(hiddenRead))，"
            + "临时标签对=\(yesNo(tempRead))，标签组对=\(yesNo(setsRead))，没登录的页面不会当成空名单=\(yesNo(loggedOutRejected))，"
            + "站点报的错读出来了=\(yesNo(errorRead))，满了认得出来=\(yesNo(refusalRead))"
    }

    private static func formCheck() -> String {
        let watch = HubMyTagsForm.add(name: "female:big breasts", watch: true, hide: false, color: "", weight: 10)
        let hide = HubMyTagsForm.add(name: "other:a&b+c", watch: false, hide: true, color: "#00ff00", weight: 5)
        let remove = HubMyTagsForm.remove(id: 11)
        let watchRight = watch == "usertag_action=add&tagname_new=female%3Abig%20breasts&tagwatch_new=on"
            + "&tagcolor_new=&tagweight_new=10&usertag_target=0"
        let hideRight = hide == "usertag_action=add&tagname_new=other%3Aa%26b%2Bc&taghide_new=on"
            + "&tagcolor_new=%2300ff00&tagweight_new=5&usertag_target=0"
        let removeRight = remove == "usertag_action=mass&tagname_new=&tagcolor_new=&usertag_target=0"
            + "&tagweight_new=10&modify_usertags%5B%5D=11"
        return "请求：订阅的表单对=\(yesNo(watchRight))，屏蔽的表单对=\(yesNo(hideRight))，删除的表单对=\(yesNo(removeRight))"
    }

    private static func nameCheck() -> String {
        let sameName = HubTagName.make(namespace: "female", text: "Big Breasts") == "female:big breasts"
            && HubTagName.make(namespace: "female:", text: "big breasts") == "female:big breasts"
            && HubTagName.normalized("Female:Big Breasts") == "female:big breasts"
        let temp = HubTagName.make(namespace: "temp", text: "Some Tag") == "some tag"
            && HubTagName.normalized("Some Tag") == "some tag"
        let keywords = HubTagName.searchKeyword(for: "female:big breasts") == #"female:"big breasts$""#
            && HubTagName.searchKeyword(for: "artist:someone") == "artist:someone$"
            && HubTagName.searchKeyword(for: "some tag") == #""some tag$""#
        return "名字：几种写法认成同一个=\(yesNo(sameName))，临时标签对=\(yesNo(temp))，搜索关键词对=\(yesNo(keywords))"
    }

    // MARK: 照着站点结构写的页面

    /// 「我的标签」页面：两个标签组，现在是第二组；三行标签，前面还有一行新增用的空行。
    private static var samplePage: String {
        """
        <html><body>
        <div id="tagset_outer"><div><select id="tagset_select" name="tagset">\
        <option value="1">Default</option><option value="2" selected="selected">Second</option>\
        </select></div></div>
        <div id="usertags_outer">
        <div id="usertag_0"><div><input type="text" id="tagname_new" value="" /></div></div>
        \(row(id: 11, title: "female:big breasts", watch: true, hide: false, color: "#ff0000", weight: 25))
        \(row(id: 12, title: "other:AI Generated", watch: false, hide: true, color: "", weight: 10))
        \(row(id: 13, title: "sample temp tag", watch: true, hide: false, color: "", weight: 10))
        </div>
        </body></html>
        """
    }

    private static func row(id: Int, title: String, watch: Bool, hide: Bool, color: String, weight: Int) -> String {
        let checked = #" checked="checked""#
        return """
        <div id="usertag_\(id)"><div><div id="tagpreview_\(id)" title="\(title)" style="color:#f1f1f1">\(title)</div></div>\
        <div><input type="checkbox" id="tagwatch_\(id)"\(watch ? checked : "") /></div>\
        <div><input type="checkbox" id="taghide_\(id)"\(hide ? checked : "") /></div>\
        <div><input type="text" id="tagcolor_\(id)" value="\(color)" placeholder="#ffffff" /></div>\
        <div><input type="text" id="tagweight_\(id)" value="\(weight)" /></div></div>
        """
    }

    /// 没登录时拿到的页面：里面没有标签列表。不能把它当成「一个标签都没有」。
    private static let loggedOutPage = "<html><body><p>Please log in to access this page.</p></body></html>"

    /// 站点报错的页面。
    private static let errorPage = "<html><body><div class=\"d\">\n<p>Hub probe error.</p></div></body></html>"

    /// 这一组加满了。
    private static let fullPage = "<html><body><p>No more tags can be added to this tagset.</p></body></html>"

    private static func yesNo(_ flag: Bool) -> String {
        flag ? "是" : "否"
    }
}
#endif
