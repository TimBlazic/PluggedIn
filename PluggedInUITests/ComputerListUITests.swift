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
        // On a small screen it starts below the edge, where the list hasn't made it yet.
        for _ in 0..<4 where !add.waitForExistence(timeout: 3) || !add.isHittable { app.swipeUp() }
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

        XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        XCTAssertTrue(
            app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended
        )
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
        app.buttons["Back"].tap()
        XCTAssertTrue(folder.waitForNonExistence(timeout: 5))

        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        let list = app.collectionViews.firstMatch
        let edge = list.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        edge.press(
            forDuration: 0.05,
            thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        )
        XCTAssertTrue(folder.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        row.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        app.buttons["More"].tap()
        app.buttons["Close Files"].tap()
        XCTAssertTrue(files.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSearchSurvivesResizingAndOpensTheSelectedComputer() {
        continueAfterFailure = false
        let app = launch()
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { device.orientation = original }
        device.orientation = .portrait

        let search = app.buttons["Search"]
        let add = app.buttons["Add computer"]
        XCTAssertTrue(search.isHittable && add.isHittable)
        XCTAssertFalse(search.frame.intersects(add.frame))
        search.tap()
        fill("Search computers", with: "mini", in: app)
        device.orientation = .landscapeLeft
        let field = app.textFields["Search computers"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "mini")
        XCTAssertFalse(app.staticTexts["Office PC"].exists)
        app.staticTexts["Mac mini"].firstMatch.tap()
        let terminal = app.buttons["Terminal"]
        XCTAssertTrue(terminal.waitForExistence(timeout: 5))
        device.orientation = .portrait
        for action in ["Screen", "Terminal", "Files", "Power"] {
            XCTAssertTrue(app.buttons[action].wait(for: \.isHittable, toEqual: true, timeout: 5), "\(action)")
        }
        terminal.tap()
        XCTAssertTrue(app.buttons["Full terminal"].waitForExistence(timeout: 5))
        app.buttons["Full terminal"].tap()
        XCTAssertTrue(app.buttons["Escape"].waitForExistence(timeout: 5))
        let single = app.buttons["Single commands"]
        if !single.exists { app.buttons["More"].tap() }
        XCTAssertTrue(single.waitForExistence(timeout: 5))
    }

    @MainActor
    func testCameraFallbackKeepsManualPairingAvailable() {
        continueAfterFailure = false
        let app = launch()
        app.buttons["Add computer"].tap()
        app.buttons["Open the camera"].tap()
        let manual = app.buttons["Type an address instead"]
        XCTAssertTrue(manual.wait(for: \.isHittable, toEqual: true, timeout: 5))
        manual.tap()
        XCTAssertTrue(app.textFields["Address"].waitForExistence(timeout: 5))
    }

    #if compiler(>=6.4.4) && targetEnvironment(simulator)
        @MainActor
        private func withDuo(
            at angle: CGFloat,
            _ test: @MainActor (XCUIDevice, XCUIHinge, XCUIApplication) -> Void
        )
            throws
        {
            let device = XCUIDevice.shared
            guard let hinge = device.hinge else { throw XCTSkip("Requires an iPhone Duo simulator") }
            continueAfterFailure = false
            let originalAngle = hinge.angle
            let originalOrientation = device.orientation
            defer {
                hinge.angle = originalAngle
                device.orientation = originalOrientation
            }

            device.orientation = .portrait
            hinge.angle = angle
            test(device, hinge, launch())
        }

        @MainActor
        func testDuoFileSearchKeepsItsFilterWhenRotating() throws {
            try withDuo(at: .pi) { device, _, app in
                app.staticTexts["Mac mini"].firstMatch.tap()
                app.buttons["Files"].tap()
                let search = app.buttons["Search"]
                XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 5))
                XCTAssertEqual(search.frame.midX, app.buttons["Upload"].frame.midX, accuracy: 3)
                search.tap()
                let field = app.searchFields.firstMatch
                XCTAssertTrue(field.waitForExistence(timeout: 5))
                field.typeText("Doc")
                let documents = app.buttons["Documents"]
                let desktop = app.buttons["Desktop"]
                XCTAssertTrue(desktop.waitForNonExistence(timeout: 5))
                XCTAssertTrue(documents.exists)
                device.orientation = .landscapeLeft
                let horizontal = app.textFields["Search this folder"]
                XCTAssertTrue(horizontal.waitForExistence(timeout: 5))
                XCTAssertEqual(horizontal.value as? String, "Doc")
                device.orientation = .portrait
                XCTAssertTrue(documents.waitForExistence(timeout: 5))
                XCTAssertFalse(desktop.exists)
            }
        }

        @MainActor
        func testDuoTerminalKeepsKeyboardControlsOnTheSide() throws {
            try withDuo(at: .pi) { _, hinge, app in
                app.staticTexts["Mac mini"].firstMatch.tap()
                app.buttons["Terminal"].tap()
                app.buttons["Full terminal"].tap()
                for angle: CGFloat in [.pi, 0] {
                    hinge.angle = angle
                    let hide = app.buttons["Hide keyboard"]
                    XCTAssertTrue(hide.wait(for: \.isHittable, toEqual: true, timeout: 5))
                    // The mode switch can move into More when the onscreen keyboard takes up space.
                    let x = app.buttons["Back"].frame.midX
                    XCTAssertEqual(hide.frame.midX, x, accuracy: 3)
                    XCTAssertEqual(app.buttons["Paste"].frame.midX, x, accuracy: 3)
                    XCTAssertTrue(app.buttons["Escape"].isHittable)
                }
                app.buttons["Hide keyboard"].tap()
                XCTAssertTrue(
                    app.buttons["Single commands"].wait(for: \.isHittable, toEqual: true, timeout: 5)
                )
            }
        }

        @MainActor
        func testFoldingKeepsActionsAtTheSideAndPreservesSearch() throws {
            try withDuo(at: 0) { device, hinge, app in
                let search = app.buttons["Search"]
                let add = app.buttons["Add computer"]
                let mini = app.staticTexts["Mac mini"].firstMatch
                let office = app.staticTexts["Office PC"].firstMatch

                @MainActor func checkActions(_ name: String, vertical: Bool) {
                    XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 5))
                    XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 5))
                    let snapshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                    snapshot.name = name
                    snapshot.lifetime = .keepAlways
                    self.add(snapshot)
                    if vertical {
                        XCTAssertEqual(search.frame.midX, add.frame.midX, accuracy: 3)
                    } else {
                        XCTAssertEqual(search.frame.midY, add.frame.midY, accuracy: 3)
                    }
                    XCTAssertFalse(search.frame.intersects(add.frame))
                }

                checkActions("Closed", vertical: true)
                XCTAssertLessThan(mini.frame.maxY, office.frame.minY)
                hinge.angle = .pi
                checkActions("Open", vertical: true)
                XCTAssertEqual(mini.frame.midY, office.frame.midY, accuracy: 3)
                device.orientation = .landscapeLeft
                checkActions("Inner portrait", vertical: false)
                device.orientation = .portrait
                hinge.angle = .pi / 2
                checkActions("Book", vertical: true)
                XCTAssertLessThan(mini.frame.maxX, office.frame.minX)
                search.tap()
                fill("Search computers", with: "mini", in: app)
                hinge.angle = 0
                let field = app.textFields["Search computers"]
                XCTAssertTrue(field.waitForExistence(timeout: 5))
                XCTAssertEqual(field.value as? String, "mini")
                XCTAssertTrue(mini.isHittable)
                XCTAssertFalse(office.exists)
            }
        }
    #endif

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
