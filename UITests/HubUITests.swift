import UIKit
import XCTest

/// 宿主壳的界面测试：在模拟器里真正点一遍——从启动页进入各个应用，用悬浮按钮返回和切换。
///
/// 每到一个界面，就把屏幕上的文字打印出来（每行以 `HUBUI|` 开头），`scripts/smoke_test.sh`
/// 会把这些行收集进测试结果。这样不看截图也能知道每个界面实际显示了什么。
///
/// 测试不登录、不联网，只覆盖宿主自己的逻辑：启动、挂载模块、切换。
final class HubUITests: XCTestCase {
    /// 界面语言固定成简体中文，顺便检验各模块的中文文案能不能正常显示。
    private let languageArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// 启动页 → EhPanda → 启动页 → Pixiv → 启动页 → 再进 EhPanda。
    @MainActor
    func testSwitchingBetweenModules() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO"])
        app.launch()

        let ehpandaCard = element("hub.module.ehpanda", in: app)
        let pixivCard = element("hub.module.pixiv", in: app)
        let switcher = element("hub.switcher", in: app)

        XCTAssertTrue(ehpandaCard.waitForExistence(timeout: 60), "启动页上没有出现 EhPanda 的那本书")
        XCTAssertTrue(pixivCard.exists, "启动页上没有出现 Pixiv 的那本书")
        XCTAssertFalse(switcher.exists, "启动页上不应该有悬浮按钮")
        checkLauncherShelf(in: app)
        report("启动页", app)

        ehpandaCard.tap()
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "进入 EhPanda 后没有出现悬浮按钮")
        XCTAssertEqual(switcher.value as? String, "EhPanda")
        settle(8)
        report("EhPanda", app)

        switcher.tap()
        XCTAssertTrue(pixivCard.waitForExistence(timeout: 30), "轻点悬浮按钮后没有回到启动页")
        XCTAssertFalse(switcher.exists, "回到启动页后悬浮按钮应该消失")

        pixivCard.tap()
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "进入 Pixiv 后没有出现悬浮按钮")
        XCTAssertEqual(switcher.value as? String, "Pixiv")
        settle(10)
        report("Pixiv", app)

        switcher.tap()
        XCTAssertTrue(ehpandaCard.waitForExistence(timeout: 30), "从 Pixiv 轻点悬浮按钮后没有回到启动页")

        ehpandaCard.tap()
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "第二次进入 EhPanda 后没有出现悬浮按钮")
        XCTAssertEqual(switcher.value as? String, "EhPanda")
        settle(5)
        report("第二次进入 EhPanda", app)

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 开启「启动时直接进入上次使用的应用」后，启动应当直接停在那个应用里。
    @MainActor
    func testEnteringLastModuleOnLaunch() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "pixiv"])
        app.launch()

        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "没有直接进入上次使用的应用")
        XCTAssertEqual(switcher.value as? String, "Pixiv")
        XCTAssertFalse(element("hub.module.pixiv", in: app).exists, "不应该停在启动页")
        settle(8)
        report("启动时直接进入 Pixiv", app)
    }

    /// 停在 Pixiv 时收到 EhPanda 的链接，宿主应当切换到 EhPanda。
    @MainActor
    func testOpeningModuleLinkSwitchesToThatModule() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "pixiv"])
        app.launch()

        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "没有直接进入上次使用的应用")
        XCTAssertEqual(switcher.value as? String, "Pixiv")
        settle(5)

        let link = try XCTUnwrap(URL(string: "ehpanda://hub-smoke-test"))
        app.open(link)

        expectation(for: NSPredicate(format: "value == %@", "EhPanda"), evaluatedWith: switcher)
        waitForExpectations(timeout: 30)
        settle(5)
        report("收到 EhPanda 链接后", app)

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 长按悬浮按钮弹出菜单，可以不经过启动页直接切到另一个应用。
    @MainActor
    func testLongPressingSwitcherOffersOtherModules() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "ehpanda"])
        app.launch()

        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "没有直接进入上次使用的应用")
        XCTAssertEqual(switcher.value as? String, "EhPanda")
        settle(3)

        switcher.press(forDuration: 1.5)
        let pixivItem = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Pixiv"))
            .firstMatch
        XCTAssertTrue(pixivItem.waitForExistence(timeout: 10), "长按悬浮按钮后，菜单里没有出现 Pixiv")
        report("长按悬浮按钮的菜单", app)

        pixivItem.tap()
        XCTAssertTrue(
            waitUntil(timeout: 30) { (switcher.value as? String) == "Pixiv" },
            "在菜单里选 Pixiv 后没有切换过去"
        )
        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 悬浮按钮可以上下拖动，但松手后总是回到右边缘：左边缘要留给侧滑返回。
    @MainActor
    func testDraggingSwitcherKeepsItOnTheRightEdge() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "ehpanda"])
        app.launch()

        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "没有直接进入上次使用的应用")
        settle(3)
        report("直接进入 EhPanda", app)

        let before = switcher.frame
        XCTAssertGreaterThan(before.midX, app.frame.midX, "悬浮按钮应该停在屏幕右侧")

        // 往屏幕左侧拖，同时换一个高度：之前在下半屏就拖到上面，反之拖到下面。
        let targetY: CGFloat = before.midY > app.frame.midY ? 0.25 : 0.75
        let start = switcher.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: targetY))
        start.press(forDuration: 0.1, thenDragTo: end)
        settle(2)

        let after = switcher.frame
        print("HUBUI|拖动悬浮按钮|拖动前 \(describe(before))，拖动后 \(describe(after))，屏幕 \(describe(app.frame))")
        XCTAssertEqual(after.midX, before.midX, accuracy: 2, "拖到左侧松手后，悬浮按钮应该回到右边缘")
        XCTAssertGreaterThan(abs(after.midY - before.midY), 100, "悬浮按钮的高度应该跟着拖动改变")
        XCTAssertEqual(switcher.value as? String, "EhPanda", "拖动不应该触发切换")
    }

    /// EhPanda 主页最底部有「AI 热门」入口，点进去是列表页，从屏幕左边缘右滑能返回。
    ///
    /// 这个测试会走过成年确认页进入主页。主页的内容不截图也不打印（见 `report`），
    /// 这里只关心入口在不在、页面能不能打开、侧滑返回管不管用，这三件事都不依赖联网。
    @MainActor
    func testEhPandaAIPopularEntryAndEdgeSwipeBack() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "ehpanda"])
        app.launch()

        checkEhPandaAIPopularAndEdgeSwipeBack(in: app, group: "AI 热门入口")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// Pixiv 在 iPhone 上只允许竖屏；启动页和 EhPanda 可以横屏。
    @MainActor
    func testOrientationFollowsActiveModule() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "只在 iPhone 上检查屏幕方向的限制")

        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "pixiv"])
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }

        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "没有直接进入上次使用的应用")
        XCTAssertEqual(switcher.value as? String, "Pixiv")
        settle(3)

        XCUIDevice.shared.orientation = .landscapeLeft
        settle(4)
        print("HUBUI|屏幕方向|Pixiv 里把设备横过来：界面 \(describe(app.frame))")
        XCTAssertLessThan(app.frame.width, app.frame.height, "在 Pixiv 里把设备横过来，界面应该保持竖屏")

        switcher.tap()
        let pixivCard = element("hub.module.pixiv", in: app)
        XCTAssertTrue(pixivCard.waitForExistence(timeout: 30), "轻点悬浮按钮后没有回到启动页")
        let launcherRotated = waitUntil(timeout: 15) { app.frame.width > app.frame.height }
        print("HUBUI|屏幕方向|回到启动页（设备仍然横着）：界面 \(describe(app.frame))")
        XCTAssertTrue(launcherRotated, "回到启动页后，界面应该跟着设备转成横屏")

        pixivCard.tap()
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "从横屏的启动页进入 Pixiv 后没有出现悬浮按钮")
        let pixivRotatedBack = waitUntil(timeout: 15) { app.frame.width < app.frame.height }
        print("HUBUI|屏幕方向|再次进入 Pixiv（设备仍然横着）：界面 \(describe(app.frame))")
        XCTAssertTrue(pixivRotatedBack, "再次进入 Pixiv 后，界面应该转回竖屏")
    }

    /// 哔咔是启动页上的第三本书，界面是这里自己写的（早先那本整个搬来的 Pica 已经去掉）。
    /// 从启动页进去，没登录时停在它的登录页；回到启动页再进去，登录页还在。
    ///
    /// 这里不登录：登录之后看到的是站点内容，公开的构建记录里也不能用真的账号。
    /// 登录之后的流程由 `testBikaFlowWithFakeData` 用假数据走。
    @MainActor
    func testBikaOpensFromLauncherAtLoginPage() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO"])
        app.launch()

        let bikaCard = element("hub.module.bika", in: app)
        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(bikaCard.waitForExistence(timeout: 60), "启动页上没有出现哔咔的那本书")
        XCTAssertFalse(element("hub.module.pica", in: app).exists, "旧版的 Pica 已经去掉，启动页上不应该再有它那本书")

        bikaCard.tap()
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "进入哔咔后没有出现悬浮按钮")
        XCTAssertEqual(switcher.value as? String, "哔咔")

        let account = element("bika.login.account", in: app)
        XCTAssertTrue(account.waitForExistence(timeout: 30), "进入哔咔后没有出现登录页")
        XCTAssertTrue(element("bika.login.password", in: app).exists, "哔咔的登录页上没有密码框")
        XCTAssertTrue(element("bika.login.submit", in: app).exists, "哔咔的登录页上没有「登录」按钮")
        settle(2)
        report("哔咔的登录页", app)

        // 回到启动页再进去：还是登录页。
        switcher.tap()
        XCTAssertTrue(bikaCard.waitForExistence(timeout: 30), "从哔咔轻点悬浮按钮后没有回到启动页")
        XCTAssertFalse(switcher.exists, "回到启动页后悬浮按钮应该消失")
        bikaCard.tap()
        XCTAssertTrue(account.waitForExistence(timeout: 30), "第二次进入哔咔没有出现登录页")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// EhPanda 的列表里，已收藏的画廊封面上垂着一条黄色书签。
    ///
    /// 收藏状态只有登录之后才有，所以这里用调试构建里的测试页面（`HubProbe`）：
    /// 先拿两小段照着站点列表页写的页面过一遍解析，确认带收藏标记的被记了下来、没标记的不会被记上、
    /// 记下的收藏在不带标记的页面（排行榜就是）里再遇到也不会被抹掉、明确取消之后去得掉、记录存得进本机；
    /// 再摆出几个假画廊（行样式和网格样式各两个，一个已收藏、一个没有），确认书签只出现在已收藏的封面上、
    /// 关掉书签的那一片里不出现（收藏夹页就是这样）；
    /// 然后照「从首页点进排行榜再返回」走一遍：推入的页面里遇到不带标记的页面，那里和返回之后书签都还在；
    /// 最后确认收藏状态变了之后书签跟着换。
    /// 书签长什么样测试看不到，只能确认它在不在、在哪里。
    @MainActor
    func testEhPandaFavoriteRibbonFollowsFavoriteState() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "ehFavoriteMark"])
        app.launch()

        let selfCheck = element("probe.favorite.selfCheck", in: app)
        let state = element("probe.favorite.state", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 90) { state.exists && state.label == "初始" },
            "没有打开收藏书签的测试页面，或者它没有准备好"
        )
        print("HUBUI|EhPanda 收藏书签|\(selfCheck.exists ? selfCheck.label : "读不到自检结果")")
        XCTAssertTrue(selfCheck.label.contains("带标记的记上了=是"), "解析列表页时，带收藏标记的那一行没有被记成已收藏")
        XCTAssertTrue(selfCheck.label.contains("没标记的没被记上=是"), "解析列表页时，不带收藏标记的那一行被记成了已收藏")
        XCTAssertTrue(
            selfCheck.label.contains("再遇到不带标记的页面没被抹掉=是"),
            "已经记下的收藏，在不带收藏标记的页面（比如排行榜）里再遇到之后被抹掉了"
        )
        XCTAssertTrue(selfCheck.label.contains("明确取消之后去掉了=是"), "明确知道取消了收藏之后，记下的收藏没有去掉")
        XCTAssertTrue(selfCheck.label.contains("记下的重新读得出来=是"), "记下的收藏没有存进本机，或者存了读不回来")
        XCTAssertTrue(selfCheck.label.contains("去掉的读不到了=是"), "去掉的收藏还留在本机的存储里")
        XCTAssertTrue(selfCheck.label.contains("全部忘掉之后是空的=是"), "清掉全部记录之后，本机的存储里还有东西")

        func ribbon(_ gid: String) -> XCUIElement {
            element("hub.favorite.\(gid)", in: app)
        }

        XCTAssertTrue(waitUntil(timeout: 15) { ribbon("9000001").exists }, "行样式里已收藏的画廊，封面上没有书签")
        XCTAssertFalse(ribbon("9000002").exists, "行样式里没收藏的画廊，封面上不应该有书签")
        XCTAssertTrue(ribbon("9000003").exists, "网格样式里已收藏的画廊，封面上没有书签")
        XCTAssertFalse(ribbon("9000004").exists, "网格样式里没收藏的画廊，封面上不应该有书签")
        XCTAssertFalse(ribbon("9000005").exists, "关掉书签的那一片里，已收藏的画廊也不应该有书签")
        print(
            "HUBUI|EhPanda 收藏书签|书签的位置：行样式 \(describe(ribbon("9000001").frame))；"
                + "网格样式 \(describe(ribbon("9000003").frame))；屏幕 \(describe(app.frame))"
        )
        print("HUBUI|EhPanda 收藏书签|已收藏的有书签，没收藏的没有，关掉书签的那一片里没有")

        // 照「从首页点进排行榜再返回」走一遍。推入的页面一出现，就会遇到这几个画廊不带收藏标记的页面。
        element("probe.favorite.push", in: app).tap()
        let secondState = element("probe.favorite.secondState", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 20) { secondState.exists && secondState.label == "已载入" },
            "点「进二级页面」之后没有打开二级页面"
        )
        // 首页不在界面上了，下面找到的书签才是二级页面上的那几个。
        XCTAssertTrue(waitUntil(timeout: 10) { !state.exists }, "二级页面推入之后，首页应当不在界面上了")
        XCTAssertTrue(ribbon("9000001").exists, "进了二级页面，行样式里已收藏的画廊没有书签了")
        XCTAssertTrue(ribbon("9000003").exists, "进了二级页面，网格样式里已收藏的画廊没有书签了")
        XCTAssertFalse(ribbon("9000004").exists, "二级页面里没收藏的画廊，封面上不应该有书签")
        print("HUBUI|EhPanda 收藏书签|进二级页面（那里遇到的页面不带收藏标记）：已收藏的书签还在")

        // 从屏幕左边缘右滑返回；模拟器没认出这一下的话，再点导航栏上的返回按钮。
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 3, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        if !waitUntil(timeout: 10, { state.exists }) {
            app.navigationBars.buttons.firstMatch.tap()
        }
        XCTAssertTrue(waitUntil(timeout: 15) { state.exists }, "从二级页面没能返回首页")
        settle(1)
        XCTAssertTrue(ribbon("9000001").exists, "从二级页面返回之后，首页上行样式的书签没了")
        XCTAssertTrue(ribbon("9000003").exists, "从二级页面返回之后，首页上网格样式的书签没了")
        XCTAssertFalse(ribbon("9000002").exists, "从二级页面返回之后，没收藏的画廊上多出了书签")
        print("HUBUI|EhPanda 收藏书签|从二级页面返回首页：书签还在")

        // 对调前两个画廊的收藏状态：书签应当从甲换到乙上（在详情页收藏、取消收藏之后，列表靠的就是这个）。
        element("probe.favorite.swap", in: app).tap()
        let swapped = waitUntil(timeout: 15) {
            state.label == "已对调" && ribbon("9000002").exists && !ribbon("9000001").exists
        }
        XCTAssertTrue(swapped, "收藏状态对调之后，书签没有跟着换到另一个画廊上")
        print("HUBUI|EhPanda 收藏书签|收藏状态变了之后，书签跟着换了")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// EhPanda 的本地收藏：先过一遍存取和搜索的自检；再在收藏页的「更多」菜单里选「本地收藏」（没登录也能用），
    /// 然后点两个假画廊的爱心，看菜单里有什么、收藏了的出现在列表里、网站收藏和本地收藏互不影响、取消之后从列表里消失。
    @MainActor
    func testEhPandaLocalFavorites() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "ehLocalFavorites"])
        app.launch()

        let selfCheck = element("probe.localFavorites.selfCheck", in: app)
        XCTAssertTrue(waitUntil(timeout: 90) { selfCheck.exists && selfCheck.label.contains("=") }, "没有读到本地收藏的自检结果")
        print("HUBUI|EhPanda 本地收藏|\(selfCheck.label)")
        XCTAssertFalse(selfCheck.label.contains("=否"), "本地收藏的自检有一项不对，见测试结果里的「EhPanda 本地收藏」")
        settle(2)

        // 收藏页右上角的「更多」菜单里选「本地收藏」。
        let folder = app.buttons["本地收藏"]
        for button in app.navigationBars.buttons.allElementsBoundByIndex.reversed() where button.isHittable {
            button.tap()
            if folder.waitForExistence(timeout: 4) { break }
            // 收藏夹那一组也可能收在子菜单里，再点进去一层。
            let submenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "收藏")).allElementsBoundByIndex
                .first { $0.isHittable && !$0.identifier.hasPrefix("probe.") }
            if let submenu {
                submenu.tap()
                if folder.waitForExistence(timeout: 4) { break }
            }
            // 点开的不是这个菜单，点空白处收起来。
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
            settle(1)
        }
        XCTAssertTrue(folder.exists, "收藏页的菜单里没有「本地收藏」")
        folder.tap()
        XCTAssertTrue(app.staticTexts["还没有本地收藏"].waitForExistence(timeout: 15), "选了「本地收藏」之后没有显示空的本地收藏")
        print("HUBUI|EhPanda 本地收藏|没登录，在菜单里选「本地收藏」：显示的是空的本地收藏")

        func heart(_ gid: String) -> XCUIElement { element("probe.localFavorites.heart.\(gid)", in: app) }
        func row(_ gid: String) -> XCUIElement { element("gallery-list-item-\(gid)", in: app) }
        func site(_ gid: String) -> String { element("probe.localFavorites.site.\(gid)", in: app).label }
        func choose(_ title: String, on gid: String) {
            heart(gid).tap()
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 10), "爱心菜单里没有「\(title)」")
            app.buttons[title].tap()
            settle(1)
        }

        // 甲：没登录，菜单里只有本地收藏。
        heart("9100001").tap()
        XCTAssertTrue(app.buttons["本地收藏"].waitForExistence(timeout: 10), "爱心菜单里没有「本地收藏」")
        XCTAssertFalse(app.buttons["测试收藏夹零"].exists, "没登录时，爱心菜单里不应该有网站的收藏夹")
        app.buttons["本地收藏"].tap()
        XCTAssertTrue(row("9100001").waitForExistence(timeout: 15), "加进本地收藏的画廊没有出现在列表里")
        print("HUBUI|EhPanda 本地收藏|没登录，点爱心选「本地收藏」：出现在列表里")

        // 乙：登录了，两边都收藏，再先后取消。
        choose("测试收藏夹零", on: "9100002")
        XCTAssertEqual(site("9100002"), "网站收藏夹 0", "选了网站的收藏夹之后没有收藏到网站")
        XCTAssertFalse(row("9100002").exists, "只收藏到网站的画廊不应该出现在本地收藏里")
        choose("本地收藏", on: "9100002")
        XCTAssertTrue(row("9100002").waitForExistence(timeout: 15), "已经在网站收藏了的画廊，没能再加进本地收藏")
        XCTAssertEqual(site("9100002"), "网站收藏夹 0", "加进本地收藏之后，网站的收藏不应该变")
        choose("取消网站收藏", on: "9100002")
        XCTAssertEqual(site("9100002"), "网站没收藏", "点「取消网站收藏」之后网站的收藏还在")
        XCTAssertTrue(row("9100002").exists, "取消网站收藏之后，本地收藏不应该跟着没了")
        choose("取消本地收藏", on: "9100002")
        XCTAssertTrue(waitUntil(timeout: 15) { !row("9100002").exists }, "取消本地收藏之后还在列表里")
        XCTAssertTrue(row("9100001").exists, "取消一个之后，另一个也没了")
        print("HUBUI|EhPanda 本地收藏|网站收藏和本地收藏互不影响，取消之后从列表里消失")

        // 收拾干净，别留给下一次。
        choose("取消本地收藏", on: "9100001")
        XCTAssertTrue(app.staticTexts["还没有本地收藏"].waitForExistence(timeout: 15), "全部取消之后没有回到空的本地收藏")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 长按详情页里的标签可以订阅、屏蔽（写进账号的「我的标签」，和网页、安卓端是同一份）。
    /// 真站点要登录，测试到不了；这里用测试页面：两个假标签，接的是记在内存里的假站点。
    /// 先看自检（解析、交给站点的表单、改动、存盘、筛选），再真正长按、点菜单，看标签上的标记跟着变；
    /// 最后打开「我的标签」列表：点订阅的那一行会去搜这个标签，左滑能取消屏蔽。
    @MainActor
    func testEhPandaMyTagsSubscribeAndHide() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "ehMyTags"])
        app.launch()

        let selfCheck = element("probe.myTags.selfCheck", in: app)
        let state = element("probe.myTags.state", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 90) { state.exists && state.label == "已就绪" },
            "没有打开订阅和屏蔽的测试页面，或者它没有准备好"
        )
        let conclusion = selfCheck.exists ? selfCheck.label : "读不到自检结果"
        print("HUBUI|EhPanda 订阅和屏蔽|\(conclusion)")
        XCTAssertTrue(conclusion.hasPrefix("我的标签自检："), "自检没有跑完")
        XCTAssertFalse(conclusion.contains("=否"), "自检里有不对的地方：\(conclusion)")
        XCTAssertFalse(conclusion.contains("没能"), "自检没能跑起来：\(conclusion)")

        func tag(_ text: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label == %@", text)).firstMatch
        }
        func value(of element: XCUIElement) -> String {
            (element.value as? String) ?? ""
        }
        func choose(_ item: String, on text: String) {
            tag(text).press(forDuration: 1.5)
            let menuItem = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", item))
                .firstMatch
            XCTAssertTrue(menuItem.waitForExistence(timeout: 10), "长按「\(text)」之后，菜单里没有「\(item)」")
            menuItem.tap()
        }

        let one = tag("hub probe one")
        let two = tag("hub probe two")
        XCTAssertTrue(one.waitForExistence(timeout: 15), "测试页面上没有假标签")
        XCTAssertTrue(value(of: one).isEmpty, "还没订阅也没屏蔽的标签，不应该带着状态")

        choose("订阅", on: "hub probe one")
        XCTAssertTrue(waitUntil(timeout: 15) { value(of: one) == "已订阅" }, "点了「订阅」之后，标签没有变成已订阅")
        print("HUBUI|EhPanda 订阅和屏蔽|长按标签点「订阅」：标签标成了已订阅")

        // 订阅和屏蔽互斥：已订阅的再点「屏蔽」，订阅自动取消。
        choose("屏蔽", on: "hub probe one")
        XCTAssertTrue(
            waitUntil(timeout: 15) { value(of: one) == "已屏蔽" },
            "已订阅的标签点了「屏蔽」之后，没有变成已屏蔽"
        )
        print("HUBUI|EhPanda 订阅和屏蔽|已订阅的再点「屏蔽」：变成了已屏蔽")

        choose("订阅", on: "hub probe two")
        XCTAssertTrue(waitUntil(timeout: 15) { value(of: two) == "已订阅" }, "第二个标签点了「订阅」之后，没有变成已订阅")

        // 「我的标签」列表：订阅、屏蔽各一个。
        element("probe.myTags.openList", in: app).tap()
        let watchedRow = element("hub.myTags.row.female:hub probe two", in: app)
        let hiddenRow = element("hub.myTags.row.female:hub probe one", in: app)
        XCTAssertTrue(watchedRow.waitForExistence(timeout: 15), "「我的标签」列表里没有订阅了的标签")
        XCTAssertTrue(hiddenRow.exists, "「我的标签」列表里没有屏蔽了的标签")
        report("我的标签列表（假数据）", app)

        // 点订阅的那一行：关掉列表，去搜这个标签。
        watchedRow.tap()
        let lastSearch = element("probe.myTags.lastSearch", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 15) { lastSearch.label == "搜索：female:\"hub probe two$\"" },
            "点了列表里订阅的那一行，没有去搜这个标签（现在是：\(lastSearch.label)）"
        )
        print("HUBUI|EhPanda 订阅和屏蔽|点列表里订阅的那一行：\(lastSearch.label)")

        // 左滑（从右往左）取消屏蔽。
        element("probe.myTags.openList", in: app).tap()
        XCTAssertTrue(hiddenRow.waitForExistence(timeout: 15), "再打开列表，屏蔽了的标签不见了")
        hiddenRow.swipeLeft()
        let unhide = app.buttons.matching(NSPredicate(format: "label == %@", "取消屏蔽")).firstMatch
        XCTAssertTrue(unhide.waitForExistence(timeout: 10), "左滑屏蔽了的那一行，没有出现「取消屏蔽」")
        unhide.tap()
        XCTAssertTrue(waitUntil(timeout: 15) { !hiddenRow.exists }, "点了「取消屏蔽」之后，那一行还在")
        app.buttons.matching(NSPredicate(format: "label == %@", "关闭")).firstMatch.tap()
        XCTAssertTrue(
            waitUntil(timeout: 15) { !watchedRow.exists && value(of: one).isEmpty },
            "在列表里取消屏蔽之后，详情页上的标签还带着屏蔽的标记"
        )
        print("HUBUI|EhPanda 订阅和屏蔽|列表里左滑取消屏蔽：详情页上的标签跟着恢复了")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 长按详情页里上传者的名字可以屏蔽（写进站点设置里的「屏蔽的上传者」）。真站点要登录，测试到不了；
    /// 这里用和上面同一个测试页面，摆的是详情页用的那个上传者按钮，接的是记在内存里的假站点。
    /// 屏蔽之后名字标成已屏蔽，「我的标签」列表里多出这个上传者；在列表里左滑能取消，长按菜单里也能取消。
    @MainActor
    func testEhPandaBlockUploaderByLongPress() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "ehMyTags"])
        app.launch()

        let state = element("probe.myTags.state", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 90) { state.exists && state.label == "已就绪" },
            "没有打开订阅和屏蔽的测试页面，或者它没有准备好"
        )
        let selfCheck = element("probe.myTags.selfCheck", in: app)
        let conclusion = selfCheck.exists ? selfCheck.label : "读不到自检结果"
        XCTAssertTrue(conclusion.contains("上传者："), "自检里没有上传者那一项：\(conclusion)")

        let uploader = app.buttons.matching(NSPredicate(format: "label == %@", "hub probe uploader")).firstMatch
        func value() -> String {
            (uploader.value as? String) ?? ""
        }
        func choose(_ item: String) {
            uploader.press(forDuration: 1.5)
            let menuItem = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", item))
                .firstMatch
            XCTAssertTrue(menuItem.waitForExistence(timeout: 10), "长按上传者的名字之后，菜单里没有「\(item)」")
            menuItem.tap()
        }
        XCTAssertTrue(uploader.waitForExistence(timeout: 15), "测试页面上没有上传者的名字")
        XCTAssertTrue(value().isEmpty, "还没屏蔽的上传者，不应该带着状态")

        choose("屏蔽上传者")
        XCTAssertTrue(waitUntil(timeout: 15) { value() == "已屏蔽" }, "点了「屏蔽上传者」之后，名字没有标成已屏蔽")
        print("HUBUI|EhPanda 屏蔽上传者|长按上传者的名字点「屏蔽上传者」：名字标成了已屏蔽")

        // 「我的标签」列表里多了这个上传者；左滑（从右往左）取消屏蔽。
        element("probe.myTags.openList", in: app).tap()
        let row = element("hub.myTags.uploader.hub probe uploader", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "「我的标签」列表里没有屏蔽了的上传者")
        report("我的标签列表里屏蔽的上传者（假数据）", app)
        row.swipeLeft()
        let unblock = app.buttons.matching(NSPredicate(format: "label == %@", "取消屏蔽")).firstMatch
        XCTAssertTrue(unblock.waitForExistence(timeout: 10), "左滑屏蔽了的上传者，没有出现「取消屏蔽」")
        unblock.tap()
        XCTAssertTrue(waitUntil(timeout: 15) { !row.exists }, "点了「取消屏蔽」之后，那一行还在")
        app.buttons.matching(NSPredicate(format: "label == %@", "关闭")).firstMatch.tap()
        XCTAssertTrue(
            waitUntil(timeout: 15) { value().isEmpty },
            "在列表里取消屏蔽之后，名字上还带着屏蔽的标记"
        )
        print("HUBUI|EhPanda 屏蔽上传者|列表里左滑取消屏蔽：名字上的标记跟着去掉了")

        // 长按菜单里也能取消：再屏蔽一次，菜单里那一项变成「取消屏蔽上传者」。
        choose("屏蔽上传者")
        XCTAssertTrue(waitUntil(timeout: 15) { value() == "已屏蔽" }, "第二次屏蔽之后，名字没有标成已屏蔽")
        choose("取消屏蔽上传者")
        XCTAssertTrue(waitUntil(timeout: 15) { value().isEmpty }, "长按菜单里点了「取消屏蔽上传者」之后，名字上还带着屏蔽的标记")
        print("HUBUI|EhPanda 屏蔽上传者|长按菜单里点「取消屏蔽上传者」：标记去掉了")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 哔咔的界面要自己给请求签名。这里拿几组固定的输入算一遍请求头，和记下的答案逐项比较。
    /// 答案的来历见 `BikaSignatureCheck`：上游客户端的代码还在安装包里的时候两边对过，一字不差；
    /// 它去掉之后，记下的是同一个算法在别处算出来的结果。
    /// 这一项不联网：验证的是「算得和当时对过的一样」，服务器认不认要登录之后才知道。
    @MainActor
    func testBikaRequestHeadersMatchKnownAnswers() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "bikaSignature"])
        app.launch()

        let result = element("probe.bika.signature", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 90) { result.exists && result.label.contains("请求头") },
            "没有读到哔咔请求签名的自检结果"
        )
        print("HUBUI|哔咔的请求签名|\(result.label)")
        XCTAssertTrue(result.label.contains("文字编码和系统的一样：是"), "分类名、搜索词的编码和系统的结果不一样")
        XCTAssertTrue(result.label.contains("全部一样"), "算出来的请求头和记下的答案不一样，见测试结果里的「哔咔的请求签名」")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// 哔咔的界面，接口换成一份假数据（真的接口要登录），从登录页一路走到阅读页：
    /// 密码不对有提示、登录成功进首页 → 点分类进列表、滑到底会自动取下一页 → 进详情、收藏按钮能切换
    /// → 开始阅读、滑到一话的结尾（中间要自动取两次后面的图片）→ 从屏幕左边缘右滑回到详情页，
    /// 并且记住了看到哪里 → 「我的」里能打卡、浏览历史里有刚才那一本。
    /// 假数据里没有任何真实内容，所以界面上的文字可以照常记录。
    @MainActor
    func testBikaFlowWithFakeData() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "bikaFlow"])
        app.launch()

        // 登录页。密码框里按回车就是提交，免得键盘挡住「登录」按钮。
        let account = element("bika.login.account", in: app)
        let password = element("bika.login.password", in: app)
        XCTAssertTrue(account.waitForExistence(timeout: 90), "没有出现哔咔的登录页")
        account.tap()
        account.typeText("probe")
        password.tap()
        password.typeText("wrong\n")
        let loginError = element("bika.login.error", in: app)
        XCTAssertTrue(loginError.waitForExistence(timeout: 20), "密码不对时登录页没有给出提示")
        print("HUBUI|哔咔|密码不对时的提示：\(loginError.label)")
        XCTAssertTrue(loginError.label.contains("账号或密码不对"), "密码不对时的提示不是预期的那一句")

        password.tap()
        password.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "probe\n")

        // 首页。登录成功之后系统会问「要不要存储密码」，这个提示框会挡住界面，而且弹出来的时机不一定：
        // 有时登录完马上就有，有时要过好几秒（有一次构建里它是在检查过之后才弹出来的，把后面的点击挡掉了）。
        // 所以先等它一会儿；之后点分类没进到列表的话，再找一遍、再点一次。
        let category = element("bika.category.mock-category-1", in: app)
        XCTAssertTrue(category.waitForExistence(timeout: 30), "登录之后没有出现首页的分类")
        dismissSavePasswordPrompt(in: app, waitingUpTo: 6)
        settle(1)
        report("哔咔的首页", app)

        // 列表：第一页出来了；往下滑，第二页自动取回来。
        let firstComic = element("bika.comic.mock-1", in: app)
        for attempt in 1...3 {
            // 上一次其实已经进了列表、只是列表出来得慢时，分类已经不在屏幕上了；
            // 这时再点它会让测试直接失败，所以只在它还点得到的时候点。
            if firstComic.exists {
                break
            }
            if category.exists, category.isHittable {
                category.tap()
            }
            if firstComic.waitForExistence(timeout: 15) {
                break
            }
            print("HUBUI|哔咔|第 \(attempt) 次点分类没有进到列表，再找一遍存储密码的提示框")
            dismissSavePasswordPrompt(in: app, waitingUpTo: 4)
            settle(1)
        }
        XCTAssertTrue(firstComic.waitForExistence(timeout: 15), "点分类之后没有出现漫画列表")
        let secondPageComic = element("bika.comic.mock-21", in: app)
        var listSwipes = 0
        while !secondPageComic.exists, listSwipes < 15 {
            app.swipeUp()
            listSwipes += 1
        }
        XCTAssertTrue(secondPageComic.waitForExistence(timeout: 15), "列表滑到底之后没有自动取下一页")
        print("HUBUI|哔咔|列表往下滑了 \(listSwipes) 次，第二页取回来了")
        secondPageComic.tap()

        // 详情。
        let title = element("bika.detail.title", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 30), "点漫画之后没有进入详情页")
        XCTAssertEqual(title.label, "测试漫画 21")
        XCTAssertTrue(element("bika.episode.1", in: app).waitForExistence(timeout: 30), "详情页里没有出现章节")
        let favourite = element("bika.detail.favourite", in: app)
        XCTAssertTrue(favourite.exists, "详情页里没有收藏按钮")
        XCTAssertFalse(favourite.label.contains("已收藏"), "还没点过收藏，按钮不应该是已收藏")
        favourite.tap()
        XCTAssertTrue(waitUntil(timeout: 20) { favourite.label.contains("已收藏") }, "点收藏之后按钮没有变成已收藏")
        settle(1)
        report("哔咔的详情页", app)

        // 阅读：一话 12 张，一次只取 4 张。
        let read = element("bika.detail.read", in: app)
        XCTAssertTrue(read.label.contains("开始阅读"), "没看过的漫画，阅读按钮应当是「开始阅读」")
        read.tap()
        XCTAssertTrue(element("bika.reader.page.0", in: app).waitForExistence(timeout: 30), "点开始阅读之后没有进入阅读页")
        let progress = element("bika.reader.progress", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 20) { progress.exists && progress.label.contains("1 / 12") },
            "阅读页一开始的进度不是第 1 张、共 12 张"
        )
        let episodeEnd = element("bika.reader.end", in: app)
        var readerSwipes = 0
        while !episodeEnd.exists, readerSwipes < 25 {
            app.swipeUp()
            readerSwipes += 1
        }
        XCTAssertTrue(episodeEnd.waitForExistence(timeout: 15), "阅读页滑到底没有到这一话的结尾，后面的图片没有取回来")
        XCTAssertTrue(element("bika.reader.next", in: app).exists, "第一话看完之后应当有「下一话」的按钮")
        print("HUBUI|哔咔|阅读页往下滑了 \(readerSwipes) 次到这一话的结尾，这时的进度：\(progress.exists ? progress.label : "读不到")")
        XCTAssertFalse(progress.label.contains("　1 / 12"), "滑到结尾之后，进度还停在第 1 张")

        // 从屏幕左边缘右滑：回到详情页，并且记住了看到哪里。
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 3, dy: 0))
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: target)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "在阅读页从屏幕左边缘右滑，没有回到详情页")
        XCTAssertTrue(waitUntil(timeout: 20) { read.exists && read.label.contains("接着看") }, "回到详情页之后，没有记住看到哪里")
        print("HUBUI|哔咔|从屏幕左边缘右滑回到了详情页，阅读按钮变成：\(read.label)")

        // 「我的」：资料取到了，能打卡；浏览历史里有刚才那一本。
        let profileTab = app.tabBars.buttons["我的"].exists ? app.tabBars.buttons["我的"] : app.buttons["我的"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 15), "底部没有「我的」这个标签")
        profileTab.tap()
        let punch = element("bika.profile.punch", in: app)
        XCTAssertTrue(punch.waitForExistence(timeout: 30), "「我的」页面上没有打卡按钮，资料没有取到")
        punch.tap()
        XCTAssertTrue(waitUntil(timeout: 20) { punch.label.contains("已打卡") }, "点打卡之后按钮没有变成已打卡")
        settle(1)
        report("哔咔的「我的」", app)
        element("bika.profile.history", in: app).tap()
        XCTAssertTrue(app.staticTexts["测试漫画 21"].waitForExistence(timeout: 20), "浏览历史里没有刚才看的那一本")
        report("哔咔的浏览历史", app)

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// nhentai 是启动页上的第四本书，界面是这里自己写的。从启动页进去能看到四个标签页，回到启动页再进去还在。
    ///
    /// 进去之后看到的是站点内容（不登录也有），所以这里不截图、不记录文字，只看标签页在不在；
    /// 界面里的流程由 `testNHentaiFlowWithFakeData` 用假数据走。
    @MainActor
    func testNHentaiOpensFromLauncher() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO"])
        app.launch()

        let card = element("hub.module.nhentai", in: app)
        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 60), "启动页上没有出现 nhentai 的那本书")

        card.tap()
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "进入 nhentai 后没有出现悬浮按钮")
        XCTAssertEqual(switcher.value as? String, "nhentai")
        for title in ["首页", "收藏", "搜索", "设置"] {
            XCTAssertTrue(tabButton(title, in: app).waitForExistence(timeout: 30), "nhentai 里没有「\(title)」这个标签页")
        }
        print("HUBUI|nhentai|从启动页进入了 nhentai，四个标签页都在（内容不记录）")

        switcher.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 30), "从 nhentai 轻点悬浮按钮后没有回到启动页")
        card.tap()
        XCTAssertTrue(tabButton("首页", in: app).waitForExistence(timeout: 30), "第二次进入 nhentai 没有出现标签页")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// nhentai 网页登录里「从网页存的东西里挑登录令牌」那一步：拿几组假的存储内容，
    /// 看令牌能不能挑出来、不是令牌的会不会被挑进去。真的网页要登录才看得到，云端测不了。
    @MainActor
    func testNHentaiTokenScan() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "nhTokenScan"])
        app.launch()

        let result = element("probe.nh.tokenScan", in: app)
        XCTAssertTrue(waitUntil(timeout: 90) { result.exists && !result.label.isEmpty }, "没有读到挑令牌的自检结果")
        print("HUBUI|nhentai 挑令牌|\(result.label)")
        XCTAssertFalse(result.label.contains("不对"), "有几组没挑对，见测试结果里的「nhentai 挑令牌」")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// nhentai 的标签译名：安装包里带着构建时下载的那一份，常见标签查得到，作者不翻译，Markdown 小图标清干净了，
    /// 搜索联想按最后一个词拆得对。只打印数量和对错，不打印译名。
    @MainActor
    func testNHentaiBundledTranslations() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "nhTranslations"])
        app.launch()

        let result = element("probe.nh.translations", in: app)
        XCTAssertTrue(waitUntil(timeout: 90) { result.exists && result.label.contains("联想拆词") }, "没有读到标签译名的自检结果")
        print("HUBUI|nhentai 标签译名|\(result.label)")
        XCTAssertFalse(result.label.contains("tag 0 条"), "安装包里没有带标签译名（构建时下载失败了？）")
        XCTAssertFalse(result.label.contains("不对"), "标签译名的自检有一项不对，见测试结果里的「nhentai 标签译名」")
        XCTAssertTrue(result.label.contains("常见标签查到译名：5 / 5"), "常见标签没有全部查到译名")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// nhentai 的界面，接口换成一份假数据，走一遍：
    /// 首页出来最新的 → 「热门」的「查看全部」进热门页面、换时间范围 → 设置里用 API Key 登录（不对的有提示）→ 首页滑到底自动取第二页 → 进详情、加收藏
    /// → 上下滚动读到结尾、右滑回详情并记住看到哪里 → 换成从右往左翻页、从中间往右滑翻一页、往左翻回去、
    /// 从屏幕最左边右滑回详情 → 点标签进标签页、再加一个排除的标签、去掉它 → 收藏夹里有刚收藏的
    /// → 搜索框里打英文、打中文都有联想，选联想填进搜索框再搜 → 浏览历史。
    /// 假数据里没有任何真实内容，所以界面上的文字可以照常记录。
    @MainActor
    func testNHentaiFlowWithFakeData() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "nhFlow"])
        app.launch()

        // 首页。
        let firstGallery = element("nh.gallery.1", in: app)
        XCTAssertTrue(firstGallery.waitForExistence(timeout: 90), "nhentai 的首页上没有出现最新的作品")
        XCTAssertTrue(element("nh.popular.501", in: app).waitForExistence(timeout: 20), "首页上没有出现热门的作品")
        settle(1)
        report("nhentai 的首页", app)

        // 热门页面：从首页「热门」旁边的「查看全部」进去，带名次，换成本周也有。
        let popularAll = element("nh.home.popularAll", in: app)
        XCTAssertTrue(popularAll.waitForExistence(timeout: 20), "首页的「热门」旁边没有「查看全部」")
        popularAll.tap()
        let popularFirst = element("nh.gallery.1001", in: app)
        XCTAssertTrue(popularFirst.waitForExistence(timeout: 20), "点「查看全部」之后没有进入热门页面")
        XCTAssertTrue(popularFirst.label.hasPrefix("1"), "热门页面的第一行前面没有名次 1（现在是「\(popularFirst.label)」）")
        let week = app.buttons["本周"]
        XCTAssertTrue(week.waitForExistence(timeout: 10), "热门页面上没有「本周」")
        week.tap()
        XCTAssertTrue(popularFirst.waitForExistence(timeout: 20), "热门页面换成本周之后没有出现作品")
        report("nhentai 的热门页面", app)
        edgeSwipeBack(in: app)
        XCTAssertTrue(firstGallery.waitForExistence(timeout: 20), "从热门页面右滑没有回到首页")

        // 设置：用 API Key 登录。假数据里不打开真的网页，登录页直接是填 API Key 的样子。
        tabButton("设置", in: app).tap()
        let login = element("nh.settings.login", in: app)
        XCTAssertTrue(login.waitForExistence(timeout: 20), "设置里没有「登录」")
        login.tap()
        let key = element("nh.login.apiKey", in: app)
        XCTAssertTrue(key.waitForExistence(timeout: 20), "点登录之后没有出现填 API Key 的地方")
        key.tap()
        key.typeText("wrong\n")
        let loginError = element("nh.login.error", in: app)
        XCTAssertTrue(loginError.waitForExistence(timeout: 20), "API Key 不对时没有给出提示")
        print("HUBUI|nhentai|API Key 不对时的提示：\(loginError.label)")
        key.tap()
        key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "probe\n")
        let user = element("nh.settings.user", in: app)
        XCTAssertTrue(waitUntil(timeout: 20) { user.exists && user.label.contains("测试用户") }, "登录之后设置里没有显示账号")
        settle(1)
        report("nhentai 的设置", app)

        // 首页滑到底，第二页自动取回来。
        tabButton("首页", in: app).tap()
        let secondPage = element("nh.gallery.26", in: app)
        var swipes = 0
        while !secondPage.exists, swipes < 15 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(secondPage.waitForExistence(timeout: 15), "首页滑到底之后没有自动取下一页")
        print("HUBUI|nhentai|首页往下滑了 \(swipes) 次，第二页取回来了")
        secondPage.tap()

        // 详情：标题、标签、收藏。
        let title = element("nh.detail.title", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 30), "点作品之后没有进入详情页")
        XCTAssertEqual(title.label, "测试作品 26")
        let tag = element("nh.tag.9201", in: app)
        XCTAssertTrue(tag.waitForExistence(timeout: 20), "详情页里没有出现标签")
        XCTAssertTrue(tag.label.contains("测试标签") && tag.label.contains("probe tag"), "标签没有同时显示中文译名和英文原名（现在是「\(tag.label)」）")
        print("HUBUI|nhentai|详情页的标签：\(tag.label)")
        let favorite = element("nh.detail.favorite", in: app)
        XCTAssertTrue(waitUntil(timeout: 20) { favorite.exists && favorite.isEnabled }, "详情页里没有能点的收藏按钮")
        XCTAssertFalse(favorite.label.contains("已收藏"), "还没点过收藏，按钮不应该是已收藏")
        let ribbon = element("nh.favorite.26", in: app)
        XCTAssertFalse(ribbon.exists, "还没收藏，封面上不应该有黄色书签")
        favorite.tap()
        XCTAssertTrue(waitUntil(timeout: 20) { favorite.label.contains("已收藏") }, "点收藏之后按钮没有变成已收藏")
        XCTAssertTrue(ribbon.waitForExistence(timeout: 10), "收藏之后详情页的封面上没有黄色书签")
        settle(1)
        report("nhentai 的详情页", app)

        // 上下滚动读到结尾。
        let read = element("nh.detail.read", in: app)
        XCTAssertTrue(read.label.contains("开始阅读"), "没看过的作品，阅读按钮应当是「开始阅读」")
        read.tap()
        XCTAssertTrue(element("nh.reader.page.0", in: app).waitForExistence(timeout: 30), "点开始阅读之后没有进入阅读页")
        let progress = element("nh.reader.progress", in: app)
        XCTAssertTrue(waitUntil(timeout: 20) { progress.exists && progress.label == "1 / 12" }, "阅读页一开始的进度不是 1 / 12")
        let end = element("nh.reader.end", in: app)
        var readerSwipes = 0
        while !end.exists, readerSwipes < 25 {
            app.swipeUp()
            readerSwipes += 1
        }
        XCTAssertTrue(end.waitForExistence(timeout: 15), "阅读页滑到底没有出现「看完了」")
        print("HUBUI|nhentai|上下滚动往下滑了 \(readerSwipes) 次到结尾，这时的进度：\(progress.exists ? progress.label : "读不到")")
        XCTAssertNotEqual(progress.label, "1 / 12", "滑到结尾之后，进度还停在第 1 张")
        edgeSwipeBack(in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "在阅读页从屏幕左边缘右滑，没有回到详情页")
        XCTAssertTrue(waitUntil(timeout: 20) { read.label.contains("接着看") }, "回到详情页之后，没有记住看到哪里")
        print("HUBUI|nhentai|右滑回到了详情页，阅读按钮变成：\(read.label)")

        // 左右翻页：从预览的第一张进去，在右上角换成左右翻页。
        let preview = element("nh.preview.0", in: app)
        var detailSwipes = 0
        while !(preview.exists && preview.isHittable), detailSwipes < 6 {
            app.swipeUp()
            detailSwipes += 1
        }
        XCTAssertTrue(preview.isHittable, "详情页里点不到第一张预览")
        preview.tap()
        XCTAssertTrue(waitUntil(timeout: 20) { progress.exists && progress.label == "1 / 12" }, "从第一张预览进去，进度不是 1 / 12")
        element("nh.reader.mode", in: app).tap()
        let horizontal = app.buttons["从右往左翻页"]
        XCTAssertTrue(horizontal.waitForExistence(timeout: 10), "阅读页右上角的菜单里没有「从右往左翻页」")
        horizontal.tap()
        settle(1)
        // 从右往左翻：从屏幕中间快速右滑（起点远在最左边那一指宽之外）是下一页。
        // 不用慢慢拖：按页翻的时候拖到一半正好在中线上，翻不翻都有可能。
        app.swipeRight()
        XCTAssertTrue(waitUntil(timeout: 10) { progress.label == "2 / 12" }, "从右往左翻页时往右滑，没有翻到第 2 页（现在是 \(progress.label)）")
        XCTAssertFalse(title.exists, "从中间往右滑应当是翻页，不应该退出阅读页")
        app.swipeLeft()
        XCTAssertTrue(waitUntil(timeout: 10) { progress.label == "1 / 12" }, "从右往左翻页时往左滑，没有翻回第 1 页（现在是 \(progress.label)）")
        report("nhentai 的阅读页（左右翻页）", app)
        edgeSwipeBack(in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "左右翻页时从屏幕最左边右滑，没有回到详情页")
        print("HUBUI|nhentai|从右往左翻页：往右滑翻到下一页、往左滑翻回来、从最左边右滑返回，都对")

        // 标签页。
        var tagSwipes = 0
        while !(tag.exists && tag.isHittable), tagSwipes < 6 {
            app.swipeDown()
            tagSwipes += 1
        }
        tag.tap()
        let taggedFirst = element("nh.gallery.2001", in: app)
        XCTAssertTrue(taggedFirst.waitForExistence(timeout: 20), "点标签之后没有出现这个标签下的作品")
        let firstCondition = element("nh.condition.0", in: app)
        XCTAssertTrue(firstCondition.waitForExistence(timeout: 10), "标签页上面没有显示当前的条件")
        let addCondition = element("nh.condition.add", in: app)
        XCTAssertTrue(firstCondition.isHittable && addCondition.isHittable, "标签页上的条件和「添加标签」点不到")
        // 「添加标签」和条件一样高，不被拉成竖长的一条。
        print("HUBUI|nhentai|标签页条件的高度：\(Int(firstCondition.frame.height))，「添加标签」：\(Int(addCondition.frame.width))×\(Int(addCondition.frame.height))")
        XCTAssertLessThan(addCondition.frame.height, firstCondition.frame.height * 1.5, "「添加标签」被拉得比条件高很多")
        XCTAssertGreaterThan(addCondition.frame.width, addCondition.frame.height * 2, "「添加标签」太窄，字可能没显示出来")
        XCTAssertFalse(element("nh.condition.remove.0", in: app).exists, "只有一个条件时不应该能去掉它")
        report("nhentai 的标签页", app)

        // 在标签页上再加一个「排除」的标签：列表改成按两个条件一起搜。
        element("nh.condition.add", in: app).tap()
        let exclude = app.buttons["排除"]
        XCTAssertTrue(exclude.waitForExistence(timeout: 10), "「添加标签」里没有「排除」")
        exclude.tap()
        let addField = app.searchFields.firstMatch
        XCTAssertTrue(addField.waitForExistence(timeout: 10), "「添加标签」里没有搜索框")
        addField.tap()
        addField.typeText("pro")
        let extra = element("nh.add.suggestion.tag:probe extra", in: app)
        XCTAssertTrue(extra.waitForExistence(timeout: 20), "「添加标签」里打字之后没有出现联想")
        report("nhentai 的添加标签", app)
        extra.tap()
        let secondCondition = element("nh.condition.1", in: app)
        XCTAssertTrue(secondCondition.waitForExistence(timeout: 20), "选了联想之后条件里没有多出一个")
        print("HUBUI|nhentai|加了条件之后：\(firstCondition.label)｜\(secondCondition.label)")
        XCTAssertTrue(
            secondCondition.label.contains("排除") || secondCondition.staticTexts["排除"].exists,
            "选的是排除，条件上没有标出「排除」（现在是「\(secondCondition.label)」）"
        )
        XCTAssertTrue(element("nh.gallery.1001", in: app).waitForExistence(timeout: 20), "加了条件之后列表没有改成按条件搜索")
        report("nhentai 的标签页（两个条件）", app)

        // 去掉加的那个条件，回到只按标签。
        element("nh.condition.remove.1", in: app).tap()
        XCTAssertTrue(waitUntil(timeout: 10) { !secondCondition.exists }, "点 × 之后条件没有去掉")
        XCTAssertTrue(taggedFirst.waitForExistence(timeout: 20), "去掉条件之后列表没有回到这个标签下的作品")

        // 订阅：普通标签不能订阅，作者、社团可以。
        let subscribe = element("nh.list.subscribe", in: app)
        XCTAssertFalse(subscribe.exists, "普通标签的标签页上不应该有订阅按钮")
        edgeSwipeBack(in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "从标签页右滑没有回到详情页")
        // 长按作者的标签，菜单里订阅。
        let artistTag = element("nh.tag.9101", in: app)
        var artistSwipes = 0
        while !(artistTag.exists && artistTag.isHittable), artistSwipes < 6 {
            app.swipeDown()
            artistSwipes += 1
        }
        artistTag.press(forDuration: 1.2)
        let subscribeArtist = app.buttons["订阅这个作者"]
        XCTAssertTrue(subscribeArtist.waitForExistence(timeout: 10), "长按作者的标签，菜单里没有「订阅这个作者」")
        report("nhentai 长按作者标签的菜单", app)
        subscribeArtist.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { artistTag.label.contains("已订阅") }, "订阅之后作者的标签上没有标出已订阅（现在是「\(artistTag.label)」）")
        // 社团的标签页右上角点铃铛订阅。
        let groupTag = element("nh.tag.9301", in: app)
        XCTAssertTrue(groupTag.waitForExistence(timeout: 10), "详情页里没有社团的标签")
        groupTag.tap()
        XCTAssertTrue(subscribe.waitForExistence(timeout: 20), "社团的标签页右上角没有订阅按钮")
        XCTAssertEqual(subscribe.label, "订阅")
        subscribe.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { subscribe.label == "已订阅" }, "点订阅之后按钮没有变成已订阅（现在是「\(subscribe.label)」）")
        edgeSwipeBack(in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "从社团的标签页右滑没有回到详情页")
        // 作者的标签页：刚才长按订阅过，按钮是已订阅。
        artistTag.tap()
        XCTAssertTrue(waitUntil(timeout: 20) { subscribe.exists && subscribe.label == "已订阅" }, "长按订阅过的作者，标签页上的按钮不是已订阅")
        edgeSwipeBack(in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20), "从作者的标签页右滑没有回到详情页")
        edgeSwipeBack(in: app)

        // 首页切到「订阅」：作者（3000、2998……）和社团（2999、2997……）的作品从新到旧排在一起。
        let feedSwitch = element("nh.home.feed", in: app)
        XCTAssertTrue(feedSwitch.waitForExistence(timeout: 20), "从详情页右滑没有回到首页，或者首页顶上没有「最新／订阅」")
        let feedSegment = feedSwitch.buttons["订阅"].exists ? feedSwitch.buttons["订阅"] : app.buttons["订阅"]
        feedSegment.tap()
        let feedFirst = element("nh.gallery.3000", in: app)
        let feedGroup = element("nh.gallery.2999", in: app)
        let feedThird = element("nh.gallery.2998", in: app)
        XCTAssertTrue(feedFirst.waitForExistence(timeout: 20), "首页切到订阅之后没有出现订阅作者的作品")
        XCTAssertTrue(feedGroup.waitForExistence(timeout: 10), "订阅里没有社团的作品")
        XCTAssertTrue(feedThird.waitForExistence(timeout: 10), "订阅里没有作者的第二本")
        XCTAssertTrue(
            feedFirst.frame.minY < feedGroup.frame.minY && feedGroup.frame.minY < feedThird.frame.minY,
            "订阅里作者和社团的作品没有按从新到旧排在一起"
        )
        report("nhentai 的订阅", app)
        // 订阅管理：往左滑取消订阅社团，回来之后订阅里就没有社团的作品了。
        element("nh.feed.manage", in: app).tap()
        let groupRow = element("nh.subscription.9301", in: app)
        XCTAssertTrue(groupRow.waitForExistence(timeout: 20), "订阅管理里没有刚订阅的社团")
        XCTAssertTrue(element("nh.subscription.9101", in: app).exists, "订阅管理里没有刚订阅的作者")
        report("nhentai 的订阅管理", app)
        groupRow.swipeLeft()
        let unsubscribe = app.buttons["取消订阅"]
        XCTAssertTrue(unsubscribe.waitForExistence(timeout: 10), "订阅管理里往左滑没有「取消订阅」")
        unsubscribe.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { !groupRow.exists }, "取消订阅之后社团还在订阅管理里")
        edgeSwipeBack(in: app)
        XCTAssertTrue(feedFirst.waitForExistence(timeout: 20), "从订阅管理右滑没有回到订阅")
        XCTAssertTrue(waitUntil(timeout: 20) { !feedGroup.exists && feedThird.exists }, "取消订阅社团之后，订阅里还有社团的作品")
        let latestSegment = feedSwitch.buttons["最新"].exists ? feedSwitch.buttons["最新"] : app.buttons["最新"]
        latestSegment.tap()
        XCTAssertTrue(firstGallery.waitForExistence(timeout: 20), "首页切回最新之后没有出现最新的作品")
        print("HUBUI|nhentai|订阅：长按作者、标签页铃铛都能订阅，订阅里按从新到旧合在一起，取消订阅之后去掉了")

        // 收藏夹里有刚收藏的那一本。收藏夹里全是收藏的，不挂书签。
        tabButton("收藏", in: app).tap()
        let favoriteRow = element("nh.gallery.26", in: app)
        XCTAssertTrue(favoriteRow.waitForExistence(timeout: 20), "收藏夹里没有刚收藏的那一本")
        XCTAssertFalse(element("nh.favorite.26", in: app).exists || favoriteRow.label.contains("已收藏"), "收藏夹里不应该再挂收藏书签（现在是「\(favoriteRow.label)」）")
        report("nhentai 的收藏", app)

        // 搜索。
        tabButton("搜索", in: app).tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "搜索页上没有搜索框")
        field.tap()
        // 打英文：向网站要联想（假接口给出 probe tag），联想里带着中文译名。
        field.typeText("pro")
        let suggestion = element("nh.suggestion.tag:probe tag", in: app)
        XCTAssertTrue(suggestion.waitForExistence(timeout: 20), "搜索框里打英文之后没有出现联想")
        print("HUBUI|nhentai|打 pro 时的联想：\(suggestion.label)")
        XCTAssertTrue(suggestion.label.contains("测试标签"), "联想里没有中文译名")
        // 打中文：在本机的译名里找。
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "测试")
        XCTAssertTrue(waitUntil(timeout: 20) { suggestion.exists && (field.value as? String) == "测试" }, "搜索框里打中文之后没有出现联想")
        report("nhentai 的搜索联想", app)
        suggestion.tap()
        // 点联想：有的系统版本只把词填进搜索框，有的直接按补全后的词搜索、进到结果页（那里没有搜索框）。两种都算对。
        let searchResult = element("nh.gallery.1001", in: app)
        var searchedByTap = false
        XCTAssertTrue(
            waitUntil(timeout: 15) {
                if searchResult.exists {
                    searchedByTap = true
                    return true
                }
                return field.exists && (field.value as? String)?.contains(#"tag:"probe tag""#) == true
            },
            "选了联想之后，搜索框里不是 tag:\"probe tag\"，也没有直接出现搜索结果"
        )
        if searchedByTap {
            let condition = element("nh.condition.0", in: app)
            XCTAssertTrue(
                condition.waitForExistence(timeout: 10) && condition.label.contains("probe tag"),
                "点联想直接搜索了，但搜的不是 tag:\"probe tag\"（条件是「\(condition.label)」）"
            )
        } else {
            field.typeText("\n")
        }
        print("HUBUI|nhentai|点联想之后：\(searchedByTap ? "直接按补全后的词搜索了" : "词填进了搜索框，按搜索键搜索")")
        XCTAssertTrue(searchResult.waitForExistence(timeout: 20), "搜索之后没有出现结果")
        report("nhentai 的搜索结果", app)

        // 浏览历史。
        tabButton("设置", in: app).tap()
        let history = element("nh.settings.history", in: app)
        XCTAssertTrue(history.waitForExistence(timeout: 20), "设置里没有浏览历史")
        history.tap()
        let historyRow = element("nh.history.26", in: app)
        XCTAssertTrue(historyRow.waitForExistence(timeout: 20), "浏览历史里没有刚才看的那一本")
        // 列表里收藏过的封面上挂着书签。整行可能被合成一个元素，那时书签的「已收藏」在这一行的文字里。
        XCTAssertTrue(element("nh.favorite.26", in: app).exists || historyRow.label.contains("已收藏"), "列表里收藏过的那一本没有标出已收藏（现在是「\(historyRow.label)」）")
        let otherRow = element("nh.history.1", in: app)
        if otherRow.exists {
            XCTAssertFalse(element("nh.favorite.1", in: app).exists || otherRow.label.contains("已收藏"), "没收藏的不应该标已收藏")
        }
        report("nhentai 的浏览历史", app)

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// Pixiv 动图压缩包的读取：同一份本地假文件，比较上游原来的逐字节读取和现在的整块读取，
    /// 看是不是真的快了、内容有没有读错；再核对大图分段加载时切的段有没有漏。真的动图要登录才看得到，云端测不了网络那一段。
    @MainActor
    func testPixivTransferReadsInChunks() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "pixivTransfer"])
        app.launch()

        let result = element("probe.pixiv.transfer", in: app)
        XCTAssertTrue(waitUntil(timeout: 120) { result.exists && result.label.contains("整块读取") }, "没有读到读取速度的自检结果")
        print("HUBUI|Pixiv 动图读取|\(result.label)")
        XCTAssertFalse(result.label.contains("不对"), "读取的自检有一项不对，见测试结果里的「Pixiv 动图读取」")

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// Pixiv 的颜色预设已经去掉：设置向导的「外观与画质」一步里只剩主题模式，没有「主题强调色」。
    ///
    /// 向导不需要登录，也不联网。这个测试停在向导的最后一步，不点「完成设置」，
    /// 所以别的测试进入 Pixiv 时看到的仍然是向导的第一步。
    @MainActor
    func testPixivOnboardingHasNoThemeColorPresets() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "YES", "-hub.lastModule", "pixiv"])
        app.launch()

        let switcher = element("hub.switcher", in: app)
        XCTAssertTrue(switcher.waitForExistence(timeout: 60), "没有直接进入上次使用的应用")
        XCTAssertEqual(switcher.value as? String, "Pixiv")

        let start = app.buttons["开始设置"]
        try XCTSkipUnless(start.waitForExistence(timeout: 30), "没有出现 Pixiv 的设置向导（可能已经走完过）")
        start.tap()

        // 欢迎 → 网络 → 内容过滤 → 外观与画质。
        let next = app.buttons["下一步"]
        XCTAssertTrue(app.staticTexts["步骤 2 / 4"].waitForExistence(timeout: 15), "点「开始设置」后没有进入向导第 2 步")
        next.tap()
        XCTAssertTrue(app.staticTexts["步骤 3 / 4"].waitForExistence(timeout: 15), "没有进入向导第 3 步")
        next.tap()
        XCTAssertTrue(app.staticTexts["步骤 4 / 4"].waitForExistence(timeout: 15), "没有进入向导第 4 步")

        XCTAssertTrue(app.staticTexts["界面主题模式"].waitForExistence(timeout: 10), "向导第 4 步里没有找到「界面主题模式」")
        XCTAssertFalse(app.staticTexts["主题强调色"].exists, "向导第 4 步里不应该再有「主题强调色」")
        report("Pixiv 向导第 4 步", app)

        XCTAssertEqual(app.state, .runningForeground, "测试结束时 App 应该仍在前台运行")
    }

    /// Pixiv 详情页的多图翻页在左侧让出了一条区域（`PixivPagerEdgeGuard`），留给右滑返回。
    ///
    /// 详情页要登录才进得去，所以这里用调试构建里的测试页面（`HubProbe`）来验证。它和详情页是同样的
    /// 结构：导航栈里推入的一页、上下滚动、顶部是左右翻页的图片区，图片区左侧盖着同一个让出区域。
    @MainActor
    func testPagerEdgeGuardLeavesLeftStripToBackSwipe() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "pagerEdgeGuard"])
        app.launch()

        let page = element("probe.page", in: app)
        let root = element("probe.root", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 60), "没有打开翻页测试页面")
        // 页面刚出来时界面还没稳下来，模拟器卡的时候这时去读内容会超时，所以先等一等。
        settle(3)
        XCTAssertEqual(page.label, "1")

        // 在让出区域以外，翻页照常：从中间向左滑到第 2 页，向右滑回第 1 页，再滑到第 2 页。
        XCTAssertTrue(
            dragAcrossPager(in: app, from: 0.8, to: 0.15, until: page, shows: "2"),
            "从图片中间向左滑，没有翻到第 2 页"
        )
        XCTAssertTrue(
            dragAcrossPager(in: app, from: 0.4, to: 0.95, until: page, shows: "1"),
            "从图片中间向右滑，没有翻回第 1 页"
        )
        XCTAssertTrue(
            dragAcrossPager(in: app, from: 0.8, to: 0.15, until: page, shows: "2"),
            "第二次向左滑，没有翻到第 2 页"
        )

        // 轻点：让出区域里的轻点交给它自己的回调（详情页里是打开大图），区域以外的轻点落在图片上。
        let guardTaps = element("probe.guardTaps", in: app)
        let imageTaps = element("probe.imageTaps", in: app)
        pagerPoint(in: app, pointsFromLeft: 22).tap()
        XCTAssertTrue(waitUntil(timeout: 5) { guardTaps.label == "1" }, "轻点让出区域没有触发它的回调")
        pagerPoint(in: app, pointsFromLeft: 200).tap()
        XCTAssertTrue(waitUntil(timeout: 5) { imageTaps.label == "1" }, "轻点让出区域以外的图片，没有触发图片自己的点击")
        XCTAssertEqual(page.label, "2", "轻点不应该翻页")

        // 从让出区域里向右滑：不能翻页。系统会不会把它当成返回由系统决定，这里只记录。
        dragRightAcrossPager(in: app, pointsFromLeft: 30)
        let poppedFromStrip = waitUntil(timeout: 4) { !page.exists }
        if !poppedFromStrip {
            XCTAssertEqual(page.label, "2", "从图片左侧让出的区域向右滑，不应该翻页")
        }
        print("HUBUI|翻页左侧让出区域|从让出区域里（距左边缘 30 点）右滑：\(poppedFromStrip ? "返回了上一级" : "没有翻页，也没有返回")")

        // 在图片区的高度上，从屏幕最左边缘向右滑：必须能返回上一级。
        if !poppedFromStrip {
            dragRightAcrossPager(in: app, pointsFromLeft: 3)
            XCTAssertTrue(waitUntil(timeout: 10) { !page.exists }, "在翻页区域的高度上从屏幕左边缘右滑，没有返回上一级")
            print("HUBUI|翻页左侧让出区域|从屏幕左边缘（距左边缘 3 点）右滑：返回了上一级")
        }
        XCTAssertTrue(root.waitForExistence(timeout: 10), "返回之后没有回到测试首页")

        // 对照：同样的页面不盖让出区域，从同样的位置右滑会怎样。这是系统自己的行为，只记录，不判定。
        app.terminate()
        settle(3)
        let bare = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "pagerWithoutGuard"])
        bare.launch()
        let barePage = element("probe.page", in: bare)
        guard barePage.waitForExistence(timeout: 60) else {
            print("HUBUI|翻页左侧让出区域|对照页面没有打开，跳过对照")
            return
        }
        settle(2)
        for pointsFromLeft in [CGFloat(30), CGFloat(3)] {
            guard barePage.exists else { break }
            if barePage.label != "2" {
                guard dragAcrossPager(in: bare, from: 0.8, to: 0.15, until: barePage, shows: "2") else { break }
            }
            dragRightAcrossPager(in: bare, pointsFromLeft: pointsFromLeft)
            settle(3)
            let outcome: String
            if !barePage.exists {
                outcome = "返回了上一级"
            } else if barePage.label == "1" {
                outcome = "翻回了第 1 页"
            } else {
                outcome = "没有翻页，也没有返回"
            }
            print("HUBUI|翻页左侧让出区域|对照（不盖让出区域）从距左边缘 \(Int(pointsFromLeft)) 点处右滑：\(outcome)")
        }
    }

    /// Pixiv 详情页多图翻页右下角的页码列表（假数据，40 页色块，图片区够高）：轻点弹出列表、点选跳页、
    /// 点列表外面收起；按住页码后上下拖动选页，拖出列表边缘停住会接着翻；按住了没拖就松手，列表留着。
    @MainActor
    func testPixivPageJumpListByTapAndPressDrag() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "pixivPageJump"])
        app.launch()

        let page = element("probe.page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 60), "没有打开页码列表的测试页面")
        // 页面刚出来时界面还没稳下来，模拟器卡的时候这时去读内容会超时，所以先等一等。
        settle(3)
        XCTAssertEqual(page.label, "1")

        let indicator = element("pixiv.pageJump.indicator", in: app)
        let list = element("pixiv.pageJump.list", in: app)
        let imageTaps = element("probe.imageTaps", in: app)
        let contextMenuItem = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "测试菜单"))
            .firstMatch
        func row(_ number: Int) -> XCUIElement {
            element("pixiv.pageJump.page.\(number)", in: app)
        }
        XCTAssertTrue(indicator.exists, "图片右下角没有页码")
        XCTAssertEqual(indicator.value as? String, "1 / 40")
        let indicatorFrame = indicator.frame

        // 轻点页码：在页码上方弹出页码列表，停在当前页（第 1 页高亮）。
        indicator.tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5), "轻点页码之后没有弹出页码列表")
        XCTAssertTrue(waitUntil(timeout: 5) { row(1).isSelected }, "页码列表里当前页（第 1 页）没有高亮")
        // 页码的元素连着外圈 8 点的留白，列表贴着里面的页码摆，所以拿页码的中线比。
        XCTAssertLessThan(list.frame.maxY, indicator.frame.midY, "图片区够高时，页码列表应该在页码上方")
        print("HUBUI|页码列表|轻点页码：列表 \(describe(list.frame))；页码 \(describe(indicator.frame))")

        // 点第 4 页：跳过去，列表收起。
        row(4).tap()
        XCTAssertTrue(waitUntil(timeout: 5) { page.label == "4" }, "在列表里点第 4 页，没有跳到第 4 页")
        XCTAssertTrue(waitUntil(timeout: 5) { !list.exists }, "选了页之后列表没有收起")
        XCTAssertEqual(indicator.value as? String, "4 / 40")

        // 再打开：停在第 4 页。点列表外面（图片上）收起，既不翻页，也不当成点了图片。
        indicator.tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5), "第二次轻点页码没有弹出列表")
        XCTAssertTrue(
            waitUntil(timeout: 5) { row(4).isSelected && row(4).isHittable },
            "重新打开的列表没有停在当前页（第 4 页）"
        )
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 80, dy: indicatorFrame.midY - 120))
            .tap()
        XCTAssertTrue(waitUntil(timeout: 5) { !list.exists }, "点列表外面没有收起列表")
        XCTAssertEqual(page.label, "4", "点列表外面不应该翻页")
        XCTAssertEqual(imageTaps.label, "0", "列表开着时点图片，不应该当成点了图片（详情页里那会打开大图）")

        // 按住页码不松手往下拖 3 行：高亮一路走到第 7 页，松手跳过去；页面本身不能跟着滚动。
        pressIndicatorAndDrag(indicator, rows: 3)
        XCTAssertTrue(
            waitUntil(timeout: 5) { page.label == "7" },
            "按住页码往下拖 3 行，没有跳到第 7 页（现在是第 \(page.label) 页）"
        )
        XCTAssertTrue(waitUntil(timeout: 5) { !list.exists }, "拖动选页松手之后列表没有收起")
        XCTAssertEqual(indicator.frame.minY, indicatorFrame.minY, accuracy: 2, "按住页码拖动时，页面跟着滚动了")
        XCTAssertFalse(contextMenuItem.exists, "长按页码不应该弹出图片的长按菜单")
        print("HUBUI|页码列表|按住页码往下拖 3 行：从第 4 页跳到了第 \(page.label) 页")

        // 往上拖 2 行：第 5 页。
        pressIndicatorAndDrag(indicator, rows: -2)
        XCTAssertTrue(
            waitUntil(timeout: 5) { page.label == "5" },
            "按住页码往上拖 2 行，没有跳到第 5 页（现在是第 \(page.label) 页）"
        )

        // 拖出列表下边缘停住：接着往后翻，一直翻到最后一页。
        pressIndicatorAndDrag(indicator, rows: 6, hold: 3)
        XCTAssertTrue(
            waitUntil(timeout: 5) { page.label == "40" },
            "拖出列表下边缘停住，没有一直翻到最后一页（现在是第 \(page.label) 页）"
        )

        // 在最后一页轻点页码：列表要滚到最后一页那里，并且高亮它；再轻点页码收起。
        indicator.tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5), "在最后一页轻点页码，没有弹出列表")
        XCTAssertTrue(
            waitUntil(timeout: 5) { row(40).isSelected && row(40).isHittable },
            "在最后一页打开的列表没有停在第 40 页"
        )
        indicator.tap()
        XCTAssertTrue(waitUntil(timeout: 5) { !list.exists }, "列表开着时轻点页码，没有收起列表")

        // 拖出列表上边缘停住：接着往前翻，一直翻到第 1 页。
        pressIndicatorAndDrag(indicator, rows: -8.5, hold: 3)
        XCTAssertTrue(
            waitUntil(timeout: 5) { page.label == "1" },
            "拖出列表上边缘停住，没有一直翻到第 1 页（现在是第 \(page.label) 页）"
        )
        XCTAssertEqual(indicator.frame.minY, indicatorFrame.minY, accuracy: 2, "按住页码拖动时，页面跟着滚动了")
        print("HUBUI|页码列表|拖出列表边缘停住：往后翻到了最后一页，往前翻回了第 \(page.label) 页")

        // 按住了没拖就松手：列表留着，也没有弹出图片的长按菜单；再轻点页码收起。
        indicator.press(forDuration: 1.2)
        XCTAssertTrue(list.waitForExistence(timeout: 5), "按住页码没拖就松手，列表应该留着")
        XCTAssertFalse(contextMenuItem.exists, "长按页码不应该弹出图片的长按菜单")
        XCTAssertEqual(page.label, "1", "按住了没拖不应该翻页")
        indicator.tap()
        XCTAssertTrue(waitUntil(timeout: 5) { !list.exists }, "列表开着时轻点页码，没有收起列表")
    }

    /// 图片区很矮（像很宽的长条图）时，页码列表改到页码下方、盖在下面的内容上，照样能点、能拖。
    @MainActor
    func testPixivPageJumpListOpensDownwardOnShortImage() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "pixivPageJumpShort"])
        app.launch()

        let page = element("probe.page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 60), "没有打开页码列表的测试页面（矮图片）")
        settle(3)
        let indicator = element("pixiv.pageJump.indicator", in: app)
        let list = element("pixiv.pageJump.list", in: app)
        XCTAssertTrue(indicator.exists, "图片右下角没有页码")

        indicator.tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5), "轻点页码之后没有弹出页码列表")
        XCTAssertGreaterThan(list.frame.minY, indicator.frame.midY, "图片区很矮时，页码列表应该在页码下方")
        print("HUBUI|页码列表（矮图片）|轻点页码：列表 \(describe(list.frame))；页码 \(describe(indicator.frame))")

        // 列表伸到了图片区外面、盖在下面的内容上：点那一段里的第 6 页照样能跳过去。
        let sixth = element("pixiv.pageJump.page.6", in: app)
        XCTAssertTrue(sixth.isHittable, "图片区外面那一段列表点不到")
        sixth.tap()
        XCTAssertTrue(
            waitUntil(timeout: 5) { page.label == "6" },
            "点图片区外面那一段列表里的第 6 页，没有跳过去（现在是第 \(page.label) 页）"
        )
        XCTAssertTrue(waitUntil(timeout: 5) { !list.exists }, "选了页之后列表没有收起")

        // 往下开时拖动的方向不变：往上拖 3 行是往前翻 3 页。
        pressIndicatorAndDrag(indicator, rows: -3)
        XCTAssertTrue(
            waitUntil(timeout: 5) { page.label == "3" },
            "按住页码往上拖 3 行，没有跳到第 3 页（现在是第 \(page.label) 页）"
        )
        print("HUBUI|页码列表（矮图片）|点列表里的第 6 页、再按住往上拖 3 行：现在是第 \(page.label) 页")
    }

    /// Pixiv 全屏看图（假数据）：多页作品传进来的每一页都是第一页的宽高比，
    /// 每一页还是要按自己的比例显示，不能被拉变形。长按图片的菜单里能保存到本地。
    @MainActor
    func testPixivFullscreenKeepsEachPageAspectRatio() throws {
        let app = makeApp(["-hub.autoEnterLastModule", "NO", "-hub.probe", "pixivFullscreenAspect"])
        app.launch()

        let page = element("probe.page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 60), "没有打开全屏看图的测试页面")
        settle(2)
        XCTAssertEqual(page.label, "2")

        func ratio(_ number: Int) -> CGFloat? {
            let item = element("pixiv.fullscreen.page.\(number)", in: app)
            guard item.exists, item.frame.height > 0 else { return nil }
            return item.frame.width / item.frame.height
        }
        func check(_ number: Int, expected: CGFloat, _ name: String) {
            let matched = waitUntil(timeout: 10) {
                guard let value = ratio(number) else { return false }
                return abs(value - expected) < 0.05
            }
            let measured = ratio(number).map { String(format: "%.2f", $0) } ?? "读不到"
            XCTAssertTrue(
                matched,
                "全屏看图第 \(number) 页（\(name)）的宽高比是 \(measured)，应该是 \(String(format: "%.2f", expected))"
            )
            let frame = element("pixiv.fullscreen.page.\(number)", in: app).frame
            print("HUBUI|全屏看图|第 \(number) 页（\(name)）：\(describe(frame))")
        }

        check(2, expected: 3, "很宽的长条图")

        app.swipeLeft()
        XCTAssertTrue(waitUntil(timeout: 10) { page.label == "3" }, "在全屏看图里向左滑，没有翻到第 3 页")
        check(3, expected: 1.0 / 3, "很高的长条图")

        app.swipeRight()
        XCTAssertTrue(waitUntil(timeout: 10) { page.label == "2" }, "在全屏看图里向右滑，没有翻回第 2 页")
        app.swipeRight()
        XCTAssertTrue(waitUntil(timeout: 10) { page.label == "1" }, "在全屏看图里再向右滑，没有翻回第 1 页")
        check(1, expected: 0.75, "和传进去的比例一样的竖图")

        // 长按图片：菜单里有「保存到本地」（不点，点了会去要相册权限），翻译也还在。
        element("pixiv.fullscreen.page.1", in: app).press(forDuration: 1.2)
        let save = app.buttons["保存到本地"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "全屏看图长按图片，菜单里没有「保存到本地」")
        XCTAssertTrue(app.buttons["翻译图片"].exists, "全屏看图长按图片，菜单里的「翻译图片」不见了")
        print("HUBUI|全屏看图|长按图片的菜单里有「保存到本地」和「翻译图片」")
    }

    // MARK: 辅助方法

    /// 启动页是照着系统「图书」做的书架：两个分区标题都在，四本书互不重叠、都在屏幕以内，
    /// 竖屏的 iPhone 上前三本排在同一排，第四本排在下一排。样子（封面的颜色、圆角、阴影）这里看不到，只能查位置。
    @MainActor
    private func checkLauncherShelf(in app: XCUIApplication) {
        for title in ["应用", "启动"] {
            let header = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
            XCTAssertTrue(header.exists, "启动页上没有「\(title)」这个分区标题")
        }

        // 两个上游应用，加上自己写的哔咔和 nhentai。
        let names = ["ehpanda", "pixiv", "bika", "nhentai"]
        let frames = names.map { element("hub.module.\($0)", in: app).frame }
        let screen = app.frame
        print("HUBUI|启动页|几本书的位置：" + zip(names, frames).map { "\($0) \(describe($1))" }.joined(separator: "；")
            + "；屏幕 \(describe(screen))")

        for (name, frame) in zip(names, frames) {
            XCTAssertFalse(frame.isEmpty, "启动页上没有出现 \(name) 的那本书")
            XCTAssertTrue(screen.contains(frame), "启动页上 \(name) 的那本书有一部分在屏幕外面")
            // 封面是 2:3 的竖长方形，下面还有两三行字，所以整本书一定比它的宽度高出一半以上。
            XCTAssertGreaterThan(frame.height, frame.width * 1.5, "启动页上 \(name) 的那本书不是竖长的封面")
        }
        for first in frames.indices {
            for second in frames.indices where second > first {
                XCTAssertFalse(
                    frames[first].intersects(frames[second]),
                    "启动页上 \(names[first]) 和 \(names[second]) 两本书压在了一起"
                )
            }
        }
        if UIDevice.current.userInterfaceIdiom == .phone, screen.width < screen.height {
            XCTAssertEqual(frames[0].minY, frames[1].minY, accuracy: 1, "竖屏的 iPhone 上，三本书应当排在同一排")
            XCTAssertEqual(frames[1].minY, frames[2].minY, accuracy: 1, "竖屏的 iPhone 上，三本书应当排在同一排")
            XCTAssertLessThan(frames[0].minX, frames[1].minX, "三本书应当按 EhPanda、Pixiv、哔咔的顺序从左到右排")
            XCTAssertLessThan(frames[1].minX, frames[2].minX, "三本书应当按 EhPanda、Pixiv、哔咔的顺序从左到右排")
            // 竖屏的 iPhone 上一排只放得下三本，nhentai 排在第二排的最左边。
            XCTAssertGreaterThan(frames[3].minY, frames[0].maxY, "竖屏的 iPhone 上，nhentai 应当排在第二排")
            XCTAssertEqual(frames[3].minX, frames[0].minX, accuracy: 1, "nhentai 应当排在第二排的最左边")
        }
    }

    /// 在 EhPanda 里走一遍：必要时走过首次启动的两页 → 滑到主页底部点开「AI 热门」→ 从屏幕左边缘右滑返回主页。
    /// 主页的内容不截图也不打印，这里只关心入口在不在、页面能不能打开、侧滑返回管不管用。
    @MainActor
    private func checkEhPandaAIPopularAndEdgeSwipeBack(in app: XCUIApplication, group: String) {
        // 首次启动：勾选成年声明 → 继续 → 选统计级别 → 继续。之前已经走过的话就跳过。
        let declaration = element("first_launch_declaration", in: app)
        let entry = element("home_ai_popular_entry", in: app)
        XCTAssertTrue(
            waitUntil(timeout: 60) { declaration.exists || entry.exists },
            "进入 EhPanda 后既没有出现成年确认页，也没有出现主页"
        )
        if declaration.exists {
            declaration.tap()
            element("first_launch_continue", in: app).tap()
            let level = element("first_launch_level_minimal", in: app)
            XCTAssertTrue(level.waitForExistence(timeout: 30), "成年确认之后没有出现统计选项页")
            level.tap()
            element("first_launch_continue", in: app).tap()
        }

        // 主页：入口在最底部，往上滑到它能点到为止。
        XCTAssertTrue(entry.waitForExistence(timeout: 60), "EhPanda 主页上没有「AI 热门」入口")
        var swipes = 0
        while !entry.isHittable, swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(entry.isHittable, "滑到主页底部后仍然点不到「AI 热门」入口")
        entry.tap()

        // 页面推入之后，主页不在界面层级里了，入口也就找不到了。
        XCTAssertTrue(waitUntil(timeout: 30) { !entry.exists }, "点「AI 热门」入口后没有打开新页面")
        let titleShown = waitUntil(timeout: 10) { app.navigationBars["AI 热门"].exists }
        print("HUBUI|\(group)|「AI 热门」页面已打开，导航栏标题是「AI 热门」：\(titleShown ? "是" : "没有识别到")")

        // 从屏幕左边缘向右滑，应当返回主页。
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 3, dy: 0))
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: target)
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "从屏幕左边缘右滑之后没有返回主页")
        print("HUBUI|\(group)|从屏幕左边缘右滑：已返回主页")
    }

    /// 在图片区上横向拖动，直到页码变成想要的那一页。
    /// 模拟器卡的时候，一次拖动可能没被当成翻页就弹回去了，所以没翻过去就再拖一次，最多三次。
    @MainActor
    private func dragAcrossPager(
        in app: XCUIApplication, from: CGFloat, to: CGFloat, until page: XCUIElement, shows expected: String
    ) -> Bool {
        for attempt in 1...3 {
            dragAcrossPager(in: app, from: from, to: to)
            if waitUntil(timeout: 10, { page.exists && page.label == expected }) {
                if attempt > 1 {
                    print("HUBUI|翻页测试|拖了 \(attempt) 次才翻到第 \(expected) 页（模拟器卡）")
                }
                return true
            }
        }
        return false
    }

    /// 翻页测试页面里图片区上的一个点：距屏幕左边缘 `pointsFromLeft` 点，高度在图片区中间。
    @MainActor
    private func pagerPoint(in app: XCUIApplication, pointsFromLeft: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.3))
            .withOffset(CGVector(dx: pointsFromLeft, dy: 0))
    }

    /// 在图片区上横向拖动，起点和终点用屏幕宽度的比例表示。
    @MainActor
    private func dragAcrossPager(in app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.3))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.3))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    /// 在图片区上从距屏幕左边缘 `pointsFromLeft` 点的地方向右拖到屏幕右侧。
    @MainActor
    private func dragRightAcrossPager(in app: XCUIApplication, pointsFromLeft: CGFloat) {
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3))
        pagerPoint(in: app, pointsFromLeft: pointsFromLeft).press(forDuration: 0.05, thenDragTo: end)
    }

    /// 按住页码，等页码列表出来，再不松手往下（正数）或往上（负数）拖若干行，停 `hold` 秒再松手。
    /// 一行的高度和页码列表（PixivPageJumpModel.rowHeight）一致，是 36 点。
    @MainActor
    private func pressIndicatorAndDrag(_ indicator: XCUIElement, rows: CGFloat, hold: TimeInterval = 0.3) {
        let start = indicator.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: rows * 36))
        start.press(forDuration: 0.8, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: hold)
    }

    /// 系统问「要不要存储密码」的提示框：最多等 `seconds` 秒，出现了就点「以后」。返回有没有点到。
    /// 它弹出来的时机不一定（登录完马上就有，或者过几秒才有），所以要等，不能只看一眼。
    /// 它有时算在 App 里，有时算在系统桌面里，两边都找。
    @MainActor
    @discardableResult
    private func dismissSavePasswordPrompt(in app: XCUIApplication, waitingUpTo seconds: TimeInterval) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var dismissed = false
        _ = waitUntil(timeout: seconds) {
            for host in [app, springboard] {
                for label in ["以后", "Not Now"] {
                    let button = host.buttons[label]
                    if button.exists {
                        print("HUBUI|哔咔|系统问要不要存储密码，点了「\(label)」")
                        button.tap()
                        dismissed = true
                        return true
                    }
                }
            }
            return false
        }
        return dismissed
    }

    /// 底部的一个标签页按钮。新系统的标签栏里它不一定算在 tabBars 下面，两处都找。
    @MainActor
    private func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inTabBar = app.tabBars.buttons[title]
        return inTabBar.exists ? inTabBar : app.buttons[title].firstMatch
    }

    /// 从屏幕左边缘往右滑：系统的返回手势。
    @MainActor
    private func edgeSwipeBack(in app: XCUIApplication) {
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 3, dy: 0))
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: target)
    }

    @MainActor
    private func makeApp(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = languageArguments + arguments
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// 等界面稳定下来（模块自己的启动初始化、转场动画）。
    private func settle(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// 每隔半秒检查一次条件，直到满足或者超时。
    @MainActor
    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return condition()
    }

    private func describe(_ rect: CGRect) -> String {
        "x=\(Int(rect.minX)) y=\(Int(rect.minY)) 宽=\(Int(rect.width)) 高=\(Int(rect.height))"
    }

    /// 截一张图存进测试结果，并把屏幕上的文字打印出来。
    /// 悬浮按钮在场时，还会报告它的位置，以及它有没有压在别的按钮上。
    ///
    /// EhPanda 过了成年确认页之后、哔咔登录之后的界面是站点内容，不截图也不打印：
    /// 这些测试结果会出现在公开仓库的构建记录里。
    @MainActor
    private func report(_ name: String, _ app: XCUIApplication) {
        let switcher = element("hub.switcher", in: app)
        let isInEhPanda = switcher.exists && (switcher.value as? String) == "EhPanda"
        let isOnFirstLaunchPages = element("first_launch_age_wall_title", in: app).exists
            || element("first_launch_analytics_title", in: app).exists
        if isInEhPanda && !isOnFirstLaunchPages {
            print("HUBUI|\(name)|（已经在 EhPanda 的内容页面里，不截图也不记录文字）")
            return
        }
        // 哔咔同理：登录之后看到的是站点内容。没登录时只有登录页，可以记录。
        // 用假数据走流程的那一项不经过启动页，没有悬浮按钮，不受这里影响：假数据里没有真实内容。
        let isInBika = switcher.exists && (switcher.value as? String) == "哔咔"
        if isInBika && !element("bika.login.account", in: app).exists {
            print("HUBUI|\(name)|（已经在哔咔的内容页面里，不截图也不记录文字）")
            return
        }

        // nhentai 不登录就能看到站点内容，从启动页进去之后的页面一律不记录。
        // 用假数据走流程的那一项不经过启动页，没有悬浮按钮，不受这里影响：假数据里没有真实内容。
        if switcher.exists && (switcher.value as? String) == "nhentai" {
            print("HUBUI|\(name)|（已经在 nhentai 的页面里，不截图也不记录文字）")
            return
        }

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        var texts: [String] = []
        var buttons: [(label: String, frame: CGRect)] = []
        var switcherFrame: CGRect?
        do {
            try inspect(app.snapshot(), texts: &texts, buttons: &buttons, switcherFrame: &switcherFrame)
        } catch {
            print("HUBUI|\(name)|（读取界面内容失败：\(error.localizedDescription)）")
        }

        print("HUBUI|\(name)|（共 \(texts.count) 项）")
        for text in texts.prefix(50) {
            print("HUBUI|\(name)|\(text)")
        }
        if let switcherFrame {
            let covered = buttons.filter { $0.frame.intersects(switcherFrame) }.map { $0.label }
            let verdict = covered.isEmpty ? "没有压住别的按钮" : "压住了这些按钮：" + covered.joined(separator: "、")
            print("HUBUI|\(name)|〔悬浮按钮 \(describe(switcherFrame))，屏幕 \(describe(app.frame))，\(verdict)〕")
        }
    }

    private func inspect(
        _ snapshot: any XCUIElementSnapshot,
        texts: inout [String],
        buttons: inout [(label: String, frame: CGRect)],
        switcherFrame: inout CGRect?
    ) {
        let label = String(
            snapshot.label
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
                .prefix(80)
        )

        if snapshot.identifier == "hub.switcher" {
            switcherFrame = snapshot.frame
        } else if snapshot.elementType == .button, !label.isEmpty {
            buttons.append((label, snapshot.frame))
        }

        switch snapshot.elementType {
        case .staticText, .button, .navigationBar, .tab, .textField, .secureTextField, .link:
            if !label.isEmpty, !texts.contains(label) {
                texts.append(label)
            }
        default:
            break
        }
        for child in snapshot.children {
            inspect(child, texts: &texts, buttons: &buttons, switcherFrame: &switcherFrame)
        }
    }
}
