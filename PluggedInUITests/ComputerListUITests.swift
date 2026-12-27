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
