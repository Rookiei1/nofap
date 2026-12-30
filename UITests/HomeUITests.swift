import XCTest

final class HomeUITests: XCTestCase {
    func testRestartArchivesRecordOnSameScreenAndUndoRestores() {
        let app = XCUIApplication()
        app.launchArguments = ["-NoFapUseTemporaryStore", "-NoFapOffsetSeconds", "1068136"]
        app.launch()

        let restart = app.buttons["restart-button"]
        XCTAssertTrue(restart.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["暂无历史记录"].waitForExistence(timeout: 4))

        restart.tap()
        let confirm = app.buttons["confirm-restart-button"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["#1"].waitForExistence(timeout: 4))

        let undo = app.buttons["undo-restart-button"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        undo.tap()
        XCTAssertTrue(app.staticTexts["暂无历史记录"].waitForExistence(timeout: 4))
    }

    func testLogUrgeShowsInsightsWithoutArchivingRound() {
        let app = XCUIApplication()
        app.launchArguments = ["-NoFapUseTemporaryStore", "-NoFapOffsetSeconds", "1068136"]
        app.launch()

        let logUrge = app.buttons["log-urge-button"]
        XCTAssertTrue(logUrge.waitForExistence(timeout: 8))
        logUrge.tap()

        let tag = app.buttons["trigger-tag-深夜"]
        XCTAssertTrue(tag.waitForExistence(timeout: 4))
        tag.tap()

        let save = app.buttons["save-urge-button"]
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        save.tap()

        XCTAssertTrue(app.otherElements["insights-card"].waitForExistence(timeout: 4) || app.staticTexts["观察"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["冲动 · 扛住了"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["#1"].exists)
    }

    func testStartTimeEditorOpensFromStartCaption() {
        let app = XCUIApplication()
        app.launchArguments = ["-NoFapUseTemporaryStore"]
        app.launch()

        let startCaption = app.buttons["start-caption-button"]
        XCTAssertTrue(startCaption.waitForExistence(timeout: 8))
        startCaption.tap()

        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()

        XCTAssertTrue(app.buttons["restart-button"].waitForExistence(timeout: 4))
    }

    func testTrendAnalysisSheetOpensAndSwitchesWaveModes() {
        let app = XCUIApplication()
        app.launchArguments = ["-NoFapUseTemporaryStore", "-NoFapOffsetSeconds", "432000"]
        app.launch()

        // Create one archived round so the compact wave card appears on home
        let restart = app.buttons["restart-button"]
        XCTAssertTrue(restart.waitForExistence(timeout: 8))
        restart.tap()
        let confirm = app.buttons["confirm-restart-button"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()

        let openTrend = app.buttons["open-trend-button"]
        XCTAssertTrue(openTrend.waitForExistence(timeout: 4))
        openTrend.tap()

        XCTAssertTrue(app.navigationBars["趋势分析"].waitForExistence(timeout: 4))
        let timelineTab = app.buttons["trend-mode-时间起伏"]
        XCTAssertTrue(timelineTab.waitForExistence(timeout: 4))
        timelineTab.tap()

        let hourlyTab = app.buttons["trend-mode-24h 节律"]
        XCTAssertTrue(hourlyTab.waitForExistence(timeout: 4))
        hourlyTab.tap()

        let close = app.buttons["close-trend-button"]
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        close.tap()

        XCTAssertTrue(app.buttons["restart-button"].waitForExistence(timeout: 4))
    }
}
