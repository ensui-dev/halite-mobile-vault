package dev.ensui.halite.vault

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
import dev.ensui.halite.vault.ui.HaliteVaultApp
import java.lang.ref.WeakReference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** What the screens need: the model, and a way to run its suspending steps. */
interface VaultHost {
    val model: AppModel
    fun launch(block: suspend AppModel.() -> Unit)

    /** Whether to open the backup screen (the reminder was tapped); reading it clears it. */
    fun takeOpenBackup(): Boolean = false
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

    /** The reminder was tapped: show the backup screen once unlocked. */
    var openBackup = false

    fun attach(host: FragmentActivity) {
        activity = WeakReference(host)
    }

    override fun takeOpenBackup(): Boolean = openBackup.also { openBackup = false }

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
 */
class MainActivity : FragmentActivity() {
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        if (intent.action == BackupReminderWorker.OPEN_BACKUP) viewModel.openBackup = true
    }

    private val viewModel: AppViewModel by lazy {
        androidx.lifecycle.ViewModelProvider(this)[AppViewModel::class.java]
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        enableEdgeToEdge()
        viewModel.attach(this)

        // Auto-lock (D31): the whole app leaving the screen, not just this activity (the
        // prompt and the file picker pause it briefly).
        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStop(owner: LifecycleOwner) = viewModel.model.onBackground()
            override fun onStart(owner: LifecycleOwner) {
                if (viewModel.model.onForeground()) viewModel.launch { unlock() }
            }
        })

        BackupReminderWorker.schedule(this)
        if (intent?.action == BackupReminderWorker.OPEN_BACKUP) viewModel.openBackup = true
        setContent { HaliteVaultApp(viewModel) }
    }
}
