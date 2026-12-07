import XCTest

/// The App Store screenshots (vault.md §12): real screens of the app running on a throwaway
/// demo vault (DemoVault, Debug builds only), seeded with the design's fictional accounts from
/// fixed setup keys at a fixed clock, so every run draws the same codes with 18 s left.
/// Run through ios/scripts/app-store-screenshots.sh, which sets up the simulator (6.9", light,
/// default text size, status bar overridden) and composes the frames. Skipped otherwise.
final class AppStoreScreenshots: XCTestCase {
    /// Fictional services under the reserved .example domains; one made-up person.
    private static let accounts: [(service: String, account: String, website: String, key: String)] = [
        ("Alder Pay", "sam.taylor@example.net", "alderpay.example", "TZUU67R7HQCR7GAQPHJG2YOUIY3R5DQP"),
        ("Birch Code", "samtaylor", "birchcode.example", "T2TSSEHAIKBAFKSVCRSMJ5DOEOJKUYOD"),
        ("Fernmail", "sam@example.net", "fernmail.example", "SSZUXTVRZ4TH7BHJ5EYEJJFNNLRYQIHA"),
        ("Heronwick Energy", "4471 2093", "heronwickenergy.example", "M6MH2VPWM7WOKGRHB3IAVXMXDNEA6TKH"),
        ("Kittiwake Drive", "sam.taylor@example.org", "kittiwakedrive.example", "VMI6UN3ZPQM2Y7XEXTZG2VUJRI32LBOI"),
        ("Quayside Notes", "sam@example.net", "quaysidenotes.example", "4SCKII2IU6SMF2T23UIDBVNTAKXD4D4H"),
        ("Tidewater Games", "samt", "tidewatergames.example", "DBB2SFEIZ6AXPIJ56ZMNYNKTSGND2TYL"),
    ]

    /// Frame 3's made-up link (vault.md §12).
    private static let addLink = "otpauth://totp/Birch%20Code:samtaylor?secret=JBSWY3DPEHPK3PXP&issuer=Birch%20Code"
    /// Frame 4's made-up passphrase.
    private static let passphrase = "harbour lantern velvet pine 42"

    /// The backup's file name today (Backup.fileName: the phone's calendar day, not the demo clock).
    private static var backupName: String {
        let d = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "halite-backup-%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }

    /// 1 800 000 012 s: 12 s into a 30 s period, so codes change in 18 s (not the last 5 s).
    private static let clock: TimeInterval = 1_800_000_012

    /// The accounts in the frames: all seven, or the first few when the script asks
    /// (HALITE_DEMO_ACCOUNTS; 6 on 6.3", where a seventh row would sit half under [Add account]).
    private static var shown: [(service: String, account: String, website: String, key: String)] {
        let n = ProcessInfo.processInfo.environment["HALITE_DEMO_ACCOUNTS"].flatMap(Int.init) ?? accounts.count
        return Array(accounts.prefix(n))
    }

    private static var seed: String {
        func link(_ a: (service: String, account: String, website: String, key: String)) -> String {
            let label = "\(a.service):\(a.account)".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
            let issuer = a.service.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
            return "otpauth://totp/\(label)?secret=\(a.key)&issuer=\(issuer)"
        }
        let items: [[String: String]] = shown.map { ["link": link($0), "issuer": $0.service, "website": $0.website] }
        let json = try! JSONSerialization.data(withJSONObject: ["now": clock, "accounts": items] as [String: Any])
        return String(decoding: json, as: UTF8.self)
    }

    func testAppStoreScreenshots() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HALITE_APP_STORE_SCREENSHOTS"] == "1",
                          "run by ios/scripts/app-store-screenshots.sh")
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launchEnvironment["HALITE_DEMO_VAULT"] = Self.seed
        app.launch()

        // 1. Accounts, codes showing, 18 s left.
        XCTAssertTrue(app.staticTexts[Self.shown.last!.service].waitForExistence(timeout: 30), "the demo vault, seeded")
        XCTAssertTrue(app.staticTexts["Codes change in 18 seconds"].exists)
        settle()
        shot("1-accounts")

        // 4. Add account (the simulator has no camera, so no scanner): a made-up link in the field,
        // so [Add] is on.
        app.buttons["Add account"].firstMatch.tap()
        let link = app.textFields["otpauth://…"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        link.typeText(Self.addLink + "\n")
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "the keyboard is away")
        XCTAssertTrue(app.buttons["Add"].isEnabled)
        settle()
        shot("4-add")
        app.buttons["Cancel"].tap()

        // 3. Back up: both passphrases in, acknowledged, Save to a file on.
        app.navigationBars["Accounts"].buttons["More"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let backUpNow = app.buttons["Back up now"]
        for _ in 0..<4 where !backUpNow.isHittable { app.swipeUp() }
        backUpNow.tap()
        let pass = app.secureTextFields["Passphrase"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        // Both shown with their eye buttons (iOS leaves hidden fields out of captures); return after
        // each puts the keyboard away, as a person would before saving.
        for field in ["Passphrase", "Passphrase again"] {
            app.buttons["Show \(field)"].tap()
            let shown = app.textFields[field]
            XCTAssertTrue(shown.waitForExistence(timeout: 2))
            shown.tap()
            shown.typeText(Self.passphrase + "\n")
        }
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "the keyboard is away")
        let saved = app.switches["I've saved it"].firstMatch
        saved.tap()
        XCTAssertEqual(saved.value as? String, "1")
        XCTAssertTrue(app.buttons["Save to a file"].isEnabled)
        settle()
        shot("3-backup")

        // 5. Check backup file: the backup saved for real (to Files, today's name, replacing one
        // left by an earlier run), then opened again from Settings with its passphrase.
        app.buttons["Save to a file"].tap()
        let panelSave = app.buttons["Save"].firstMatch
        XCTAssertTrue(panelSave.waitForExistence(timeout: 30), "the save panel opens")
        panelSave.tap()
        let replace = app.buttons["Replace"].firstMatch
        if replace.waitForExistence(timeout: 3) { replace.tap() }
        XCTAssertTrue(app.staticTexts["Backup saved"].waitForExistence(timeout: 15))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let check = app.buttons["Check backup file"]
        for _ in 0..<4 where !check.isHittable { app.swipeUp() }
        check.tap()
        XCTAssertTrue(app.navigationBars["Check backup file"].waitForExistence(timeout: 5))
        app.buttons["Choose backup file"].tap()
        let file = app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", Self.backupName)).firstMatch
        if !file.waitForExistence(timeout: 10) {
            app.buttons["Browse"].firstMatch.tap()
            if app.cells["On My iPhone"].waitForExistence(timeout: 5) { app.cells["On My iPhone"].tap() }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10), "the saved backup is in Files")
        file.tap()
        let checkPass = app.secureTextFields["Passphrase"]
        XCTAssertTrue(checkPass.waitForExistence(timeout: 5))
        checkPass.tap()
        checkPass.typeText(Self.passphrase + "\n")
        app.buttons["Check"].tap()
        XCTAssertTrue(app.staticTexts["This backup opens with that passphrase."].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["It has all \(Self.shown.count) accounts on this iPhone."].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard is away")
        settle()
        shot("5-check")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.navigationBars["Settings"].buttons.element(boundBy: 0).tap() // back to Accounts

        // 2. Locked (the demo key never opens again, so the screen stays).
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
        app.navigationBars["Accounts"].buttons["More"].tap()
        app.buttons["Lock now"].tap()
        XCTAssertTrue(app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Unlock with Face ID or your passcode."].exists, "Face ID enrolled")
        XCTAssertTrue(app.buttons["Unlock"].waitForExistence(timeout: 5), "past the prompt, [Unlock] showing")
        settle()
        shot("2-locked")
    }

    /// Lets animations finish (sheet slides, the keyboard) before a frame.
    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
