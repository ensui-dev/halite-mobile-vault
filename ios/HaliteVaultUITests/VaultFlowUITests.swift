import UIKit
import XCTest

/// The app end to end in the simulator. Face ID needs enrolling and matching from outside:
/// scripts/ui-test.sh enrols a face and matches it whenever the test puts `matchFace` on the
/// simulator's pasteboard.
final class VaultFlowUITests: XCTestCase {
    static let matchFace = "halite-ui-test: match face"


    /// Asks scripts/ui-test.sh to match the face at the system prompt.
    func matchFace() { UIPasteboard.general.string = Self.matchFace }


    /// A fresh install: set up, add an account by its setup key, save the required first backup,
    /// see the account, lock, unlock with Face ID.
    func testA_SetUpAddAnAccountBackUpLockAndUnlock() {
        let app = XCUIApplication()
        app.launch()

        let setUp = app.buttons["Get started"]
        XCTAssertTrue(setUp.waitForExistence(timeout: 5), "a fresh install starts at Welcome")
        setUp.tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["No accounts yet"].exists)
        // vault.md §3's empty state: the key form "instead"; no camera here, so no Scan.
        XCTAssertTrue(app.buttons["Enter a setup key instead"].exists)
        XCTAssertFalse(app.buttons["Scan a QR code"].exists)
        snapshot("1-empty")

        app.buttons["Add account"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Paste"].waitForExistence(timeout: 5), "the system paste control")
        XCTAssertFalse(app.buttons["Scan a QR code"].exists, "no camera in the simulator: the option isn't shown")
        snapshot("1b-add")
        app.buttons["Enter a setup key"].tap()
        app.textFields["Service"].tap()
        app.textFields["Service"].typeText("GitHub")
        app.textFields["Account"].tap()
        app.textFields["Account"].typeText("me@example.net")
        app.textFields["Setup key"].tap()
        app.textFields["Setup key"].typeText("jbsw y3dp ehpk 3pxp")
        app.navigationBars["Enter a setup key"].buttons["Add"].tap()

        // The first account: the required backup follows, with no Cancel (vault.md §6).
        XCTAssertTrue(app.navigationBars["Back up your accounts"].waitForExistence(timeout: 10), "the first backup is required")
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertTrue(app.buttons["Delete GitHub instead"].exists, "DM12's way out")
        snapshot("3-backup")
        let pass = app.secureTextFields["Passphrase"]
        pass.tap()
        pass.typeText("correct")
        XCTAssertTrue(app.staticTexts["7 of 12 characters"].exists, "the live count")
        pass.typeText(" horse")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'of 12 characters'")).firstMatch.exists, "13 characters: long enough")
        let again = app.secureTextFields["Passphrase again"]
        again.tap()
        again.typeText("correct horsf")
        XCTAssertTrue(app.staticTexts["The two passphrases don't match."].waitForExistence(timeout: 2))
        again.tap()
        again.typeText(XCUIKeyboardKey.delete.rawValue)
        again.typeText("e")
        XCTAssertFalse(app.staticTexts["The two passphrases don't match."].exists)
        let save = app.buttons["Save to a file"]
        XCTAssertFalse(save.isEnabled, "off until the passphrase is acknowledged")
        // As a person would: scroll the checkbox above the keyboard, then tap it once the list
        // has stopped (a tap during the scroll only stops the scroll).
        let saved = app.switches["I've saved it"].firstMatch
        app.staticTexts["Halite Vault can't recover this passphrase. Keep it somewhere safe."].firstMatch.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        saved.tap()
        XCTAssertEqual(saved.value as? String, "1")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        // The system's save panel (encrypting first takes a few seconds).
        let panelSave = app.buttons["Save"].firstMatch
        XCTAssertTrue(panelSave.waitForExistence(timeout: 30), "the save panel opens")
        snapshot("4-save-panel")
        panelSave.tap()
        // A backup from an earlier run of the test has today's name too.
        let replace = app.buttons["Replace"].firstMatch
        if replace.waitForExistence(timeout: 3) { replace.tap() }
        XCTAssertTrue(app.staticTexts["Backup saved"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'halite-backup-' AND label ENDSWITH '.halb, 1 account.'")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Removing this iPhone’s passcode deletes the key' OR label BEGINSWITH \"Removing this iPhone's passcode deletes the key\"")).firstMatch.exists,
                      "DM29: the passcode warning after saving")
        snapshot("5-saved")
        app.buttons["Done"].tap()

        // vault.md §9: the reminder offer once, then the system's prompt only on [Turn on reminders].
        let offer = app.alerts["Get a reminder when accounts aren't in your backup?"]
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "offered right after the first backup")
        XCTAssertTrue(offer.staticTexts["Halite Vault reminds you at most once a month."].exists)
        snapshot("5b-reminder-offer")
        offer.buttons["Turn on reminders"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5), "the system's notification prompt")
        allow.tap()

        let row = app.staticTexts["GitHub"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the new account is listed")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Codes change in'")).firstMatch.exists)
        snapshot("2-account")

        // A tap copies: "Copied" takes the account line's place, and the code stays (pattern 11).
        row.tap()
        XCTAssertTrue(app.staticTexts["Copied"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["me@example.net"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]{3} [0-9]{3}'")).firstMatch.exists, "the code stays")
        snapshot("2a-copied")
        XCTAssertTrue(app.staticTexts["me@example.net"].waitForExistence(timeout: 4), "back after 2 s")

        // Edit opens from the row's menu; the setup key is never shown.
        app.staticTexts["GitHub"].press(forDuration: 1.5)
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Delete GitHub…"].waitForExistence(timeout: 5))
        // [Copy code] says "Copied" for 2 s (pattern 11).
        app.buttons["Copy code"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Copy code"].waitForExistence(timeout: 4), "back after 2 s")
        // Account is required: the core's sentence; then pattern 12's guard on leaving.
        let accountField = app.textFields["Account"]
        accountField.tap()
        accountField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["The account name can't be empty."].waitForExistence(timeout: 3))
        app.navigationBars.buttons["Cancel"].tap()
        let leave = app.alerts["Leave without saving?"]
        XCTAssertTrue(leave.waitForExistence(timeout: 3))
        XCTAssertTrue(leave.staticTexts["Your changes to GitHub are lost."].exists)
        leave.buttons["Leave"].tap()

        // Website (DM26): a pasted address is saved as the website, by the core.
        app.staticTexts["GitHub"].press(forDuration: 1.5)
        app.buttons["Edit"].tap()
        let websiteField = app.textFields["Website"]
        XCTAssertTrue(websiteField.waitForExistence(timeout: 5))
        websiteField.tap()
        websiteField.typeText("https://github.com/login")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5), "saved")
        app.staticTexts["GitHub"].press(forDuration: 1.5)
        app.buttons["Edit"].tap()
        XCTAssertEqual(app.textFields["Website"].value as? String, "github.com")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Swipe reveals Edit only, never a delete (vault.md §3).
        XCTAssertTrue(app.staticTexts["GitHub"].waitForExistence(timeout: 5))
        app.staticTexts["GitHub"].swipeLeft()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete"].exists)
        snapshot("2b-swipe-edit")
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Delete GitHub…"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.navigationBars["Accounts"].buttons["More"].tap()
        app.buttons["Lock now"].tap()
        XCTAssertTrue(app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Unlock with Face ID or your passcode."].exists, "pattern 17's iOS sentence")
        // §2: after Lock now there's no prompt by itself; it waits for [Unlock].
        sleep(2)
        XCTAssertTrue(app.buttons["Unlock"].isHittable, "no system prompt over the Locked screen")
        app.buttons["Unlock"].tap()
        matchFace()
        XCTAssertTrue(app.staticTexts["GitHub"].waitForExistence(timeout: 30), "unlocked with Face ID, the account is back")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES 'Codes change in [0-9]+ seconds'")).firstMatch.exists,
                      "the countdown is read in words")

        // Settings: the last backup's day, the fixed auto-lock, and the licences.
        openSettings(app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last backup: '")).firstMatch.exists)
        XCTAssertTrue(app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Backup reminders'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Notifications are off for Halite Vault."].exists, "allowed")
        // AutoFill (§9a), off: how to turn it on. Not tapped: the system's prompt is outside the app.
        XCTAssertTrue(reach(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Fill codes in other apps'")).firstMatch, in: app).exists)
        XCTAssertTrue(app.buttons["Turn on AutoFill"].exists)
        XCTAssertTrue(reach(app.staticTexts["Locks after 1 minute away."], in: app).exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Before you remove it, check that your backup file is up to date'")).firstMatch.exists,
                      "DM29: the persistent passcode note")
        snapshot("2c-settings")
        // About: the version from the shared VERSION file and the core's, Copy in its menu.
        let about = reach(app.descendants(matching: .any)["about-version"], in: app)
        XCTAssertTrue(about.label.hasPrefix("Halite Vault ") && about.label.contains("Core "), about.label)
        // Copy is checked by the pasteboard's change count: reading the text back would stop on
        // the system's paste prompt (AboutTests covers the text). The 2 s "Copied" isn't asserted
        // here: the tap waits for the menu to close first, which on a slow run can take most of
        // those 2 s (the account rows' "Copied" is checked above, without a menu).
        let before = UIPasteboard.general.changeCount
        about.press(forDuration: 1)
        app.buttons["Copy"].tap()
        XCTAssertGreaterThan(UIPasteboard.general.changeCount, before, "copied")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Core '")).firstMatch.waitForExistence(timeout: 4),
                      "the core line is back after 2 s")
        reach(app.buttons["Licences"], in: app).tap()
        XCTAssertTrue(app.staticTexts["Rust libraries"].waitForExistence(timeout: 10) || app.staticTexts["RUST LIBRARIES"].exists,
                      "the core's crates, bundled at build time")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Phosphor'")).firstMatch.exists, "HaliteUI's icons")
        snapshot("2d-licences")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Hide codes: dots, [Show] for 10 s, and screen readers hear "code hidden".
        reach(app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Hide codes'")).firstMatch, in: app, up: false).switches.firstMatch.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
        let codeRow = app.descendants(matching: .any)["account-row"].firstMatch
        XCTAssertTrue(codeRow.label.hasSuffix("code hidden"), codeRow.label)
        XCTAssertTrue(app.staticTexts["••• •••"].exists)
        snapshot("2e-hidden")
        app.buttons["Show code for GitHub"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]{3} [0-9]{3}'")).firstMatch.waitForExistence(timeout: 2), "shown")
        XCTAssertFalse(app.buttons["Show code for GitHub"].exists)
        XCTAssertTrue(app.buttons["Hide code for GitHub"].exists, "eye-slash hides it early")
        XCTAssertTrue(app.staticTexts["••• •••"].waitForExistence(timeout: 12), "hidden again after 10 s")

        // Home Screen quick actions (vault.md §9): no camera here, so only Search accounts.
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["Halite Vault"]
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        icon.press(forDuration: 1.5)
        XCTAssertTrue(springboard.buttons["Search accounts"].waitForExistence(timeout: 5))
        XCTAssertFalse(springboard.buttons["Scan a QR code"].exists, "Scan only with a camera")
        snapshot("2f-quick-actions")
        springboard.buttons["Search accounts"].tap()
        // Behind the lock: away for over a minute (the Home Screen steps are slow), the app
        // locks first, and the search opens after the unlock.
        if app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 3) { matchFace() }
        let search = app.searchFields["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the search field is focused")
    }

    /// Opens Settings from the menu, with one tap each: no retries, since a person gets none.
    private func openSettings(_ app: XCUIApplication) {
        app.navigationBars["Accounts"].buttons["More"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 3), "the menu opens on the first tap")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings opens on the first tap")
    }

    /// The backup file the first test saved, in the system picker.
    /// Scrolls the list until `element` can be tapped, as a person would, then lets it settle
    /// (a tap during a scroll only stops the scroll).
    private func reach(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) -> XCUIElement {
        for _ in 0..<4 where !(element.exists && element.isHittable) {
            up ? app.collectionViews.firstMatch.swipeUp() : app.collectionViews.firstMatch.swipeDown()
            Thread.sleep(forTimeInterval: 1)
        }
        return element
    }

    private func pickBackup(_ app: XCUIApplication) {
        app.buttons["Choose backup file"].tap()
        let backupFile = app.cells.containing(NSPredicate(format: "label BEGINSWITH 'halite-backup-'")).firstMatch
        if !backupFile.waitForExistence(timeout: 10) {
            app.buttons["Browse"].firstMatch.tap()
            if app.cells["On My iPhone"].waitForExistence(timeout: 5) { app.cells["On My iPhone"].tap() }
        }
        XCTAssertTrue(backupFile.waitForExistence(timeout: 10), "the saved backup is in Files")
        backupFile.tap()
    }

    /// After the first test, scripts/ui-test.sh deletes the app; its backup stays in Files. A
    /// fresh install restores it from Welcome: a wrong passphrase first, then the right one.
    /// (The key-lost route can't be driven here: the simulator keeps the same biometry state
    /// when Face ID is removed or enrolled again.)
    func testB_RestoreOnAFreshInstall() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 5), "a fresh install starts at Welcome")
        app.buttons["Restore from backup file"].tap()
        pickBackup(app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'halite-backup-' AND label CONTAINS ' · '")).firstMatch.waitForExistence(timeout: 5),
                      "the chosen file by name and date")
        let restorePass = app.secureTextFields["Passphrase"]
        restorePass.tap()
        restorePass.typeText("wrong passphrase")
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'passphrase'")).element(boundBy: 1).waitForExistence(timeout: 30),
                      "a wrong passphrase is said")
        snapshot("7-wrong-passphrase")
        restorePass.tap()
        restorePass.press(forDuration: 1.2)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        restorePass.typeText(XCUIKeyboardKey.delete.rawValue)
        restorePass.typeText("correct horse")
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.staticTexts["Restored 1 account."].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["GitHub"].exists, "restored")
        snapshot("8-restored")

        // From Settings, the same backup merges: nothing is added twice (DM13).
        openSettings(app)
        app.buttons["Restore from backup file"].tap()
        XCTAssertTrue(app.staticTexts["Choose a backup file, then enter its passphrase. Accounts already on this iPhone aren't added twice."].waitForExistence(timeout: 5))
        pickBackup(app)
        let mergePass = app.secureTextFields["Passphrase"]
        mergePass.tap()
        mergePass.typeText("correct horse")
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.staticTexts["That account was already here."].waitForExistence(timeout: 30))
        snapshot("9-merged")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "nothing added: back where it started")

        // Check backup file (§7a): one more account here, then the backup lacks it.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Add account"].firstMatch.tap()
        app.buttons["Enter a setup key"].tap()
        app.textFields["Service"].tap()
        app.textFields["Service"].typeText("Bank")
        app.textFields["Account"].tap()
        app.textFields["Account"].typeText("me@example.net")
        app.textFields["Setup key"].tap()
        app.textFields["Setup key"].typeText("krsx g5ct mvrx ezlu")
        app.navigationBars["Enter a setup key"].buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Bank"].waitForExistence(timeout: 10))

        // §10 at the largest accessibility size, codes hidden: the rows stack, with [Show] beside
        // the code. Relaunched with both set, then back as it was.
        app.terminate()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-hide-codes", "YES"]
        app.launch()
        if app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5) { matchFace() }
        // The backup banner comes first, its [Back up] under the sentence; then the rows.
        let backUp = app.buttons["Back up"]
        XCTAssertTrue(backUp.waitForExistence(timeout: 30), "unlocked, with the banner")
        XCTAssertTrue(backUp.isHittable)
        Thread.sleep(forTimeInterval: 2)   // the simulator's Face ID overlay fades out after the unlock
        snapshot("9a-ax5-banner")
        let show = reach(app.buttons["Show code for GitHub"], in: app)
        XCTAssertTrue(show.isHittable, "codes hidden, [Show] beside the code")
        snapshot("9a-ax5-rows")
        // Scrolled: the pinned "Codes change in…" header stays on top with the rows under it.
        app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        snapshot("9a-ax5-pinned")
        app.terminate()
        app.launchArguments = []
        app.launch()
        if app.staticTexts["Halite Vault is locked"].waitForExistence(timeout: 5) { matchFace() }
        XCTAssertTrue(app.staticTexts["Bank"].waitForExistence(timeout: 30))

        openSettings(app)
        reach(app.buttons["Check backup file"], in: app).tap()
        XCTAssertTrue(app.navigationBars["Check backup file"].waitForExistence(timeout: 5))
        pickBackup(app)
        let checkPass = app.secureTextFields["Passphrase"]
        checkPass.tap()
        checkPass.typeText("correct horse")
        app.buttons["Check"].tap()
        XCTAssertTrue(app.staticTexts["This backup opens with that passphrase."].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["1 account on this iPhone isn't in it."].exists)
        snapshot("9b-checked")
        app.buttons["check-back-up-now"].tap()
        XCTAssertTrue(app.navigationBars["Back up your accounts"].waitForExistence(timeout: 5), "[Back up now] opens Back up")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        // §8: Back up now carries the banner's sentence while changes aren't backed up.
        let backUpNow = reach(app.buttons["Back up now"], in: app)
        XCTAssertTrue((backUpNow.value as? String)?.hasSuffix(", 1 account isn't in your backup yet.") == true,
                      String(describing: backUpNow.value))

        // The row's menu: Delete… (last) and §5's confirmation.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["Bank"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["Delete…"].waitForExistence(timeout: 3))
        snapshot("9c-row-menu")
        app.buttons["Delete…"].tap()
        let confirm = app.alerts["Delete Bank (me@example.net)?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertTrue(confirm.staticTexts["You'll need the service's setup link or QR code again to add it back."].exists)
        confirm.buttons["Delete Bank"].tap()
        XCTAssertTrue(app.staticTexts["Bank"].waitForNonExistence(timeout: 5), "deleted")
        XCTAssertTrue(app.staticTexts["GitHub"].exists)
        openSettings(app)

        // Delete all accounts and start over (DM14): typing "delete" turns the button on.
        // The last row, below the passcode note: scrolled to, as a person would.
        reach(app.buttons["Delete all accounts and start over…"], in: app).tap()
        // One account left: the alert names it (§8).
        let deleteAll = app.alerts["Delete GitHub (me@example.net) from this iPhone?"]
        XCTAssertTrue(deleteAll.waitForExistence(timeout: 5))
        XCTAssertTrue(deleteAll.staticTexts["Only a backup file can bring it back. Type “delete” to confirm."].exists)
        let delete = app.alerts.buttons["Delete account"]
        XCTAssertFalse(delete.isEnabled)
        app.alerts.textFields.firstMatch.typeText("delete")
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 10), "back to Welcome")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
