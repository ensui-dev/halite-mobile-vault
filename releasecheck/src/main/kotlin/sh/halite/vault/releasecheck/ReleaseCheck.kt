package sh.halite.vault.releasecheck

import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import org.junit.After
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.nio.ByteBuffer
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * The minified build, driven as a person would (README, "Before a release"): setup, an
 * account by setup key, the first backup, an account by setup link, its code (checked against
 * an independent TOTP), lock and unlock. R8 problems only show at runtime, and the app's own
 * device tests run unminified.
 *
 * Setup and unlock need the phone's screen lock: at each system prompt this waits for the
 * person running it to enter the PIN on the phone. The PIN is never passed in.
 */
@RunWith(AndroidJUnit4::class)
class ReleaseCheck {
    private val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
    private val backup = "release-check-${System.currentTimeMillis()}.halb"

    @Before fun start() {
        // A fresh app: no vault, no settings.
        device.executeShellCommand("pm clear $APP")
        device.pressHome()
    }

    @After fun cleanUp() {
        // The backup file this run saved, wherever the picker put it; then the app's data.
        device.executeShellCommand("find /sdcard/ -name $backup -type f -delete")
        device.executeShellCommand("pm clear $APP")
    }

    private fun find(selector: BySelector, what: String, timeout: Long = 10_000): UiObject2 =
        device.wait(Until.findObject(selector), timeout) ?: error("Not on screen: $what" + crashed() + onScreen())

    /** What is on screen instead (its texts and labels), to tell a wrong screen from a slow one. */
    private fun onScreen(): String {
        val seen = device.findObjects(By.pkg(device.currentPackageName))
            .mapNotNull { o -> (o.text ?: o.contentDescription)?.takeIf { it.isNotBlank() } }
            .distinct().take(30)
        return " (on screen in ${device.currentPackageName}: ${seen.joinToString(" | ")})"
    }

    /** R8 problems usually crash the app: say so, rather than only what's missing. */
    private fun crashed() =
        if (device.executeShellCommand("pidof $APP").isBlank()) " (the app isn't running: it crashed? adb logcat -b crash)" else ""

    /** A Compose button or row: the clickable node holding the label (the label itself isn't). */
    private fun button(text: String) = By.clickable(true).hasDescendant(By.text(text))

    private fun tap(text: String) = find(button(text), text).click()

    /** Brings [text] into view in the screen's scrolling column, if it has one. */
    private fun scrollTo(text: String) {
        device.findObject(By.scrollable(true))?.scrollUntil(Direction.DOWN, Until.findObject(By.text(text)))
    }

    private fun type(label: String, text: String) {
        // Compose text fields: the clickable node holding the label.
        find(By.clickable(true).hasDescendant(By.text(label)), "the field $label").text = text
    }

    /** Closes the keyboard if it's up (Back would otherwise leave the screen). */
    private fun hideKeyboard() {
        if (device.executeShellCommand("dumpsys input_method").contains("mInputShown=true")) {
            device.pressBack()
            device.waitForIdle()
        }
    }

    /** The system asks to confirm it's the owner: the person enters the PIN on the phone. */
    private fun confirmOnPhone(title: String, next: BySelector, nextWhat: String) {
        find(By.text(title), "the system prompt \"$title\"")
        Log.w(TAG, "Enter the device PIN on the phone (\"$title\").")
        find(next, "$nextWhat after the PIN", timeout = PERSON_MS)
    }

    @Test fun theMinifiedBuildWorksEndToEnd() {
        // As the launcher opens it (the shell may start it from the background; this process can't).
        device.executeShellCommand("am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n $APP/sh.halite.vault.MainActivity")

        // Setup: the key in the phone's keystore, the vault through the core (UniFFI over JNA).
        tap("Get started")
        confirmOnPhone("Protect your codes", By.text("No accounts yet"), "the empty account list")

        // The first account, by setup key.
        tap("Enter a setup key instead")
        type("Service", "GitHub")
        type("Account", "me@example.net")
        type("Setup key", "JBSWY3DPEHPK3PXP")
        hideKeyboard()
        // Below the fold on some phones (screen size, display size, text size).
        scrollTo("Add account")
        tap("Add account")

        // The required first backup, saved through the system's file picker.
        find(By.text("Back up your accounts"), "the first backup")
        type("Passphrase", PASSPHRASE)
        type("Passphrase again", PASSPHRASE)
        hideKeyboard()
        scrollTo("Save to a file")
        tap("I've saved it")
        tap("Save to a file")
        val name = find(By.pkg(PICKER).clazz("android.widget.EditText"), "the picker's file name")
        name.text = backup
        // The picker's Save button (its label is in the phone's language).
        find(By.pkg(PICKER).res("android:id/button1"), "the picker's Save button").click()
        // The reminder offer comes over the saved screen first.
        tap("Not now")
        find(By.textContains("$backup, 1 account"), "Backup saved")
        tap("Done")

        // An account by setup link, and its code.
        find(By.descContains("GitHub, me@example.net, code"), "the GitHub row")
        tap("Add account")
        tap("Paste a setup link")
        type("Setup link", LINK)
        hideKeyboard()
        find(By.clickable(true).enabled(true).hasDescendant(By.text("Add account")), "Add account, on").click()
        assertCode()

        // Lock, and unlock with the screen lock.
        find(By.desc("More options"), "the menu").click()
        tap("Lock now")
        // The locked screen asks at once; its Unlock button asks again if that was dismissed.
        if (!device.wait(Until.hasObject(By.text(UNLOCK_PROMPT)), 5_000)) {
            find(By.text("Halite Vault is locked"), "the locked screen")
            tap("Unlock")
        }
        confirmOnPhone(UNLOCK_PROMPT, By.descContains("Forge, ops@example.net, code"), "the account list")
        assertCode()
    }

    /** The Forge row's code is the one an independent TOTP gives (this period or a neighbour). */
    private fun assertCode() {
        val row = find(By.descContains("Forge, ops@example.net, code"), "the Forge row")
        val shown = Regex("code ((?:\\d ){5}\\d)").find(row.contentDescription)?.groupValues?.get(1)?.replace(" ", "")
        assertNotNull("a code in \"${row.contentDescription}\"", shown)
        val now = System.currentTimeMillis() / 1000 / 30
        val expected = listOf(now - 1, now, now + 1).map { totp(SECRET, it) }
        assertTrue("code $shown, expected one of $expected", shown in expected)
    }

    private fun totp(key: ByteArray, counter: Long): String {
        val mac = Mac.getInstance("HmacSHA1").apply { init(SecretKeySpec(key, "HmacSHA1")) }
        val hash = mac.doFinal(ByteBuffer.allocate(8).putLong(counter).array())
        val offset = hash.last().toInt() and 0xf
        val value = (ByteBuffer.wrap(hash, offset, 4).int and 0x7fffffff) % 1_000_000
        return value.toString().padStart(6, '0')
    }

    private companion object {
        const val TAG = "ReleaseCheck"
        // The minified build's own ID: never the Vault people use (that one is sh.halite.vault).
        const val APP = "sh.halite.vault.minified"
        const val PICKER = "com.android.documentsui"
        const val UNLOCK_PROMPT = "Unlock Halite Vault"
        const val PERSON_MS = 90_000L
        const val PASSPHRASE = "correct horse battery staple"
        // A throwaway test account: the secret is "TestSecret" in base32.
        const val LINK = "otpauth://totp/Forge:ops@example.net?secret=KRSXG5CTMVRXEZLU&issuer=Forge"
        val SECRET = "TestSecret".toByteArray()
    }
}
