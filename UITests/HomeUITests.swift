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
        let alert = app.alerts["重新开始"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        alert.buttons["重新开始"].tap()

        XCTAssertTrue(app.staticTexts["#1"].waitForExistence(timeout: 4))

        let undo = app.buttons["undo-restart-button"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        undo.tap()
        XCTAssertTrue(app.staticTexts["暂无历史记录"].waitForExistence(timeout: 4))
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
}
