package sh.halite.vault

import android.accessibilityservice.AccessibilityService
import android.app.Activity
import android.content.Intent
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.runner.lifecycle.ActivityLifecycleCallback
import androidx.test.runner.lifecycle.ActivityLifecycleMonitorRegistry
import androidx.test.runner.lifecycle.Stage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.atomic.AtomicInteger

/**
 * The app's real activity, launched as the launcher, a shortcut and the reminder launch it. A
 * shortcut or the reminder while the app is open or in the background reaches the same
 * instance (singleTop): a second one would have its own model, ask to unlock again and leave
 * the first unlocked underneath. Runs before setup (no vault), where nothing asks to unlock.
 */
@RunWith(AndroidJUnit4::class)
class SingleInstanceTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val monitor = ActivityLifecycleMonitorRegistry.getInstance()

    private fun <T> onMain(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return result!!.getOrThrow()
    }

    private fun until(what: String, condition: () -> Boolean) {
        val end = System.currentTimeMillis() + 10_000
        while (!condition()) {
            check(System.currentTimeMillis() < end) { "timed out waiting for: $what" }
            Thread.sleep(50)
        }
    }

    private fun inStage(stage: Stage) = onMain { monitor.getActivitiesInStage(stage).filterIsInstance<MainActivity>() }
    private fun appObservers() = onMain { (ProcessLifecycleOwner.get().lifecycle as LifecycleRegistry).observerCount }
    private fun action(activity: Activity) = onMain { activity.intent?.action }
    private fun open(intent: Intent) = context.startActivity(intent.setClass(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    @Test fun aShortcutOrTheReminderReachesTheActivityThatIsAlreadyThere() {
        val created = AtomicInteger()
        val count = ActivityLifecycleCallback { activity, stage -> if (activity is MainActivity && stage == Stage.CREATED) created.incrementAndGet() }
        onMain { monitor.addLifecycleCallback(count) }
        try {
            // As the launcher opens the app.
            open(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER))
            until("the app is open") { inStage(Stage.RESUMED).size == 1 }
            val first = inStage(Stage.RESUMED).single()
            val observersOpen = appObservers()

            // A shortcut while the app is open.
            open(Intent(OpenNext.ACTION_SEARCH))
            until("the shortcut reaches the open activity") { action(first) == OpenNext.ACTION_SEARCH }

            // A shortcut from the background (Home first).
            instrumentation.uiAutomation.performGlobalAction(AccessibilityService.GLOBAL_ACTION_HOME)
            until("the app is in the background") { inStage(Stage.STOPPED).contains(first) }
            open(Intent(OpenNext.ACTION_SCAN))
            until("the shortcut reaches the activity from the background") { action(first) == OpenNext.ACTION_SCAN }
            until("the app is back") { inStage(Stage.RESUMED).contains(first) }

            // The reminder's tap, with the notification's flags (BackupReminder).
            open(Intent(BackupReminderWorker.OPEN_BACKUP).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP))
            until("the reminder reaches the open activity") { action(first) == BackupReminderWorker.OPEN_BACKUP }

            assertEquals("no second activity", 1, created.get())
            assertSame(first, inStage(Stage.RESUMED).single())
            assertEquals("no observer added by the shortcuts or the reminder", observersOpen, appObservers())

            // The observer goes with the activity (the process outlives it).
            onMain { first.finish() }
            until("the activity's auto-lock observer is removed with it") { appObservers() == observersOpen - 1 }
        } finally {
            onMain { monitor.removeLifecycleCallback(count) }
        }
    }
}
