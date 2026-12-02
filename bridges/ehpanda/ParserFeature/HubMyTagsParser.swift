// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 ParserFeature 模块：解析 E-Hentai 的「我的标签」页面
// （mytags?tagset=<组>）。页面结构照两个开源客户端（JHenTai、EhViewer_CN_SXJ）的解析写，两边一致：
// - 标签都在 #usertags_outer 下面，每条一个 div，id 是 usertag_<编号>，第一条（usertag_0）是新增用的空行；
// - 每条里 #tagpreview_<编号> 的 title 是「命名空间:标签」，没有冒号的是临时标签；
// - #tagwatch_<编号>、#taghide_<编号> 两个勾选框带 checked 就是订阅了、屏蔽了；
// - #tagcolor_<编号>、#tagweight_<编号> 的 value 是颜色和权重；
// - 标签组的下拉框在 #tagset_outer 里，选中的那一项是这一页的组。

public import AppModels
import Foundation
public import Kanna

public enum HubMyTagsParser {
    /// 解析一页「我的标签」。`requestedTagSet` 是请求时带的组号，页面上没写明是哪一组时用它。
    /// 页面不是「我的标签」（没登录、登录过期、站点报错）时抛 `HubMyTagsSiteError`。
    public static func parse(doc: any HTMLDocument, requestedTagSet: Int) throws -> HubMyTagsPage {
        guard let outer = doc.at_xpath("//div[@id='usertags_outer']") else {
            let siteMessage = doc.at_xpath("//div[@class='d']/p")?.text?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw HubMyTagsSiteError(message: siteMessage.flatMap { $0.isEmpty ? nil : $0 }
                ?? "没读到「我的标签」，可能登录已经过期")
        }

        var tagSets: [Int] = []
        var selectedTagSet: Int?
        for option in doc.xpath("//div[@id='tagset_outer']//select/option") {
            guard let value = option["value"].flatMap({ Int($0) }) else { continue }
            tagSets.append(value)
            if option.at_xpath("self::*[@selected]") != nil {
                selectedTagSet = value
            }
        }
        let tagSet = selectedTagSet ?? requestedTagSet

        var tags: [HubUserTag] = []
        for row in outer.xpath("./div") {
            guard let rowID = row["id"], rowID.hasPrefix("usertag_"),
                  let id = Int(rowID.dropFirst("usertag_".count)), id != 0,
                  let title = row.at_xpath(".//*[@id='tagpreview_\(id)']")?["title"],
                  !title.isEmpty
            else { continue }
            // 用 XPath 判断有没有 checked：不管写成 checked 还是 checked="checked" 都认得出来。
            let isWatched = row.at_xpath(".//input[@id='tagwatch_\(id)'][@checked]") != nil
            let isHidden = row.at_xpath(".//input[@id='taghide_\(id)'][@checked]") != nil
            let color = row.at_xpath(".//input[@id='tagcolor_\(id)']")?["value"] ?? ""
            let weight = row.at_xpath(".//input[@id='tagweight_\(id)']")?["value"].flatMap { Int($0) } ?? 10
            tags.append(HubUserTag(
                id: id,
                name: HubTagName.normalized(title),
                isWatched: isWatched,
                isHidden: isHidden,
                color: color,
                weight: weight,
                tagSet: tagSet
            ))
        }
        return HubMyTagsPage(tagSet: tagSet, tags: tags, tagSets: tagSets)
    }
}
