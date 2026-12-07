import UIKit
import XCTest

/// The app end to end in the simulator. Face ID needs enrolling and matching from outside:
/// scripts/ui-test.sh enrols a face and matches it whenever the test puts `matchFace` on the
/// simulator's pasteboard.
final class VaultFlowUITests: XCTestCase {
    static let matchFace = "halite-ui-test: match face"

    /// Asks scripts/ui-test.sh to match the face at the system prompt.
    func matchFace() { UIPasteboard.general.string = Self.matchFace }

    /// A fresh install: set up, add an account by its setup key, see it, lock, unlock with Face ID.
    func testSetUpAddAnAccountLockAndUnlock() {
        let app = XCUIApplication()
        app.launch()

        let setUp = app.buttons["Get started"]
        XCTAssertTrue(setUp.waitForExistence(timeout: 5), "a fresh install starts at Welcome")
        setUp.tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["No accounts yet"].exists)
        snapshot("1-empty")

        app.buttons["Add account"].firstMatch.tap()
        app.buttons["Enter a setup key"].tap()
        app.textFields["Service"].tap()
        app.textFields["Service"].typeText("GitHub")
        app.textFields["Account"].tap()
        app.textFields["Account"].typeText("me@example.net")
        app.textFields["Setup key"].tap()
        app.textFields["Setup key"].typeText("jbsw y3dp ehpk 3pxp")
        app.navigationBars["Enter a setup key"].buttons["Add"].tap()

        let row = app.staticTexts["GitHub"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the new account is listed")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Codes change in'")).firstMatch.exists)
        snapshot("2-account")

        // Edit opens from the row's menu; the setup key is never shown.
        app.staticTexts["GitHub"].press(forDuration: 1.5)
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Delete GitHub…"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.navigationBars["Accounts"].buttons["More"].tap()
        app.buttons["Lock now"].tap()
        XCTAssertTrue(app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5))
        matchFace()
        XCTAssertTrue(app.staticTexts["GitHub"].waitForExistence(timeout: 30), "unlocked with Face ID, the account is back")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
