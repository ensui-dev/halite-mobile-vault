package sh.halite.vault

import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.onNodeWithTag
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.printToString
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.tryPerformAccessibilityChecks
import androidx.compose.ui.test.junit4.accessibility.disableAccessibilityChecks
import androidx.compose.ui.test.junit4.accessibility.enableAccessibilityChecks
import androidx.compose.ui.test.onRoot
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import sh.halite.vault.ui.HaliteVaultApp
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.unit.dp
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The screens on a real device with the real Rust core (a vault in a temporary folder).
 * Only the Keystore and the prompt are stand-ins: a software key, and a prompt that
 * confirms at once. Accessibility checks run on every screen touched.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class VaultUiTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val link = "otpauth://totp/GitHub:me@example.net?secret=JBSWY3DPEHPK3PXP&issuer=GitHub"
    private val forge = "otpauth://totp/Forge:ops@example.net?secret=KRSXG5CTMVRXEZLU&issuer=Forge"

    private class SoftwareGuard : KeyGuard {
        var key: SecretKey? = null
        /** Stands in for the phone's screen lock (none: pattern 17's no-screen-lock state). */
        @Volatile var screenLock = Availability.READY
        override fun availability() = screenLock
        override fun keyExists() = key != null
        override fun createKey() {
            key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        }
        override fun deleteKey() {
            key = null
        }
        /** Stands in for a fingerprint or face change (the canary, on a phone). */
        @Volatile var enrolmentChange = false
        override fun enrolmentChanged() = enrolmentChange
        override fun renewEnrolmentCheck() {
            enrolmentChange = false
        }
        override fun wrapCipher(): Cipher =
            Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key ?: throw NoKeyException()) }
        override fun unwrapCipher(wrapped: ByteArray): Cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.DECRYPT_MODE, key ?: throw NoKeyException(), GCMParameterSpec(128, wrapped, 0, Wrapped.IV_LEN))
        }
    }

    private class TestHost(override val model: AppModel) : VaultHost {
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        /** Stands in for the reminder or an app shortcut opening the app (MainActivity's intents). */
        val next = kotlinx.coroutines.flow.MutableStateFlow<OpenNext?>(null)
        override val openNext: kotlinx.coroutines.flow.StateFlow<OpenNext?> = next
        override fun openedNext() {
            next.value = null
        }
        override fun launch(block: suspend AppModel.() -> Unit) {
            scope.launch { model.block() }
        }
    }

    private lateinit var host: TestHost
    /** The text size and direction the app is shown with (null: the phone's own size). */
    private var fontScale by androidx.compose.runtime.mutableStateOf<Float?>(null)
    private var direction by androidx.compose.runtime.mutableStateOf(androidx.compose.ui.unit.LayoutDirection.Ltr)
    /** The phone's theme as the app sees it (null: the phone's own). */
    private var night by androidx.compose.runtime.mutableStateOf<Boolean?>(null)
    private val guard = SoftwareGuard()
    /** The person dismisses the system prompt (the locked screen then waits for [Unlock]). */
    @Volatile private var dismissPrompt = false
    /** The system prompt fails (a lockout): the locked screen says Vault's sentence. */
    @Volatile private var failPrompt = false

    @Before fun start() {
        // The Add screen opens the scanner on a phone with a camera; the permission dialog
        // would cover the app under test, so the camera is allowed up front.
        InstrumentationRegistry.getInstrumentation().uiAutomation
            .grantRuntimePermission(InstrumentationRegistry.getInstrumentation().targetContext.packageName, android.Manifest.permission.CAMERA)
        // Display settings persist on the phone: every test starts with codes shown.
        sh.halite.vault.ui.AppPrefs(InstrumentationRegistry.getInstrumentation().targetContext).run {
            changeHideCodes(false)
            changeAppearance(sh.halite.vault.ui.Appearance.SYSTEM)
        }
        val dir = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir.resolve("ui-test-${System.nanoTime()}")
        val model = AppModel(CoreStore(dir.resolve("vault").path), guard, { cipher, _, _, _ -> if (failPrompt) throw sh.halite.vault.PromptFailedException(7, "Too many attempts. Try again later.") else if (dismissPrompt) throw sh.halite.vault.CancelledException() else cipher }, Dispatchers.IO)
        host = TestHost(model)
        compose.enableAccessibilityChecks()
        compose.setContent {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val config = androidx.compose.ui.platform.LocalConfiguration.current
            val shown = night?.let { n ->
                android.content.res.Configuration(config).apply {
                    uiMode = (uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK.inv()) or
                        (if (n) android.content.res.Configuration.UI_MODE_NIGHT_YES else android.content.res.Configuration.UI_MODE_NIGHT_NO)
                }
            } ?: config
            androidx.compose.runtime.CompositionLocalProvider(
                androidx.compose.ui.platform.LocalConfiguration provides shown,
                androidx.compose.ui.platform.LocalDensity provides androidx.compose.ui.unit.Density(density.density, fontScale ?: density.fontScale),
                androidx.compose.ui.platform.LocalLayoutDirection provides direction,
            ) { HaliteVaultApp(host) }
        }
    }

    private fun waitFor(text: String, substring: Boolean = false) =
        until { compose.onAllNodesWithText(text, substring = substring).fetchSemanticsNodes().isNotEmpty() }

    /** Waits up to 10 s; on a timeout, logs what's on screen (the semantics tree) first. */
    private fun until(condition: () -> Boolean) {
        try {
            compose.waitUntil(10_000, condition)
        } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
            android.util.Log.e("VaultUiTest", compose.onRoot(useUnmergedTree = true).printToString())
            throw e
        }
    }

    /** Account rows read as one label ("GitHub, me@example.net, code …"), not as separate text. */
    private fun rows(label: String) = compose.onAllNodesWithContentDescription(label, substring = true).fetchSemanticsNodes()
    private fun waitForRow(label: String) = until { rows(label).isNotEmpty() }

    private fun setUpWithAnAccount() {
        compose.onNodeWithText("Get started").performClick()
        waitFor("No accounts yet")
        // One primary action on the empty screen (DM15): its own buttons, no "Add account" FAB.
        assertEquals(0, compose.onAllNodesWithText("Add account").fetchSemanticsNodes().size)
        // The first account from a setup key typed by hand (spaces and case don't matter).
        compose.onNodeWithText("Enter a setup key instead").performClick()
        compose.onNodeWithText("Service").performTextInput("GitHub")
        compose.onNodeWithText("Account").performTextInput("me@example.net")
        compose.onNodeWithText("Setup key").performTextInput("jbsw y3dp ehpk 3pxp")
        addButton().performClick()
    }

    /** The "Add account" button (the Add screen's title says it too). */
    private fun addButton() = compose.onAllNodes(hasText("Add account") and hasClickAction()).onFirst()

    @Test fun theFullScreenStatesShowTheAppsMark() {
        // Pattern 17: the app's mark at the top of Welcome, No screen lock, Locked and Key lost.
        fun markShown() = compose.onNodeWithTag("app-mark", useUnmergedTree = true).assertIsDisplayed()
        waitFor("Your codes, on this phone")
        markShown()
        compose.onRoot().tryPerformAccessibilityChecks()
        // 64 dp; at accessibility text sizes (from 150 %) it shrinks first, to 48 dp.
        fun markIs(size: Int) = compose.onNodeWithTag("app-mark", useUnmergedTree = true)
            .assertWidthIsEqualTo(size.dp).assertHeightIsEqualTo(size.dp)
        markIs(64)
        fontScale = 1.3f
        markIs(64)
        fontScale = 1.5f
        markIs(48)
        fontScale = 2f
        markIs(48)
        fontScale = null
        markIs(64)
        // Inside the app the mark follows the theme: the dark pair in dark, the launcher's in light.
        night = true
        compose.onNodeWithTag("app-mark-dark", useUnmergedTree = true).assertIsDisplayed()
        night = false
        compose.onNodeWithTag("app-mark-light", useUnmergedTree = true).assertIsDisplayed()
        compose.onRoot().tryPerformAccessibilityChecks()
        night = null

        guard.screenLock = Availability.NO_SCREEN_LOCK
        compose.onNodeWithText("Get started").performClick()
        waitFor("Set a screen lock to use Halite Vault")
        markShown()
        guard.screenLock = Availability.READY
        compose.runOnIdle { host.model.recheckScreenLock() }
        waitFor("Get started")

        setUpWithAnAccount()
        waitFor("Back up your accounts")
        dismissPrompt = true
        compose.runOnIdle { host.model.lock() }
        waitFor("Halite Vault is locked")
        markShown()
        compose.onRoot().tryPerformAccessibilityChecks()

        // The key gone (the screen lock was removed): the unlock finds it missing.
        dismissPrompt = false
        guard.deleteKey()
        compose.onNodeWithText("Unlock").performClick()
        waitFor("Halite Vault can't open your accounts")
        markShown()
    }

    @Test fun aFailedUnlockSaysVaultsSentenceAndUnlockStays() {
        // vault.md §2: never the system's text; the line goes when the prompt opens again.
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        failPrompt = true
        compose.runOnIdle { host.model.lock() }
        waitFor("Halite Vault is locked")
        compose.onNodeWithText("Unlock").performClick()
        waitFor(AppModel.UNLOCK_FAILED)
        compose.onNodeWithText("Halite Vault is locked").assertIsDisplayed()
        compose.onNodeWithText(AppModel.UNLOCK_FAILED).assertIsDisplayed()
        errorGlyphShown()
        compose.onAllNodesWithText("Too many attempts", substring = true).assertCountEquals(0)
        compose.onRoot().tryPerformAccessibilityChecks()

        failPrompt = false
        dismissPrompt = true
        compose.onNodeWithText("Unlock").performClick()
        compose.waitForIdle()
        compose.onAllNodesWithText(AppModel.UNLOCK_FAILED).assertCountEquals(0)
        compose.onNodeWithText("Unlock").assertIsDisplayed()

        dismissPrompt = false
        compose.onNodeWithText("Unlock").performClick()
        waitFor("Back up your accounts")
    }

    @Test fun aFailedSetupSaysTheKeyLineAndGetStartedTriesAgain() {
        // vault.md §1: never the system's text; Get started becomes Try again.
        waitFor("Get started")
        failPrompt = true
        compose.onNodeWithText("Get started").performClick()
        waitFor(AppModel.SETUP_FAILED)
        errorGlyphShown()
        compose.onNodeWithText("Try again").assertIsDisplayed()
        compose.onAllNodesWithText("Too many attempts", substring = true).assertCountEquals(0)
        compose.onRoot().tryPerformAccessibilityChecks()
        failPrompt = false
        compose.onNodeWithText("Try again").performClick()
        waitFor("No accounts yet")
    }

    @Test fun theFirstAccountRequiresABackup() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        compose.onNodeWithText("This is needed once, now", substring = true).assertIsDisplayed()
        // No way around it: no back arrow on the required backup.
        assertEquals(0, compose.onAllNodesWithText("Cancel").fetchSemanticsNodes().size)
        // A live count while it's short (vault.md section 6, step 2).
        compose.onNodeWithText("Passphrase").performTextInput("too short")
        waitFor("9 of 12 characters")
        compose.onNodeWithText("Passphrase").performTextReplacement("correct horse battery staple")
        // A mismatch is said as soon as the second field is complete.
        compose.onNodeWithText("Passphrase again").performTextInput("correct horse battery stapl")
        assertEquals(0, compose.onAllNodesWithText("The two passphrases don't match.").fetchSemanticsNodes().size)
        compose.onNodeWithText("Passphrase again").performTextReplacement("correct horse battery stable")
        waitFor("The two passphrases don't match.")
        errorGlyphShown()
        compose.onNodeWithText("Passphrase again").performTextReplacement("correct horse battery staple")
        // Off until the passphrase is acknowledged (pattern 10); editing needs it again.
        compose.onNodeWithText("Save to a file").assertIsNotEnabled()
        compose.onNodeWithText("I've saved it").performClick()
        compose.onNodeWithText("Save to a file").assertIsEnabled()
        compose.onNodeWithText("Passphrase again").performTextReplacement("correct horse battery staple!")
        compose.onNodeWithText("Save to a file").assertIsNotEnabled()
        // Show and hide.
        compose.onNodeWithContentDescription("Show Passphrase").performClick()
        compose.onNodeWithContentDescription("Hide Passphrase").assertIsDisplayed()
        // No Cancel on the first backup: Back says why instead.
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        waitFor("Your first backup is needed before you go on.")
        compose.onNodeWithText("Back up now").performClick()
        waitFor("Back up your accounts")
        compose.onRoot().tryPerformAccessibilityChecks()
    }

    @Test fun at200PercentTextEveryButtonCanBeReachedAndTapped() {
        // vault.md §10: at 200 % the screens scroll, so no button is cut off.
        fontScale = 2f
        // Welcome, then Restore: their buttons are reachable.
        compose.onNodeWithText("Restore from backup file").performScrollTo().assertIsDisplayed().performClick()
        compose.onNode(hasText("Restore") and hasClickAction()).performScrollTo().assertIsDisplayed()
        compose.onNodeWithContentDescription("Back").performClick()
        compose.onNodeWithText("Get started").performScrollTo().assertIsDisplayed()

        // The first, required backup: Save to a file sits below the fold at 200 %.
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        compose.onNodeWithText("Passphrase").performTextInput("correct horse battery staple")
        compose.onNodeWithText("Passphrase again").performScrollTo().performTextInput("correct horse battery staple")
        compose.onNodeWithText("I've saved it").performScrollTo().performClick()
        compose.onNodeWithText("Share…").performScrollTo().assertIsDisplayed().assertIsEnabled()
        compose.onNodeWithText("Save to a file").performScrollTo().assertIsDisplayed().assertIsEnabled().performClick()
        // The tap reached the button: the system's file picker opens over the app. Back
        // cancels it, and the backup screen is still there.
        until { !compose.activity.hasWindowFocus() }
        InstrumentationRegistry.getInstrumentation().uiAutomation.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK)
        until { compose.activity.hasWindowFocus() }
        waitFor("Back up your accounts")
        fontScale = null
    }

    @Test fun codesSearchEditLockAndUnlock() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        // As if the file was saved (the system file picker can't be driven from here). Saving
        // also leaves the screen; with the backup no longer required, its back arrow does that.
        compose.runOnIdle { host.model.backupDone() }
        until { compose.onAllNodesWithContentDescription("Cancel").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription("Cancel").performClick()
        waitForRow("GitHub, me@example.net")
        compose.onNodeWithContentDescription("GitHub, me@example.net, code", substring = true).assertIsDisplayed()

        // A second account: the banner says a backup is due.
        addButton().performClick() // the extended FAB
        setClipboard(forge)
        compose.onNodeWithText("Paste a setup link").performClick()
        until { compose.onAllNodesWithText(forge).fetchSemanticsNodes().isNotEmpty() }
        addButton().performClick()
        waitFor("1 account isn't in your backup yet.")

        // Search is the top bar's action (vault.md §3); the bar becomes the field.
        compose.onNodeWithContentDescription("Search accounts").performClick()
        compose.onNode(hasSetTextAction()).performTextInput("forge")
        compose.waitUntil(5_000) { rows("GitHub, me@example.net").isEmpty() }
        // No results: said, with a way back (vault.md §3).
        compose.onNode(hasSetTextAction()).performTextReplacement("gitlab")
        waitFor("No accounts match “gitlab”.")
        compose.onRoot().tryPerformAccessibilityChecks()
        compose.onNodeWithText("Clear search").performClick()
        waitForRow("GitHub, me@example.net")
        waitForRow("Forge, ops@example.net")
        // Back closes search and clears it.
        compose.onNode(hasSetTextAction()).performTextReplacement("forge")
        compose.waitUntil(5_000) { rows("GitHub, me@example.net").isEmpty() }
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        waitForRow("GitHub, me@example.net")
        compose.onNodeWithContentDescription("Search accounts").assertIsDisplayed()

        // Tapping a row copies its code; the row says so for 2 s, then shows its account again.
        compose.onNodeWithContentDescription("Forge, ops@example.net, code", substring = true).performClick()
        // (The row's text is inside its one sentence; the announcement is what's in the tree.)
        until { compose.onAllNodesWithContentDescription("Copied").fetchSemanticsNodes().isNotEmpty() }
        compose.onRoot().tryPerformAccessibilityChecks()
        until { compose.onAllNodesWithContentDescription("Copied").fetchSemanticsNodes().isEmpty() }

        // A long press opens the row's menu (vault.md §3): Copy code, Edit, Delete….
        compose.onNodeWithContentDescription("GitHub, me@example.net, code", substring = true).performTouchInput { longClick() }
        waitFor("Delete…")
        compose.onNodeWithText("Copy code").assertIsDisplayed()
        compose.onRoot().tryPerformAccessibilityChecks()
        compose.onNodeWithText("Edit").performClick()
        compose.onNodeWithText("GitHub").performTextReplacement("GitHub Work")
        // Website (DM26): what can't be one is refused with the core's sentence, nothing saved.
        compose.onNodeWithText("Website").performTextInput("not a website")
        compose.onNodeWithText("Save").performClick()
        until { compose.onAllNodesWithText("Where you use these codes", substring = true).fetchSemanticsNodes().isEmpty() }
        compose.onNodeWithText("Edit account").assertIsDisplayed()
        // A pasted address is shortened to the website.
        compose.onNodeWithText("Website").performTextReplacement("https://github.com/login")
        compose.onNodeWithText("Save").performClick()
        waitForRow("GitHub Work")
        assertEquals("github.com", host.model.state.value.accounts.first { it.title == "GitHub Work" }.websiteDisplay)
        compose.onRoot().tryPerformAccessibilityChecks()

        // Lock now and Settings are in the ⋮ menu.
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Lock now").performClick()
        // vault.md §2: after Lock now the locked screen doesn't ask by itself; it waits for [Unlock].
        waitFor("Halite Vault is locked")
        compose.waitForIdle()
        assertEquals(Phase.LOCKED, host.model.state.value.phase)
        compose.onNodeWithText("Unlock").performClick()
        waitForRow("GitHub Work")
        assertEquals(Phase.UNLOCKED, host.model.state.value.phase)

        // From the next return to the app, it asks by itself again (pattern 17).
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Lock now").performClick()
        waitFor("Halite Vault is locked")
        returnToApp()
        waitForRow("GitHub Work")
    }

    /** Pattern 4: a danger line carries the error glyph, never colour alone. */
    private fun errorGlyphShown() =
        compose.onAllNodesWithTag("error-glyph", useUnmergedTree = true).onFirst().assertIsDisplayed()

    /** Leaving the app and coming back, as MainActivity reports it (it prompts when told to). */
    private fun returnToApp() = compose.runOnIdle {
        host.model.onBackground()
        if (host.model.onForeground()) host.launch { unlock() }
    }

    @Test fun changedFingerprintsWarnOnceAfterTheUnlock() {
        twoAccounts()
        guard.enrolmentChange = true
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Lock now").performClick()
        compose.onNodeWithText("Unlock").performClick()
        // vault.md §2 (DM29): the vault opens, and Accounts warns once.
        waitFor("This phone's fingerprints or faces changed. If that wasn't you, change your screen lock.")
        compose.onRoot().tryPerformAccessibilityChecks()
        compose.onNodeWithText("Dismiss").performClick()
        compose.waitUntil(5_000) {
            compose.onAllNodesWithText("fingerprints or faces changed", substring = true).fetchSemanticsNodes().isEmpty()
        }
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Lock now").performClick()
        compose.onNodeWithText("Unlock").performClick()
        waitForRow("GitHub, me@example.net")
        compose.onAllNodesWithText("fingerprints or faces changed", substring = true).assertCountEquals(0)
        // Settings keeps the screen-lock warning under the backup rows.
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        compose.onNodeWithText("Removing this phone's screen lock deletes the key", substring = true).performScrollTo().assertIsDisplayed()
    }

    /** Two accounts, backed up, on the Accounts screen. */
    /** Puts [text] on the clipboard, or empties it. */
    private fun setClipboard(text: String?) = compose.runOnUiThread {
        val clipboard = compose.activity.getSystemService(android.content.ClipboardManager::class.java)
        if (text == null) clipboard.clearPrimaryClip() else clipboard.setPrimaryClip(android.content.ClipData.newPlainText("test", text))
    }

    @Test fun addHasThreeWaysAndScanAndTheKeyFormGoBackToIt() {
        twoAccounts()
        addButton().performClick() // the extended FAB
        waitFor("Paste a setup link")
        compose.onNodeWithText("Enter a setup key").assertIsDisplayed()
        // The field appears only after Paste a setup link (vault.md §4, Android).
        assertEquals(0, compose.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().size)

        // Pattern 12: the key form and the scanner go back to Add, not to Accounts.
        compose.onNodeWithText("Enter a setup key").performClick()
        waitFor("Spaces don't matter.")
        // A key error takes the hint's place under the field (pattern 4).
        compose.onNodeWithText("Account").performTextInput("me@example.org")
        compose.onNodeWithText("Setup key").performTextInput("0189")
        addButton().performClick()
        waitFor("That setup key has characters that can't be in one. Check it and try again.")
        assertEquals(0, compose.onAllNodesWithText("Spaces don't matter.").fetchSemanticsNodes().size)
        compose.onNodeWithText("Setup key").performTextInput("a")
        waitFor("Spaces don't matter.")
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        waitFor("Paste a setup link")
        val camera = compose.activity.packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_CAMERA_ANY)
        if (camera) {
            compose.onNodeWithText("Scan a QR code").performClick()
            waitFor("Point the camera at the QR code")
            compose.onNodeWithContentDescription("Back").performClick()
            waitFor("Paste a setup link")
        }

        // An empty clipboard: the field appears empty and focused, Add account off.
        setClipboard(null)
        compose.onNodeWithText("Paste a setup link").performClick()
        compose.onNode(hasSetTextAction()).assertIsFocused()
        compose.onNodeWithText("Or paste the setup link", substring = true).assertIsDisplayed()
        addButton().assertIsNotEnabled()
        // An error replaces the hint under the field (pattern 4).
        compose.onNode(hasSetTextAction()).performTextInput("hello")
        addButton().performClick()
        until { compose.onAllNodesWithText("Or paste the setup link", substring = true).fetchSemanticsNodes().isEmpty() }
        compose.onNodeWithText("otpauth://", substring = true).assertIsDisplayed()
        compose.onRoot().tryPerformAccessibilityChecks()
        compose.onNodeWithContentDescription("Back").performClick()
        waitForRow("GitHub, me@example.net")
    }

    private fun twoAccounts() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        compose.runOnIdle { host.model.backupDone() }
        until { compose.onAllNodesWithContentDescription("Cancel").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription("Cancel").performClick()
        waitForRow("GitHub, me@example.net")
        compose.runOnIdle { host.model.addLink(forge.toByteArray()); host.model.highlightShown() }
        waitForRow("Forge, ops@example.net")
    }

    @Test fun rowsSwipeToEditAndDeleteFromTheirMenu() {
        twoAccounts()
        // TalkBack gets the menu as actions on the row's one sentence.
        val row = compose.onNodeWithContentDescription("Forge, ops@example.net, code", substring = true)
        val labels = row.fetchSemanticsNode().config.getOrNull(SemanticsActions.CustomActions)?.map { it.label }
        assertEquals(listOf("Copy code", "Edit", "Delete"), labels)

        // A swipe toward the start reveals Edit, which stays until tapped.
        row.performTouchInput { swipeLeft() }
        until { compose.onAllNodes(hasText("Edit") and hasClickAction()).fetchSemanticsNodes().isNotEmpty() }
        compose.onRoot().tryPerformAccessibilityChecks()
        compose.onNode(hasText("Edit") and hasClickAction()).performClick()
        waitFor("Edit account")
        // vault.md §5: the code large with [Copy code], and Delete Forge… on the screen.
        compose.onNodeWithText("Copy code").performClick()
        waitFor("Copied")
        compose.onNodeWithText("Delete Forge…").assertIsDisplayed()
        compose.onRoot().tryPerformAccessibilityChecks()
        // Pattern 12: Back with changes asks first; Keep editing stays, Leave drops them.
        compose.onNodeWithText("Forge").performTextReplacement("Forge Ops")
        compose.runOnIdle { compose.activity.onBackPressedDispatcher.onBackPressed() }
        waitFor("Leave without saving?")
        compose.onNodeWithText("Your changes to Forge are lost.").assertIsDisplayed()
        compose.onNodeWithText("Keep editing").performClick()
        compose.onNodeWithText("Edit account").assertIsDisplayed()
        compose.runOnIdle { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.onNodeWithText("Leave").performClick()
        waitForRow("Forge, ops@example.net")
        // The core's sentence for an empty account name, under the field.
        compose.onNodeWithContentDescription("Forge, ops@example.net, code", substring = true).performTouchInput { longClick() }
        compose.onNodeWithText("Edit").performClick()
        compose.onNodeWithText("ops@example.net").performTextReplacement("")
        compose.onNodeWithText("Save").performClick()
        waitFor("The account name can't be empty.")
        compose.onNodeWithText("Account").performTextInput("ops@example.net")
        compose.onNodeWithText("Save").performClick()
        waitForRow("Forge, ops@example.net")

        // Delete… asks first, naming the account; Cancel keeps it.
        compose.onNodeWithContentDescription("Forge, ops@example.net, code", substring = true).performTouchInput { longClick() }
        compose.onNodeWithText("Delete…").performClick()
        waitFor("Delete Forge (ops@example.net)?")
        compose.onNodeWithText("Cancel").performClick()
        waitForRow("Forge, ops@example.net")
        compose.onNodeWithContentDescription("Forge, ops@example.net, code", substring = true).performTouchInput { longClick() }
        compose.onNodeWithText("Delete…").performClick()
        compose.onNodeWithText("Delete Forge").performClick()
        until { rows("Forge, ops@example.net").isEmpty() }
        waitForRow("GitHub, me@example.net")
    }

    @Test fun aboutShowsTheVersionAndTheCoreAndALongPressCopiesBoth() {
        twoAccounts()
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        val version = "Halite Vault ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"
        val core = "Core ${BuildConfig.CORE_VERSION}"
        compose.onNodeWithText(version).performScrollTo().assertIsDisplayed()
        compose.onNodeWithText(core).assertIsDisplayed()
        compose.onNodeWithText(version).performTouchInput { longClick() }
        waitFor("Copied")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        assertEquals("$version · $core", compose.runOnIdle { pasteText(context) })
        // Back to the core line after 2 s.
        until { compose.onAllNodesWithText("Copied").fetchSemanticsNodes().isEmpty() }
        compose.onNodeWithText(core).assertIsDisplayed()
    }

    @Test fun hiddenCodesShowForTenSecondsAndATapStillCopies() {
        twoAccounts()
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        // vault.md §8: the backup row says when, and what isn't in it yet.
        compose.onNodeWithText("Back up now").assertIsDisplayed()
        compose.onNodeWithText("Last backup:", substring = true).assertIsDisplayed()
        compose.onNodeWithText("1 account isn't in your backup yet.").assertIsDisplayed()
        compose.onNodeWithText("About").performScrollTo().assertIsDisplayed()
        compose.onNodeWithText("Hide codes").performScrollTo().performClick()
        compose.onNodeWithContentDescription("Back").performClick()
        waitForRow("GitHub, me@example.net, code hidden")
        compose.onRoot().tryPerformAccessibilityChecks()
        val hiddenRow = compose.onNodeWithContentDescription("GitHub, me@example.net, code hidden")
        assertEquals(
            listOf("Copy code", "Show code", "Edit", "Delete"),
            hiddenRow.fetchSemanticsNode().config.getOrNull(SemanticsActions.CustomActions)?.map { it.label },
        )

        // A tap copies without showing.
        hiddenRow.performClick()
        until { compose.onAllNodesWithContentDescription("Copied").fetchSemanticsNodes().isNotEmpty() }
        assertEquals(1, rows("GitHub, me@example.net, code hidden").size)

        // [Show] shows that code only; [Hide] hides it early.
        compose.onNodeWithContentDescription("Show code for GitHub").performClick()
        until { rows("GitHub, me@example.net, code hidden").isEmpty() && rows("GitHub, me@example.net, code").isNotEmpty() }
        waitForRow("Forge, ops@example.net, code hidden")
        compose.onNodeWithContentDescription("Hide code for GitHub").performClick()
        waitForRow("GitHub, me@example.net, code hidden")

        // While shown, the long-press menu offers Hide code (vault.md §3), and TalkBack the same.
        compose.onNodeWithContentDescription("Show code for GitHub").performClick()
        until { rows("GitHub, me@example.net, code hidden").isEmpty() && rows("GitHub, me@example.net, code").isNotEmpty() }
        val shownRow = compose.onNodeWithContentDescription("GitHub, me@example.net, code", substring = true)
        assertEquals(
            listOf("Copy code", "Hide code", "Edit", "Delete"),
            shownRow.fetchSemanticsNode().config.getOrNull(SemanticsActions.CustomActions)?.map { it.label },
        )
        shownRow.performTouchInput { longClick() }
        assertEquals(0, compose.onAllNodesWithText("Show code").fetchSemanticsNodes().size)
        compose.onNodeWithText("Hide code").performClick()
        waitForRow("GitHub, me@example.net, code hidden")

        // Shown, it hides again by itself after 10 s.
        compose.onNodeWithContentDescription("Show code for GitHub").performClick()
        until { rows("GitHub, me@example.net, code hidden").isEmpty() && rows("GitHub, me@example.net, code").isNotEmpty() }
        compose.waitUntil(15_000) { rows("GitHub, me@example.net, code hidden").isNotEmpty() }

        // The account screen does the same with its big code (vault.md §5).
        compose.onNodeWithContentDescription("Forge, ops@example.net, code", substring = true).performTouchInput { longClick() }
        compose.onNodeWithText("Edit").performClick()
        waitFor("Edit account")
        compose.onNodeWithContentDescription("Code hidden").assertIsDisplayed()
        compose.onNodeWithText("Copy code").performClick()
        waitFor("Copied")
        compose.onNodeWithContentDescription("Code hidden").assertIsDisplayed()
        compose.onNodeWithContentDescription("Show code for Forge").performClick()
        until { compose.onAllNodesWithContentDescription("Code hidden").fetchSemanticsNodes().isEmpty() }
        compose.onNodeWithContentDescription("Hide code for Forge").performClick()
        compose.onNodeWithContentDescription("Code hidden").assertIsDisplayed()
        compose.onNodeWithContentDescription("Show code for Forge").performClick()
        compose.waitUntil(15_000) { compose.onAllNodesWithContentDescription("Code hidden").fetchSemanticsNodes().isNotEmpty() }
        compose.onRoot().tryPerformAccessibilityChecks()
    }

    @Test fun aRestoreOnFirstRunSaysHowManyCameBack() {
        twoAccounts()
        // A real backup from the real core, then start over and restore it (the system file
        // picker can't be driven from here, so the file goes straight to the model).
        var file: ByteArray? = null
        host.launch { file = backup("correct horse battery staple".toByteArray()).getOrThrow() }
        until { file != null }
        host.launch { startOver() }
        waitFor("Get started")
        compose.onNodeWithText("Restore from backup file").performClick()
        waitFor("Choose backup file")
        compose.onNodeWithText("Passphrase").assertIsDisplayed()
        compose.onRoot().tryPerformAccessibilityChecks()
        host.launch {
            val n = readBackup(file!!, "correct horse battery staple".toByteArray()).getOrThrow()
            restore(n)
        }
        waitFor("Restored 2 accounts.")
        waitForRow("GitHub, me@example.net")
        waitForRow("Forge, ops@example.net")
    }

    @Test fun checkingABackupFileComparesItWithThePhone() {
        twoAccounts()
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        compose.onNodeWithText("Check backup file").performScrollTo().performClick()
        waitFor("Choose backup file")
        compose.onNodeWithText("Check").assertIsNotEnabled()
        compose.onRoot().tryPerformAccessibilityChecks()
        // The real core (the system file picker can't be driven from here, so the file goes
        // straight to the model): a backup of both accounts, then one more on the phone.
        var file: ByteArray? = null
        host.launch { file = backup("correct horse battery staple".toByteArray()).getOrThrow() }
        until { file != null }
        var all: sh.halite.vault.Checked? = null
        host.launch { all = checkBackup(file!!, "correct horse battery staple".toByteArray()).getOrThrow() }
        until { all != null }
        assertEquals(sh.halite.vault.Checked(inBackup = 2, onPhone = 2, missing = 0), all)
        compose.runOnIdle { host.model.addLink("otpauth://totp/Third:x@example.net?secret=MFRGGZDFMZTWQ2LK&issuer=Third".toByteArray()) }
        var some: sh.halite.vault.Checked? = null
        host.launch { some = checkBackup(file!!, "correct horse battery staple".toByteArray()).getOrThrow() }
        until { some != null }
        assertEquals(sh.halite.vault.Checked(inBackup = 2, onPhone = 3, missing = 1), some)
        var wrong: Throwable? = null
        host.launch { wrong = checkBackup(file!!, "not the passphrase".toByteArray()).exceptionOrNull() }
        until { wrong != null }
        assertTrue(wrong is sh.halite.core.CoreException.WrongPassphrase)
    }

    @Test fun theScannerHasATorchWhenTheCameraHasAFlash() {
        val flash = InstrumentationRegistry.getInstrumentation().targetContext.packageManager
            .hasSystemFeature(android.content.pm.PackageManager.FEATURE_CAMERA_FLASH)
        org.junit.Assume.assumeTrue("this phone's camera has no flash", flash)
        twoAccounts()
        compose.onNodeWithText("Add account").performClick()
        compose.onNodeWithText("Scan a QR code").performClick()
        compose.waitUntil(10_000) { compose.onAllNodesWithContentDescription("Turn on torch").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription("Turn on torch").performClick()
        compose.onNodeWithContentDescription("Turn off torch").assertIsDisplayed()
        compose.onNodeWithContentDescription("Turn off torch").performClick()
        compose.onNodeWithContentDescription("Turn on torch").assertIsDisplayed()
    }

    @Test fun shortcutsOpenTheirScreensWhileTheAppIsOpenAndBehindTheLock() {
        twoAccounts()
        // "Search accounts" while the app is open: the top bar becomes the search field.
        host.next.value = OpenNext.SEARCH
        compose.waitUntil(5_000) { compose.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(null, host.next.value)
        compose.runOnIdle { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitUntil(5_000) { compose.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isEmpty() }
        // "Scan a QR code" while locked: the scanner once the unlock is through.
        // (A shortcut is tapped from outside the app: the return asks to unlock.)
        compose.runOnIdle { host.model.lock() }
        host.next.value = OpenNext.SCAN
        returnToApp()
        waitFor("Point the camera at the QR code")
        assertEquals(Phase.UNLOCKED, host.model.state.value.phase)
        compose.onNodeWithContentDescription("Back").performClick()
        // Opened from a shortcut, the scanner goes back to Accounts (pattern 12).
        waitForRow("GitHub, me@example.net")
        // The backup reminder takes the same way.
        host.next.value = OpenNext.BACKUP
        waitFor("Back up your accounts")
    }

    @Test fun theAppPublishesItsShortcuts() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        QuickActions.publish(context, hasCamera = true)
        val all = androidx.core.content.pm.ShortcutManagerCompat.getDynamicShortcuts(context).sortedBy { it.rank }
        assertEquals(listOf("Scan a QR code", "Search accounts"), all.map { it.shortLabel.toString() })
        assertEquals(listOf(OpenNext.ACTION_SCAN, OpenNext.ACTION_SEARCH), all.map { it.intent.action })
        assertTrue(all.all { it.intent.component?.className == MainActivity::class.java.name })
        QuickActions.publish(context, hasCamera = false)
        assertEquals(listOf("Search accounts"), androidx.core.content.pm.ShortcutManagerCompat.getDynamicShortcuts(context).map { it.shortLabel.toString() })
    }

    @Test fun shortcutIconsAreTheGlyphInActionPrimaryOnSurfacePage() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val colors = sh.halite.ui.haliteColors(sh.halite.ui.HaliteApp.VAULT, sh.halite.ui.HaliteMode.LIGHT)
        val page = colors.surfacePage.toArgb()
        val glyph = colors.actionPrimary.toArgb()
        for (s in QuickActions.shortcuts(hasCamera = true)) {
            val icon = QuickActions.icon(context, s.glyph)
            assertEquals(s.label, icon.width, icon.height)
            val pixels = IntArray(icon.width * icon.height).also { icon.getPixels(it, 0, icon.width, 0, 0, icon.width, icon.height) }
            // The background fills the edges; the glyph sits whole inside the 66dp safe zone.
            assertEquals(s.label, page, icon.getPixel(0, 0))
            val inked = pixels.indices.filter { pixels[it] == glyph }
            assertTrue("${s.label}: the glyph is drawn", inked.size > icon.width)
            val safe = icon.width * 33f / 108f
            val c = icon.width / 2f
            assertTrue("${s.label}: inside the safe zone", inked.all { Math.hypot((it % icon.width - c).toDouble(), (it / icon.width - c).toDouble()) < safe })
        }
    }

    private fun bounds(tag: String) = compose.onAllNodesWithTag(tag, useUnmergedTree = true)[0].getBoundsInRoot()

    @Test fun rowsStackAtLargeTextInBothDirectionsWithShowStillThere() {
        twoAccounts()
        // The phone's own size: the code beside the names.
        var names = bounds("row-names")
        var code = bounds("row-code")
        assertTrue("side by side: $names $code", code.left >= names.right && code.top < names.bottom)

        // vault.md §10, 200 %: the code under the names, at the start.
        fontScale = 2f
        compose.waitForIdle()
        names = bounds("row-names")
        code = bounds("row-code")
        assertTrue("stacked: $names $code", code.top >= names.bottom)
        assertEquals(names.left.value, code.left.value, 1f)
        compose.onRoot().tryPerformAccessibilityChecks()

        // Right to left: mirrored, the code under the names at the right.
        direction = androidx.compose.ui.unit.LayoutDirection.Rtl
        compose.waitForIdle()
        names = bounds("row-names")
        code = bounds("row-code")
        assertTrue("stacked RTL: $names $code", code.top >= names.bottom)
        assertEquals(names.right.value, code.right.value, 1f)
        direction = androidx.compose.ui.unit.LayoutDirection.Ltr

        // Hide codes on: Show sits after the stacked code, a full target, and still works.
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        compose.onNodeWithText("Hide codes").performScrollTo().performClick()
        compose.onNodeWithContentDescription("Back").performClick()
        waitForRow("GitHub, me@example.net, code hidden")
        val show = compose.onNodeWithContentDescription("Show code for GitHub").getBoundsInRoot()
        code = bounds("row-code")
        assertTrue("Show beside the code: $show $code", show.left >= code.right - 1.dp && show.top < code.bottom)
        assertTrue("a 48 dp target", show.right - show.left >= 48.dp && show.bottom - show.top >= 48.dp)
        compose.onRoot().tryPerformAccessibilityChecks()
        compose.onNodeWithContentDescription("Show code for GitHub").performClick()
        waitForRow("GitHub, me@example.net, code")
        fontScale = null
    }

    @Test fun theFirstBackupsOnlyWayOutDeletesTheAccount() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        compose.onNodeWithText("Delete GitHub instead").performClick()
        waitFor("Delete GitHub (me@example.net)?")
        compose.onNodeWithText("Delete GitHub").performClick()
        waitFor("No accounts yet")
        assertEquals(0, host.model.state.value.accountCount)
    }

    @Test fun withSeveralAccountsTheWayOutCountsAndNamesThem() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        // A second account before the first backup (as a migration QR code would add several).
        compose.runOnIdle { host.model.addLink(forge.toByteArray()) }
        waitFor("Delete these 2 accounts instead")
        compose.onNodeWithText("Delete these 2 accounts instead").performScrollTo().performClick()
        waitFor("Delete these 2 accounts?")
        compose.onNodeWithText(
            "GitHub and Forge. You'll need each service's setup link or QR code again to add them back.",
        ).assertIsDisplayed()
        compose.onNodeWithText("Delete 2 accounts").performClick()
        waitFor("No accounts yet")
        assertEquals(0, host.model.state.value.accountCount)
    }

    @Test fun deletingAllAccountsNeedsTypingDelete() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        compose.onNodeWithText("Delete GitHub instead").performClick()
        compose.onNodeWithText("Delete GitHub").performClick()
        waitFor("No accounts yet")
        // No accounts: neither the countdown line nor its bar (vault.md §3).
        assertEquals(0, compose.onAllNodesWithText("Codes change in", substring = true).fetchSemanticsNodes().size)
        assertEquals(0, compose.onAllNodesWithTag("countdown-bar", useUnmergedTree = true).fetchSemanticsNodes().size)
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        compose.onNodeWithText("No backup yet").assertIsDisplayed()
        // At the end of Settings, below the fold on a small screen.
        // The scroll starts with a row cut off at the bottom of a 720×1280 screen, its text all
        // below the edge, which the accessibility checks report as unlabelled; it has its label
        // (TalkBack scrolls a row into view first). Checked again from the next action on.
        compose.disableAccessibilityChecks()
        compose.onNodeWithText("Delete all accounts and start over…").performScrollTo()
        compose.enableAccessibilityChecks()
        compose.onNodeWithText("Delete all accounts and start over…").performClick()
        waitFor("Type “delete” to confirm", substring = true)
        compose.onNodeWithText("Delete all accounts").assertIsNotEnabled()
        compose.onNodeWithText("Type “delete”").performTextInput("delet")
        compose.onNodeWithText("Delete all accounts").assertIsNotEnabled()
        compose.onNodeWithText("Type “delete”").performTextReplacement("delete")
        compose.onNodeWithText("Delete all accounts").assertIsEnabled().performClick()
        until { host.model.state.value.phase == Phase.SETUP }
    }

    @Test fun withOneAccountDeleteAllNamesItAndSettingsFollowTheDesignsOrder() {
        setUpWithAnAccount()
        waitFor("Back up your accounts")
        compose.runOnIdle { host.model.backupDone() }
        until { compose.onAllNodesWithContentDescription("Cancel").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription("Cancel").performClick()
        waitForRow("GitHub, me@example.net")
        compose.onAllNodesWithTag("countdown-bar", useUnmergedTree = true).onFirst().assertExists()
        compose.onNodeWithContentDescription("More options").performClick()
        compose.onNodeWithText("Settings").performClick()
        // vault.md §8: Hide codes, Backup reminders, then Back up now.
        val top = { text: String -> compose.onAllNodesWithText(text).onFirst().fetchSemanticsNode().boundsInRoot.top }
        waitFor("Backup reminders")
        assert(top("Hide codes") < top("Backup reminders")) { "Hide codes above Backup reminders" }
        assert(top("Backup reminders") < top("Back up now")) { "Backup reminders above Back up now" }
        compose.disableAccessibilityChecks() // see deletingAllAccountsNeedsTypingDelete
        compose.onNodeWithText("Delete all accounts and start over…").performScrollTo()
        compose.enableAccessibilityChecks()
        compose.onNodeWithText("Delete all accounts and start over…").performClick()
        waitFor("Delete GitHub (me@example.net) from this phone?")
        compose.onNodeWithText("Only a backup file can bring it back.", substring = true).assertIsDisplayed()
        compose.onNodeWithText("Delete account").assertIsNotEnabled()
        compose.onNodeWithText("Type “delete”").performTextInput("delete")
        compose.onNodeWithText("Delete account").assertIsEnabled().performClick()
        until { host.model.state.value.phase == Phase.SETUP }
    }
}
