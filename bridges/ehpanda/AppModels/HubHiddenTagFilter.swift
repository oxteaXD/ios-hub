// 这个文件不属于 EhPanda 上游。
// 它由宿主工程的 scripts/prepare.py 在构建前复制进 AppModels 模块：排行榜、热门、首页顶部大卡片里，
// 去掉带着账号里屏蔽了的标签的画廊。屏蔽名单见 HubMyTags.swift（HubHiddenTags）。
// 调用的地方由 patches/ehpanda/hub-content-filters.patch 改出来。
//
// 站点的搜索结果本来就按屏蔽筛过，排行榜和热门不一定，所以在本机再筛一遍。

import Foundation

/// 画廊的完整标签，按画廊编号记着。
///
/// 列表页面只显示每个画廊的一部分标签，元数据接口返回的才是完整的（和补 AI 标签用的是同一份，
/// 见 Request+GalleryTitles.swift）。判断「带没带屏蔽的标签」要看完整的，所以在拿到元数据时另记一份。
/// 只留最近的几千个画廊，旧的先扔。
public enum HubGalleryTagIndex {
    private static let storage = Storage()
    private static let capacity = 3000

    /// 记下一个画廊（元数据里那一份）的完整标签。从哪个线程调用都可以。
    public static func record(_ metadata: Gallery) {
        let names = metadata.hubTagNames
        storage.lock.lock()
        defer { storage.lock.unlock() }
        guard storage.names.updateValue(names, forKey: metadata.gid) == nil else { return }
        storage.order.append(metadata.gid)
        let overflow = storage.order.count - capacity
        guard overflow > 0 else { return }
        for gid in storage.order.prefix(overflow) {
            storage.names.removeValue(forKey: gid)
        }
        storage.order.removeFirst(overflow)
    }

    static func names(of gid: String) -> [String] {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.names[gid] ?? []
    }

    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var names: [String: [String]] = [:]
        var order: [String] = []
    }
}

extension Gallery {
    /// 这个画廊身上各个标签的统一写法（见 HubTagName）。
    var hubTagNames: [String] {
        tags.flatMap { tag in
            tag.contents.map { HubTagName.make(namespace: tag.rawNamespace, text: $0.text) }
        }
    }

    /// 带没带账号里屏蔽了的标签。先看列表上显示的标签，再看元数据里记下的完整标签。
    public var hubHasHiddenTag: Bool {
        HubHiddenTags.contains(anyOf: hubTagNames)
            || HubHiddenTags.contains(anyOf: HubGalleryTagIndex.names(of: gid))
    }
}

extension Array where Element == Gallery {
    /// 去掉带着账号里屏蔽了的标签的画廊。新屏蔽的标签，要等列表下一次刷新才会筛掉。
    public func hubRemovingMyTagsHidden() -> [Gallery] {
        guard !HubHiddenTags.isEmpty else { return self }
        return filter { !$0.hubHasHiddenTag }
    }
}
