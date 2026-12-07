import XCTest
@testable import VaultModel

final class UnlockTests: XCTestCase {
    func testPattern17SentencePerBiometry() {
        XCTAssertEqual(Biometry.faceID.unlockSentence, "Unlock with Face ID or your passcode.")
        XCTAssertEqual(Biometry.touchID.unlockSentence, "Unlock with Touch ID or your passcode.")
        XCTAssertEqual(Biometry.none.unlockSentence, "Unlock with your passcode.")
    }
}
