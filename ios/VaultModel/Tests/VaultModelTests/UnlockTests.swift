import LocalAuthentication
import Security
import XCTest
@testable import VaultModel

final class UnlockTests: XCTestCase {
    func testPattern17SentencePerBiometry() {
        XCTAssertEqual(Biometry.faceID.unlockSentence, "Unlock with Face ID or your passcode.")
        XCTAssertEqual(Biometry.touchID.unlockSentence, "Unlock with Touch ID or your passcode.")
        XCTAssertEqual(Biometry.none.unlockSentence, "Unlock with your passcode.")
    }

    private func la(_ code: LAError.Code) -> Error { NSError(domain: LAErrorDomain, code: code.rawValue) }
    private func os(_ status: OSStatus) -> Error { NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }

    func testCancelsAreSilent() {
        for code in [LAError.userCancel, .systemCancel, .appCancel] {
            XCTAssertEqual(keyGuardError(from: la(code)), .cancelled, "\(code)")
        }
        XCTAssertEqual(keyGuardError(from: os(errSecUserCanceled)), .cancelled)
    }

    func testAPromptAskedForTooEarlyIsNotInteractive() {
        XCTAssertEqual(keyGuardError(from: la(.notInteractive)), .notInteractive)
        XCTAssertEqual(LAError.notInteractive.rawValue, -1004)
    }

    func testTheCodeSeenOnTestFlightGetsVaultsLineNotTheSystemsText() {
        // TestFlight 0.2.0 (2) showed "Error Domain=com.apple.LocalAuthentication Code=6 "(null)"":
        // a positive code, not a public LAError (those are negative), so it's an unexpected failure.
        XCTAssertEqual(keyGuardError(from: NSError(domain: "com.apple.LocalAuthentication", code: 6)), .unlockFailed)
    }

    func testAMissingKeyIsKeyLost() {
        XCTAssertEqual(keyGuardError(from: os(errSecItemNotFound)), .noKey)
    }

    func testEverythingElseIsUnlockFailedInVaultsWords() {
        for code in [LAError.authenticationFailed, .biometryLockout, .invalidContext, .passcodeNotSet, .biometryNotAvailable] {
            XCTAssertEqual(keyGuardError(from: la(code)), .unlockFailed, "\(code)")
        }
        XCTAssertEqual(keyGuardError(from: os(errSecDecode)), .unlockFailed, "a Secure Enclave decrypt failure")
        XCTAssertEqual(keyGuardError(from: NSError(domain: "Other", code: 1)), .unlockFailed)
        XCTAssertEqual(KeyGuardError.unlockFailed.errorDescription,
                       "Halite Vault couldn't unlock. Try again, and if it keeps failing, restart your iPhone.")
    }

    func testOurOwnErrorsPassThrough() {
        for e in [KeyGuardError.cancelled, .noKey, .notInteractive, .unlockFailed] {
            XCTAssertEqual(keyGuardError(from: e), e)
        }
    }
}
