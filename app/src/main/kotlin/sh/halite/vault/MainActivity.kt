package sh.halite.vault

import android.app.Application
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.lifecycle.viewModelScope
import sh.halite.vault.ui.HaliteVaultApp
import java.lang.ref.WeakReference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/** What the screens need: the model, and a way to run its suspending steps. */
interface VaultHost {
    val model: AppModel
    fun launch(block: suspend AppModel.() -> Unit)

    /**
     * Where to go once unlocked (the reminder or an app shortcut was tapped), observed so it also
     * works while the app is already open; [openedNext] clears it.
     */
    val openNext: StateFlow<OpenNext?> get() = OpenNext.NOTHING
    fun openedNext() {}
}

/** Holds the model across configuration changes; the activity lends it the prompt. */
class AppViewModel(app: Application) : AndroidViewModel(app), VaultHost {
    private var activity = WeakReference<FragmentActivity>(null)

    override val model = AppModel(
        store = CoreStore(app.filesDir.resolve("vault").path),
        guard = AndroidKeyGuard(app),
        prompter = BiometricPrompter { activity.get() ?: error("No screen to show the prompt on.") },
        io = Dispatchers.IO,
        reminders = PrefsReminderStore(app),
    )

    private val next = MutableStateFlow<OpenNext?>(null)
    override val openNext: StateFlow<OpenNext?> = next

    /** The reminder or a shortcut was tapped: show its screen once unlocked. */
    fun request(open: OpenNext) {
        next.value = open
    }

    override fun openedNext() {
        next.value = null
    }

    fun attach(host: FragmentActivity) {
        activity = WeakReference(host)
    }

    override fun launch(block: suspend AppModel.() -> Unit) {
        viewModelScope.launch { model.block() }
    }

    override fun onCleared() {
        model.lock()
    }
}

/**
 * The only activity. FragmentActivity because androidx.biometric's prompt needs one; the UI
 * is Compose. Codes are on screen: no screenshots, no preview in the recent-apps view.
 *
 * singleTop (manifest): a shortcut or the reminder while the app is open or in the background
 * reaches this instance (onNewIntent) instead of stacking a second one, which would have its
 * own model, its own unlock prompt, and leave this one unlocked underneath.
 */
class MainActivity : FragmentActivity() {
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        OpenNext.from(intent.action)?.let(viewModel::request)
    }

    // Auto-lock (D31): the whole app leaving the screen, not just this activity (the prompt and
    // the file picker pause it briefly). Removed with the activity: the process outlives it.
    private val appLifecycle = object : DefaultLifecycleObserver {
        override fun onStop(owner: LifecycleOwner) = viewModel.model.onBackground()
        override fun onStart(owner: LifecycleOwner) {
            if (viewModel.model.onForeground()) viewModel.launch { unlock() }
        }
    }

    private val viewModel: AppViewModel by lazy {
        androidx.lifecycle.ViewModelProvider(this)[AppViewModel::class.java]
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        enableEdgeToEdge()
        viewModel.attach(this)

        ProcessLifecycleOwner.get().lifecycle.addObserver(appLifecycle)

        BackupReminderWorker.schedule(this)
        QuickActions.publish(this, hasCamera = packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_CAMERA_ANY))
        // Not again after a rotation: the activity is recreated with the same intent.
        if (savedInstanceState == null) OpenNext.from(intent?.action)?.let(viewModel::request)
        setContent { HaliteVaultApp(viewModel) }
    }

    override fun onDestroy() {
        ProcessLifecycleOwner.get().lifecycle.removeObserver(appLifecycle)
        super.onDestroy()
    }
}
