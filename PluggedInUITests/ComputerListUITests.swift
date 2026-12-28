import XCTest

nonisolated final class ComputerListUITests: XCTestCase {
    @MainActor
    func testAddsAndDeletesAComputer() {
        continueAfterFailure = false
        let app = launch()

        app.buttons["Add computer"].tap()
        app.buttons["Type an address instead"].tap()
        fill("Name", with: "Studio", in: app)
        fill("Address", with: "studio.example.ts.net", in: app)
        fill("User name", with: "ana", in: app)
        app.buttons["Next"].tap()
        let same = app.buttons["Same on both"]
        XCTAssertTrue(same.waitForExistence(timeout: 5))
        same.tap()
        let password = app.secureTextFields["Password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        password.typeText("test")
        app.buttons["Pair"].tap()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()

        let computer = app.staticTexts["Studio"]
        XCTAssertTrue(computer.waitForExistence(timeout: 5))
        computer.tap()

        app.buttons["More"].tap()
        app.buttons["Delete computer"].tap()
        let confirm = app.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["Add computer"].waitForExistence(timeout: 5))
        XCTAssertFalse(computer.exists)
    }

    @MainActor
    func testAddsAMacFromICloud() {
        continueAfterFailure = false
        let app = launch()
        let add = app.buttons["Add MacBook Air"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        // It may lie half under the edge of the screen, where a tap doesn't reach it.
        app.swipeUp()
        add.tap()
        XCTAssertTrue(app.staticTexts["Allow this iPhone on MacBook Air"].waitForExistence(timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["MacBook Air"].exists)
    }

    @MainActor
    func testAnOpenFormStillWorksAfterReturningToTheApp() {
        let app = launch()
        app.buttons["Add computer"].tap()

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()

        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 5))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testGoesBackThroughFolders() {
        continueAfterFailure = false
        let app = launch()
        app.staticTexts["Mac mini"].firstMatch.tap()
        let files = app.buttons["Files"]
        XCTAssertTrue(files.waitForExistence(timeout: 5))
        files.tap()

        let folder = app.navigationBars["Documents"]
        let row = app.buttons["Documents"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.buttons["Back"].tap()
        XCTAssertTrue(folder.waitForNonExistence(timeout: 5))

        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        edge.press(
            forDuration: 0.05,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        )
        XCTAssertTrue(folder.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        row.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        app.buttons["More"].tap()
        app.buttons["Close Files"].tap()
        XCTAssertTrue(files.waitForExistence(timeout: 5))
    }

    /// Returns once the opening animation is over, because a tap during it only skips it.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.images["logo"].waitForNonExistence(timeout: 10))
        return app
    }

    @MainActor
    private func fill(_ field: String, with text: String, in app: XCUIApplication) {
        let textField = app.textFields[field]
        XCTAssertTrue(textField.waitForExistence(timeout: 5))
        textField.tap()
        textField.typeText(text)
    }
}
