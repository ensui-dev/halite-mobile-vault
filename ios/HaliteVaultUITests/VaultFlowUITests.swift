import UIKit
import XCTest

/// The app end to end in the simulator: setup, lock, and unlock through the system's Face ID
/// prompt. Face ID needs enrolling and matching from outside: scripts/ui-test.sh enrols a face
/// and matches it whenever the test puts `matchFace` on the simulator's pasteboard.
final class VaultFlowUITests: XCTestCase {
    static let matchFace = "halite-ui-test: match face"

    /// Asks scripts/ui-test.sh to match the face at the system prompt.
    func matchFace() { UIPasteboard.general.string = Self.matchFace }

    func testSetUpLockAndUnlockWithFaceID() {
        let app = XCUIApplication()
        app.launchArguments = []
        app.launch()

        let setUp = app.buttons["Set up Halite Vault"]
        if setUp.waitForExistence(timeout: 5) {
            setUp.tap()
        } else {
            // A vault from an earlier run: unlock it first.
            XCTAssertTrue(app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5))
            matchFace()
        }
        XCTAssertTrue(app.navigationBars["Halite Vault"].waitForExistence(timeout: 30), "the codes screen after setup or unlock")

        app.navigationBars["Halite Vault"].buttons["Lock"].tap()
        XCTAssertTrue(app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5))
        // Locked opens the system prompt by itself; the script matches the face.
        matchFace()
        XCTAssertTrue(app.navigationBars["Halite Vault"].waitForExistence(timeout: 30), "unlocked with Face ID")
    }
}
