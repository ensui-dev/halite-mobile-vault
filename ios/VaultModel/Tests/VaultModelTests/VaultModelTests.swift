import HaliteCore
import XCTest
@testable import VaultModel

/// The same cases as the Android app's SetupKeyTest and CountdownTest.
final class SetupKeyTests: XCTestCase {
    func testSpacesDashesAndCaseDontMatter() {
        XCTAssertEqual(SetupKey.normalise("jbsw y3dp-ehpk 3pxp"), "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(SetupKey.normalise("JBSWY3DPEHPK3PXP=="), "JBSWY3DPEHPK3PXP")
    }

    func testKeysWithOtherCharactersAreRefused() {
        XCTAssertNil(SetupKey.normalise("JBSWY3DP1"))
        XCTAssertNil(SetupKey.normalise("   "))
        XCTAssertNil(SetupKey.link(service: "GitHub", account: "me", key: "not a key!"))
    }

    func testTheLinkIsTheOneAQrCodeWouldHold() {
        XCTAssertEqual(
            SetupKey.link(service: " GitHub ", account: "me@example.net", key: "jbsw y3dp ehpk 3pxp"),
            "otpauth://totp/GitHub:me%40example.net?secret=JBSWY3DPEHPK3PXP&issuer=GitHub")
        XCTAssertEqual(SetupKey.link(service: "My Bank", account: "me", key: "JBSWY3DPEHPK3PXP"),
                       "otpauth://totp/My%20Bank:me?secret=JBSWY3DPEHPK3PXP&issuer=My%20Bank")
        XCTAssertEqual(SetupKey.link(service: "", account: "me", key: "JBSWY3DPEHPK3PXP"), "otpauth://totp/me?secret=JBSWY3DPEHPK3PXP")
    }

    func testMoreOptionsAddOnlyWhatDiffersFromTheDefaults() {
        let key = "JBSWY3DPEHPK3PXP"
        XCTAssertEqual(SetupKey.Options().summary, "6 digits, every 30 s, SHA-1")
        XCTAssertEqual(
            SetupKey.link(service: "GitHub", account: "me", key: key, options: .init(digits: 8, period: 60, algorithm: .sha256)),
            "otpauth://totp/GitHub:me?secret=\(key)&issuer=GitHub&digits=8&period=60&algorithm=SHA256")
    }

    func testTheCoreAcceptsTheLink() throws {
        let vault = try VaultStore(dir: NSTemporaryDirectory() + UUID().uuidString).create(dataKey: try newDataKey(), wrappedKey: Data([1]))
        let link = try XCTUnwrap(SetupKey.link(service: "GitHub", account: "me", key: "JBSWY3DPEHPK3PXP", options: .init(digits: 8, period: 60)))
        _ = try vault.addLink(link: Data(link.utf8))
        let code = try XCTUnwrap(try vault.codes(unixTime: 59).first)
        XCTAssertEqual(code.period, 60)
        XCTAssertEqual(code.digits.count, 8)
    }
}

final class CountdownTests: XCTestCase {
    func testTheTitleFollowsThePeriodMostAccountsUse() {
        XCTAssertEqual(Countdown.mainPeriod([30, 30, 60]), 30)
        XCTAssertEqual(Countdown.mainPeriod([60, 60, 30]), 60)
        XCTAssertEqual(Countdown.mainPeriod([60]), 60)
    }

    func testATieGoesToTheShorterPeriodAndNoAccountsTo30() {
        XCTAssertEqual(Countdown.mainPeriod([60, 30]), 30)
        XCTAssertEqual(Countdown.mainPeriod([]), 30)
    }
}

final class RevealTests: XCTestCase {
    func testOneCodeShowsForTenSeconds() {
        let t = Date(timeIntervalSince1970: 1_000)
        var r = Reveal()
        XCTAssertFalse(r.isShown(1, at: t))
        r.show(1, at: t)
        XCTAssertTrue(r.isShown(1, at: t.addingTimeInterval(9.9)))
        XCTAssertFalse(r.isShown(1, at: t.addingTimeInterval(10)))
        XCTAssertFalse(r.isShown(2, at: t))
        r.show(2, at: t)
        XCTAssertFalse(r.isShown(1, at: t), "showing another hides the first")
        r.hide()
        XCTAssertFalse(r.isShown(2, at: t))
    }
}

final class BiometryChangeTests: XCTestCase {
    let a = Data([1, 2, 3]), b = Data([4, 5, 6])

    func testTheSameFacesAreNoChange() {
        XCTAssertFalse(biometryChanged(recorded: a, current: a))
        XCTAssertFalse(biometryChanged(recorded: nil, current: nil))
    }

    func testRemovingFaceIDEntirelyIsNoChange() {
        XCTAssertFalse(biometryChanged(recorded: a, current: nil))
    }

    func testAddingBiometricsIsAChange() {
        XCTAssertTrue(biometryChanged(recorded: nil, current: a))
    }

    func testOtherFacesAreAChange() {
        XCTAssertTrue(biometryChanged(recorded: a, current: b))
    }
}

final class MaskedTests: XCTestCase {
    func testDotsKeepTheGrouping() {
        XCTAssertEqual(Masked.code("123 456"), "••• •••")
        XCTAssertEqual(Masked.code("1234 5678"), "•••• ••••")
    }
}
