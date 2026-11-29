import XCTest

/// 双端 UI 冒烟测试。
///
/// 只验证「窗口起来了、主要导航可点、关键控件在位」这三件事 —— 计划任务 6 要求的
/// 核心流程靠手工验收记录（`frontend/apple/README.md`），自动化这里不重复。
///
/// 启动参数 `-sonata-skip-bootstrap` 跳过云同步，让 UI 测试不依赖联网启动。
final class SonataUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sonata-skip-bootstrap"]
        app.launch()
        return app
    }

    func testLaunchesIntoShellWithoutLogin() {
        let app = launchApp()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "应用应在前台运行")

        XCTAssertTrue(app.textFields["home.search"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.secureTextFields["访问口令"].exists)
    }

    func testMacSidebarNavigatesEveryTab() throws {
        #if os(macOS)
        let app = launchApp()
        for tab in ["home", "discover", "library", "settings"] {
            let button = app.buttons["sidebar.\(tab)"]
            XCTAssertTrue(button.waitForExistence(timeout: 20), "侧栏缺少 \(tab) 入口")
            button.click()
            // 侧栏按钮点完后应用仍在运行即视为切换成功；崩溃会在这里暴露。
            XCTAssertEqual(app.state, .runningForeground)
        }
        #else
        throw XCTSkip("侧栏只存在于 macOS 布局")
        #endif
    }

    func testSearchFieldIsReachable() throws {
        #if os(macOS)
        let app = launchApp()
        let sidebarHome = app.buttons["sidebar.home"]
        XCTAssertTrue(sidebarHome.waitForExistence(timeout: 20))
        sidebarHome.click()

        let field = app.textFields["home.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "首页应有搜索框")
        field.click()
        field.typeText("晴天")
        XCTAssertEqual(field.value as? String, "晴天")
        #else
        let app = launchApp()
        let field = app.textFields["home.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "首页应有搜索框")
        let window = app.windows.firstMatch
        XCTAssertTrue(window.frame.contains(field.frame), "搜索框应完整显示在手机窗口内")
        let greeting = app.staticTexts["今天想听点什么？"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(greeting.frame.minY, field.frame.maxY, "首页内容应从搜索框下方开始")
        let homeTab = app.tabBars.buttons["首页"]
        XCTAssertTrue(homeTab.exists && homeTab.isHittable, "首页标签应可见且可点击")
        #endif
    }

    func testMiniPlayerHiddenUntilSomethingPlays() {
        let app = launchApp()
        // 空队列时播放条不渲染（与 Flutter `PlayerBar` 一致）。
        XCTAssertFalse(app.otherElements["miniplayer.bar"].exists, "没有歌曲时不应出现迷你播放条")
    }

    func testSelectingQQDismissesSourceSheetOnFirstTap() throws {
        #if os(iOS)
        let app = launchApp()
        let sourceButton = app.buttons["home.source"]
        XCTAssertTrue(sourceButton.waitForExistence(timeout: 10))

        sourceButton.tap()
        XCTAssertTrue(app.staticTexts["选择音源"].waitForExistence(timeout: 5))
        let qqOption = app.buttons["QQ 音乐"]
        XCTAssertTrue(qqOption.waitForExistence(timeout: 5))
        qqOption.tap()

        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: qqOption)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 3), .completed)
        let sourceIsQQ = NSPredicate(format: "label == %@ AND hittable == true", "QQ")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: sourceIsQQ, object: sourceButton)], timeout: 3), .completed)

        app.tabBars.buttons["发现"].tap()
        let discoverSource = app.buttons["discover.source"]
        XCTAssertTrue(discoverSource.waitForExistence(timeout: 5))
        XCTAssertEqual(discoverSource.label, "QQ")

        discoverSource.tap()
        let netease = app.buttons["网易云音乐"]
        XCTAssertTrue(netease.waitForExistence(timeout: 5))
        netease.tap()
        let discoverIsNetease = NSPredicate(format: "label == %@ AND hittable == true", "网易云")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: discoverIsNetease, object: discoverSource)], timeout: 3), .completed)
        app.tabBars.buttons["首页"].tap()
        XCTAssertEqual(sourceButton.label, "网易云")
        #else
        throw XCTSkip("验证 iPhone 的音源弹窗触控")
        #endif
    }
}
