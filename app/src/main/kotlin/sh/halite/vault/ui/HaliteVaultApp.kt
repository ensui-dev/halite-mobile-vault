package sh.halite.vault.ui

import sh.halite.ui.HaliteMotion
import android.provider.Settings
import androidx.compose.ui.graphics.lerp
import androidx.compose.material3.ListItemDefaults
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.Animatable
import android.content.Intent
import android.content.pm.PackageManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Checkbox
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SegmentedButton
import sh.halite.ui.HaliteIcons
import sh.halite.vault.Countdown
import sh.halite.vault.SetupKey
import sh.halite.ui.licences.HaliteLicences
import sh.halite.ui.licences.LicenceText
import sh.halite.ui.licences.LicencesList
import sh.halite.ui.licences.Notices
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.material3.Surface
import androidx.compose.material3.ButtonDefaults
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.LifecycleResumeEffect
import sh.halite.vault.VaultHost
import sh.halite.ui.Halite
import sh.halite.ui.HaliteApp
import androidx.compose.foundation.layout.requiredSize
import sh.halite.vault.CameraAccess
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.graphics.Color
import sh.halite.ui.HaliteTheme
import sh.halite.vault.Phase
import sh.halite.vault.copySensitive
import sh.halite.vault.pasteText
import sh.halite.core.AccountInfo
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import sh.halite.core.CodeInfo
import kotlin.math.roundToInt
import androidx.compose.ui.semantics.testTag
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.layout.Layout
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.input.ImeAction
import sh.halite.core.BackupNeed
import java.time.LocalDate
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Screens inside the unlocked vault. */

private enum class Route { CODES, ADD, SCAN, KEY, EDIT, BACKUP, SETTINGS, RESTORE, CHECK, LICENCES, LICENCE }

/** type.code.row (tokens; owner W-S8-4): codes in list rows, titleLarge in the default font, semibold, tabular figures. */
@Composable
private fun codeRow() = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum")

/** The next code under a code (DM10): `detail` with tabular figures. */
@Composable
private fun nextCode() = MaterialTheme.typography.bodyMedium.copy(fontFeatureSettings = "tnum")

/** A setup key as typed: `mono`, a long copyable string. */
@Composable
private fun setupKeyStyle() = MaterialTheme.typography.bodyLarge.copy(fontFamily = FontFamily.Monospace)

/** The service's first letter on surface.container (DM11): no service logos. */
@Composable
private fun LetterTile(title: String) {
    Box(
        Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(Halite.colors.surfaceContainer),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            title.trim().firstOrNull()?.uppercase() ?: "?",
            style = MaterialTheme.typography.titleMedium,
            color = Halite.colors.textDefault,
        )
    }
}

/** A screen's title: a heading for screen readers. */
@Composable
private fun ScreenTitle(text: String) {
    Text(text, modifier = Modifier.semantics { heading() })
}

/**
 * A failure under a screen's action: the error glyph, then the sentence in danger (pattern 4,
 * never colour alone; the glyph is decorative for screen readers); announced politely.
 */
@Composable
private fun ErrorLine(text: String) {
    Row(
        Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(
            HaliteIcons.XDiamondFill,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.error,
            modifier = Modifier.padding(top = 2.dp).size(20.dp).semantics { testTag = "error-glyph" },
        )
        Text(text, color = MaterialTheme.colorScheme.error)
    }
}

/** A field's error, in its supporting text: the error glyph, then the sentence (pattern 4). */
@Composable
private fun FieldError(text: String) {
    Row(
        Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Icon(HaliteIcons.XDiamondFill, contentDescription = null, modifier = Modifier.padding(top = 1.dp).size(16.dp).semantics { testTag = "error-glyph" })
        Text(text)
    }
}

/** Digits read one by one ("1 2 3 4 5 6"), not as a number. */
private fun spelled(digits: String) = digits.filter { it.isDigit() }.toList().joinToString(" ")

@Composable
fun HaliteVaultApp(vm: VaultHost) {
    val state by vm.model.state.collectAsState()
    val context = LocalContext.current
    val prefs = remember { AppPrefs(context.applicationContext) }
    val dark = when (prefs.appearance) {
        Appearance.SYSTEM -> isSystemInDarkTheme()
        Appearance.LIGHT -> false
        Appearance.DARK -> true
    }
    // A shortcut tapped with no vault to open (welcome, key lost) just opens the app there.
    val next by vm.openNext.collectAsState()
    LaunchedEffect(state.phase, next) {
        if (next != null && (state.phase == Phase.SETUP || state.phase == Phase.KEY_LOST)) vm.openedNext()
    }
    CompositionLocalProvider(LocalAppPrefs provides prefs, LocalDarkMark provides dark) {
        HaliteTheme(HaliteApp.VAULT, dark = dark) {
            when (state.phase) {
                Phase.SETUP -> SetupScreen(state.busy, state.status, state.noScreenLock, onCreate = { vm.launch { setup() } }, vm)
                Phase.LOCKED -> LockedScreen(state.busy, state.status, state.lockedAfterAway, state.lockedByHand) { vm.launch { unlock() } }
                Phase.KEY_LOST -> KeyLostScreen(state.noScreenLock, vm)
                Phase.UNLOCKED -> Unlocked(vm)
            }
        }
    }
}

@Composable
private fun Centred(content: @Composable () -> Unit) {
    // Centred while it fits; scrolls when it doesn't (200 % text, vault.md §10), so the buttons
    // are never cut off.
    BoxWithConstraints(Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(32.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) { content() }
    }
}

@Composable
private fun SetupScreen(busy: Boolean, status: String?, noScreenLock: Boolean, onCreate: () -> Unit, vm: VaultHost) {
    var restoring by rememberSaveable { mutableStateOf(false) }
    if (noScreenLock) {
        // Once a lock is set, the welcome screen is back (vault.md §1), also after a restore.
        restoring = false
        return NoScreenLockScreen(vm)
    }
    if (restoring) return RestoreScreen(vm) { restoring = false }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                // vault.md §1, welcome.
                AppMark()
                Text(
                    "Your codes, on this phone",
                    style = MaterialTheme.typography.headlineSmall,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.semantics { heading() },
                )
                Text(
                    "Halite Vault keeps your two-factor codes in an encrypted vault on this phone. Opening it needs your fingerprint, face or screen lock.",
                    textAlign = TextAlign.Center,
                )
                // `detail`: bodyMedium in text.muted.
                Text(
                    "After your first account, you'll save an encrypted backup. It's the only way back if you remove this phone's screen lock.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = Halite.colors.textMuted,
                    textAlign = TextAlign.Center,
                )
                Button(onClick = onCreate, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                    Text(if (busy) "Waiting for you to confirm…" else if (status != null) "Try again" else "Get started")
                }
                SecondaryButton(onClick = { restoring = true }, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                    Text("Restore from backup file")
                }
                // vault.md §1: setting up the key failed; Get started tries again.
                status?.let { ErrorLine(it) }
            }
        }
    }
}

/**
 * The app's mark at the top of the full-screen states (pattern 17): the launcher tile, the "va"
 * foreground on the accent background, cut as a launcher does (its 72 dp of the 108 dp layers
 * shown), at 64 dp like the privacy cover (components). Decorative: the title follows. At
 * accessibility text sizes (fontScale >= 1.5) it shrinks first, to 48 dp (pattern 17). In the
 * dark theme it's the dark pair (components: inside the app the mark follows the theme; the
 * launcher icon has no dark version).
 */
@Composable
private fun AppMark() {
    val dark = LocalDarkMark.current
    val tile = if (androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.5f) 48.dp else 64.dp
    Box(
        Modifier.size(tile)
            .clip(RoundedCornerShape(sh.halite.ui.HaliteRadius.dialog))
            .background(androidx.compose.ui.res.colorResource(if (dark) sh.halite.vault.R.color.mark_background_dark else sh.halite.vault.R.color.ic_launcher_background))
            .semantics { testTag = "app-mark" },
        contentAlignment = Alignment.Center,
    ) {
        androidx.compose.foundation.Image(
            androidx.compose.ui.res.painterResource(if (dark) sh.halite.vault.R.drawable.mark_foreground_dark else sh.halite.vault.R.drawable.ic_launcher_foreground),
            contentDescription = null,
            modifier = Modifier.requiredSize(tile * 1.5f).semantics { testTag = if (dark) "app-mark-dark" else "app-mark-light" },
        )
    }
}

/** The theme the app is shown in (its Appearance setting or the phone's), for [AppMark]. */
private val LocalDarkMark = androidx.compose.runtime.staticCompositionLocalOf { false }

/** Pattern 17, no screen lock: shown when setup or restore finds none. */
@Composable
private fun NoScreenLockScreen(vm: VaultHost) {
    val context = LocalContext.current
    // Back from Settings with a lock set: the state goes by itself.
    LifecycleResumeEffect(Unit) {
        vm.model.recheckScreenLock()
        onPauseOrDispose {}
    }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                AppMark()
                Text(
                    "Set a screen lock to use Halite Vault",
                    style = MaterialTheme.typography.headlineSmall,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.semantics { heading() },
                )
                Text("Halite Vault keeps your codes behind your phone's screen lock.", textAlign = TextAlign.Center)
                Button(
                    onClick = { context.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)) },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Open settings") }
            }
        }
    }
}

@Composable
private fun LockedScreen(busy: Boolean, status: String?, afterAway: Boolean, byHand: Boolean, onUnlock: () -> Unit) {
    // It prompts by itself, but not after Lock now (vault.md §2): then it waits for [Unlock].
    val promptNow = remember { !byHand }
    LaunchedEffect(Unit) { if (promptNow) onUnlock() }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                AppMark()
                Text("Halite Vault is locked", style = MaterialTheme.typography.headlineSmall, modifier = Modifier.semantics { heading() })
                // Pattern 17, locked: the body, then the auto-lock line under it.
                Text("Unlock with your fingerprint, face or screen lock.", textAlign = TextAlign.Center)
                if (afterAway) Text("Locked after 1 minute away.", textAlign = TextAlign.Center)
                Button(onClick = onUnlock, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text("Unlock") }
                // vault.md §2, unlock failed: danger with the error glyph (pattern 4, never colour alone).
                status?.let { ErrorLine(it) }
            }
        }
    }
}

@Composable
private fun KeyLostScreen(noScreenLock: Boolean, vm: VaultHost) {
    var restoring by rememberSaveable { mutableStateOf(false) }
    var confirmStartOver by remember { mutableStateOf(false) }
    if (noScreenLock) {
        restoring = false
        return NoScreenLockScreen(vm)
    }
    if (restoring) return RestoreScreen(vm) { restoring = false }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                // Pattern 17, key lost; vault.md §2.
                AppMark()
                Text(
                    "Halite Vault can't open your accounts",
                    style = MaterialTheme.typography.headlineSmall,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.semantics { heading() },
                )
                Text(
                    // DM29: only removing the screen lock loses the key.
                    "This phone's screen lock was removed, so the key that opens your accounts was deleted. Set a screen lock, then restore them from your backup file.",
                    textAlign = TextAlign.Center,
                )
                Button(onClick = { restoring = true }, modifier = Modifier.fillMaxWidth()) { Text("Restore from backup file") }
                SecondaryButton(onClick = { confirmStartOver = true }, modifier = Modifier.fillMaxWidth()) { Text("Delete all accounts and start over…") }
            }
        }
    }
    if (confirmStartOver) {
        DeleteAllDialog(count = null, onDismiss = { confirmStartOver = false }) {
            confirmStartOver = false
            vm.launch { startOver() }
        }
    }
}

/**
 * Deleting every account (DM14): the rare irreversible case, so the person types "delete".
 * [count] is null when the vault can't be opened (the key is lost). With one account, [only]
 * names it (vault.md §8); it's null if a search hides it.
 */
@Composable
private fun DeleteAllDialog(count: Int?, only: AccountInfo? = null, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    val one = count == 1
    var typed by remember { mutableStateOf("") }
    val ready = typed.trim().equals("delete", ignoreCase = true)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            ScreenTitle(
                when (count) {
                    null, 0 -> "Delete all accounts from this phone?"
                    1 -> only?.let { if (it.account.isBlank()) "Delete ${it.title} from this phone?" else "Delete ${it.title} (${it.account}) from this phone?" }
                        ?: "Delete your account from this phone?"
                    else -> "Delete all $count accounts from this phone?"
                },
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Only a backup file can bring ${if (one) "it" else "them"} back. Type “delete” to confirm.")
                OutlinedTextField(typed, { typed = it }, label = { Text("Type “delete”") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(onClick = onConfirm, enabled = ready) {
                Text(if (one) "Delete account" else "Delete all accounts", color = if (ready) Halite.colors.danger else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RestoreScreen(vm: VaultHost, merging: Boolean = false, onDone: () -> Unit = {}, onCancel: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var file by remember { mutableStateOf<ByteArray?>(null) }
    var passphrase by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    // The chosen file as the picker names it: "halite-backup-2026-12-01.halb · 1 December 2026".
    var chosen by remember { mutableStateOf<String?>(null) }
    // vault.md §7: from the second wrong passphrase on the same file, the damaged-copy hint.
    val hint = remember { sh.halite.vault.RestoreHint() }
    var showHint by remember { mutableStateOf(false) }
    var working by remember { mutableStateOf(false) }
    // From Settings (DM13): what the merge did, shown until Done.
    var merged by remember { mutableStateOf<String?>(null) }
    val state by vm.model.state.collectAsState()
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            file = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            error = if (file == null) "That file couldn't be read. Try choosing it again." else null
            chosen = if (file == null) null else chosenFile(context, uri)
            hint.fileChosen()
            showHint = false
        }
    }
    BackHandler(onBack = onCancel)
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Restore from backup file") },
            navigationIcon = { IconButton(onClick = onCancel) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            merged?.let { sentence ->
                Text(sentence, style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                // To Accounts, where what arrived is highlighted (pattern 14).
                Button(onClick = onDone, modifier = Modifier.fillMaxWidth()) { Text("Done") }
                return@Column
            }
            Text(
                if (merging) "Choose a backup file, then enter its passphrase. Accounts already on this phone aren't added twice."
                else "Choose your backup file, then enter its passphrase.",
            )
            // Step 1: the system picker (suite D33); the chosen file's name and date under it.
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                SecondaryButton(onClick = { pick.launch(arrayOf("*/*")) }, modifier = Modifier.fillMaxWidth()) {
                    Text(if (file == null) "Choose backup file" else "Choose another file")
                }
                chosen?.let {
                    Text(it, style = MaterialTheme.typography.bodyMedium, color = Halite.colors.textMuted, modifier = Modifier.padding(horizontal = 4.dp))
                }
            }
            // Step 2, with show/hide.
            PassphraseField(value = passphrase, onChange = { passphrase = it }, label = "Passphrase", supporting = null)
            (error ?: state.status)?.let { ErrorLine(it) }
            if (showHint) {
                Text(sh.halite.vault.RestoreHint.SENTENCE, style = MaterialTheme.typography.bodyMedium, color = Halite.colors.textMuted)
            }
            Button(
                enabled = file != null && passphrase.isNotEmpty() && !working && !state.busy,
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    working = true
                    error = null
                    showHint = false
                    scope.launch {
                        val read = vm.model.readBackup(file!!, passphrase.toByteArray())
                        // The core's sentences, as written ("That passphrase doesn't open this backup.", …).
                        read.onFailure { error = it.message; showHint = hint.failed(it) }
                        read.onSuccess { count ->
                            passphrase = ""
                            if (merging) {
                                vm.model.mergeRestored()
                                    .onSuccess { merged = it.sentence() }
                                    .onFailure { error = it.message }
                            } else {
                                vm.model.restore(count)
                            }
                        }
                        working = false
                    }
                },
            ) {
                // vault.md §1: making the new key failed (the key line shows): Restore reads Try again.
                Text(if (working || state.busy) "Restoring…" else if (state.status != null) "Try again" else "Restore")
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Unlocked(vm: VaultHost) {
    val state by vm.model.state.collectAsState()
    var route by rememberSaveable { mutableStateOf(Route.CODES) }
    // Where Scan and the setup-key form go back to (pattern 12): Add account when opened from
    // it, Accounts when opened from the empty state or a shortcut. Adding always ends on Accounts.
    var from by rememberSaveable { mutableStateOf(Route.CODES) }
    // The open licence row, by name (rows are unique by name within the notices).
    var licence by rememberSaveable { mutableStateOf("") }
    var editing by remember { mutableStateOf<AccountInfo?>(null) }
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current

    // Search lives in the top bar (vault.md §3): its action turns the bar into the field; Back
    // or the arrow closes it and clears the query. Kept across Edit and back, like the query.
    var searching by rememberSaveable { mutableStateOf(false) }

    // The reminder or an app shortcut was tapped (vault.md §9): its screen, now or once unlocked.
    val next by vm.openNext.collectAsState()
    LaunchedEffect(next) {
        when (next ?: return@LaunchedEffect) {
            sh.halite.vault.OpenNext.BACKUP -> route = Route.BACKUP
            sh.halite.vault.OpenNext.SCAN -> {
                from = Route.CODES
                route = Route.SCAN
            }
            sh.halite.vault.OpenNext.SEARCH -> {
                route = Route.CODES
                searching = true
            }
        }
        vm.openedNext()
    }

    // The first account: a backup is required now (D30), no way around it.
    if (state.backupNeed == BackupNeed.FIRST && route != Route.BACKUP) route = Route.BACKUP
    BackHandler(enabled = route != Route.CODES && state.backupNeed != BackupNeed.FIRST) {
        route = if (route == Route.SCAN || route == Route.KEY) from else Route.CODES
    }

    when (route) {
        Route.ADD -> return AddScreen(
            vm,
            onScan = { from = Route.ADD; route = Route.SCAN },
            onKey = { from = Route.ADD; route = Route.KEY },
            onDone = { route = Route.CODES },
        )
        Route.KEY -> return SetupKeyScreen(vm, onBack = { route = from }, onDone = { route = Route.CODES })
        Route.SCAN -> return ScanScreen(vm, onBack = { route = from }, onDone = { route = Route.CODES })
        Route.EDIT -> return EditScreen(vm, editing!!, onDone = { route = Route.CODES })
        Route.BACKUP -> return BackupScreen(vm, required = state.backupNeed == BackupNeed.FIRST, onDone = { route = Route.CODES })
        Route.SETTINGS -> return SettingsScreen(
            vm,
            onBackup = { route = Route.BACKUP },
            onRestore = { route = Route.RESTORE },
            onCheck = { route = Route.CHECK },
            onLicences = { route = Route.LICENCES },
            onDone = { route = Route.CODES },
        )
        Route.RESTORE -> return RestoreScreen(vm, merging = true, onDone = { route = Route.CODES }) { route = Route.SETTINGS }
        Route.CHECK -> return CheckBackupScreen(vm, onBackup = { route = Route.BACKUP }) { route = Route.SETTINGS }
        Route.LICENCES -> return LicencesScreen(onOpen = { licence = it.name; route = Route.LICENCE }, onBack = { route = Route.SETTINGS })
        Route.LICENCE -> return LicenceScreen(licence, onBack = { route = Route.LICENCES })
        Route.CODES -> {}
    }

    val hideCodes = LocalAppPrefs.current.hideCodes
    // With Hide codes on, the one code shown for now (vault.md §3): 10 s, restarted by each Show,
    // and hidden again when the person leaves the screen or the app.
    var revealed by remember { mutableStateOf<Pair<Long, Int>?>(null) }
    revealed?.let { r ->
        LaunchedEffect(r) {
            delay(SHOW_CODE_MS)
            if (revealed == r) revealed = null
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { revealed = null }
    // The row that just copied its code says so for 2 s (pattern 11, vault.md §3); each copy
    // restarts the 2 s, also on the same row.
    var copied by remember { mutableStateOf<Pair<Long, Int>?>(null) }
    copied?.let { c ->
        LaunchedEffect(c) {
            delay(COPIED_MS)
            if (copied == c) copied = null
        }
    }
    // "Restored 3 accounts." after a restore on first run or key lost (vault.md §7): a plain
    // confirmation, so a short snackbar on Android (pattern 11).
    // Shown from the screen's scope: clearing the state must not cancel the snackbar.
    val snackbar = remember { SnackbarHostState() }
    val snackbarScope = rememberCoroutineScope()
    LaunchedEffect(state.restored) {
        val n = state.restored ?: return@LaunchedEffect
        snackbarScope.launch { snackbar.showSnackbar(if (n == 1) "Restored 1 account." else "Restored $n accounts.") }
        vm.model.restoredShown()
    }
    // One row at a time has its Edit revealed by a swipe (vault.md §3, Android details).
    var swiped by remember { mutableStateOf<Long?>(null) }
    // Delete… from a row's menu or its TalkBack action, waiting for the confirmation.
    var deleting by remember { mutableStateOf<AccountInfo?>(null) }
    LaunchedEffect(Unit) {
        while (true) {
            vm.model.tick()
            delay(1000)
        }
    }
    // The title countdown follows the period most accounts use; rows on another one say their own.
    val period = Countdown.mainPeriod(state.codes.values.map { it.period.toInt() })
    val secondsLeft = state.codes.values.firstOrNull { it.period.toInt() == period }?.secondsLeft?.toInt() ?: period
    val ending = secondsLeft <= sh.halite.vault.NEXT_CODE_SECONDS

    var overflow by remember { mutableStateOf(false) }
    val closeSearch = {
        searching = false
        vm.model.search("")
    }
    BackHandler(enabled = searching, onBack = closeSearch)
    // The last account deleted while searching: nothing left to search.
    LaunchedEffect(state.accountCount) { if (state.accountCount == 0 && searching) closeSearch() }

    Scaffold(
        topBar = {
            if (searching) {
                val focus = remember { FocusRequester() }
                LaunchedEffect(Unit) { focus.requestFocus() }
                TopAppBar(
                    navigationIcon = { IconButton(onClick = closeSearch) { Icon(HaliteIcons.ArrowLeft, "Close search") } },
                    title = {
                        TextField(
                            value = state.query,
                            onValueChange = { vm.model.search(it) },
                            placeholder = { Text("Search accounts") },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                            colors = TextFieldDefaults.colors(
                                focusedContainerColor = androidx.compose.ui.graphics.Color.Transparent,
                                unfocusedContainerColor = androidx.compose.ui.graphics.Color.Transparent,
                                focusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                                unfocusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                            ),
                            modifier = Modifier.fillMaxWidth().focusRequester(focus),
                        )
                    },
                )
            } else {
                TopAppBar(
                    title = { ScreenTitle("Accounts") },
                    actions = {
                        if (state.accountCount > 0) {
                            IconButton(onClick = { searching = true }) { Icon(HaliteIcons.MagnifyingGlass, "Search accounts") }
                        }
                        Box {
                            IconButton(onClick = { overflow = true }) { Icon(HaliteIcons.DotsThreeVertical, "More options") }
                            DropdownMenu(expanded = overflow, onDismissRequest = { overflow = false }) {
                                DropdownMenuItem(text = { Text("Lock now") }, onClick = { overflow = false; vm.model.lock() })
                                DropdownMenuItem(text = { Text("Settings") }, onClick = { overflow = false; route = Route.SETTINGS })
                            }
                        }
                    },
                )
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
        floatingActionButton = {
            // One primary action per view: with no accounts, the empty state's button is it (DM15).
            if (state.accountCount > 0) {
                // The content overload: its label is always there. The icon-and-text overload puts
                // the text in an expand animation, and on the M500 the button had no name at all
                // for TalkBack.
                ExtendedFloatingActionButton(onClick = { route = Route.ADD }) {
                    Icon(HaliteIcons.Plus, contentDescription = null)
                    Spacer(Modifier.width(12.dp))
                    Text("Add account")
                }
            }
        },
    ) { pad ->
        Column(Modifier.padding(pad)) {
            if (state.codes.isNotEmpty()) {
                // Never colour alone: the words change too. Not itself a live region: each row's
                // sentence says when its code changes, so nothing is announced each second.
                Text(
                    "Codes change in $secondsLeft s",
                    style = nextCode(),
                    color = if (ending) Halite.colors.warning else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                )
                // vault.md §10: announced once, at 5 s left. This live region exists only during
                // the last 5 s, with words that don't change, so it speaks once per cycle (and
                // there's never an unlabelled node on screen).
                if (ending) {
                    Box(
                        Modifier.size(1.dp).semantics {
                            liveRegion = LiveRegionMode.Polite
                            contentDescription = "Codes change in ${sh.halite.vault.NEXT_CODE_SECONDS} seconds"
                        },
                    )
                }
            }
            // With no accounts, neither the countdown line nor its bar (vault.md §3).
            if (state.codes.isNotEmpty()) {
                LinearProgressIndicator(
                    progress = { secondsLeft / period.toFloat() },
                    // Decorative (hidden from screen readers).
                    // (The tag is for tests; screen readers don't read tags.)
                    modifier = Modifier.fillMaxWidth().clearAndSetSemantics { testTag = "countdown-bar" },
                    color = if (ending) Halite.colors.warning else MaterialTheme.colorScheme.primary,
                )
            }
            // vault.md §2 (DM29): once, after an unlock that found the fingerprints or faces changed.
            if (state.enrolmentChanged) {
                Surface(color = Halite.colors.warningSubtle, contentColor = Halite.colors.warningSubtleOn) {
                    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 4.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(HaliteIcons.Warning, contentDescription = null, modifier = Modifier.size(20.dp))
                        Text(
                            "This phone's fingerprints or faces changed. If that wasn't you, change your screen lock.",
                            style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.weight(1f).padding(horizontal = 12.dp, vertical = 8.dp),
                        )
                        TextButton(
                            onClick = { vm.model.enrolmentWarningDismissed() },
                            colors = ButtonDefaults.textButtonColors(contentColor = Halite.colors.warningSubtleOn),
                        ) { Text("Dismiss") }
                    }
                }
            }
            if (state.backupNeed == BackupNeed.STALE) {
                ListItem(
                    headlineContent = { Text(sh.halite.vault.backupGap(state.notBackedUp)) },
                    trailingContent = { TextButton(onClick = { route = Route.BACKUP }) { Text("Back up") } },
                )
            }
            if (state.accountCount == 0) {
                val hasCamera = remember { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) }
                Centred {
                    Text("No accounts yet", style = MaterialTheme.typography.titleLarge, modifier = Modifier.semantics { heading() })
                    Text("When a service offers two-factor sign-in, scan its QR code here.", textAlign = TextAlign.Center)
                    if (hasCamera) Button(onClick = { from = Route.CODES; route = Route.SCAN }) { Text("Scan a QR code") }
                    TextButton(onClick = { from = Route.CODES; route = Route.KEY }) { Text("Enter a setup key instead") }
                }
                return@Column
            }
            // vault.md §3, search with no results.
            if (state.accounts.isEmpty() && state.query.isNotBlank()) {
                Column(
                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        "No accounts match “${state.query.trim()}”.",
                        textAlign = TextAlign.Center,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                    )
                    TextButton(onClick = { vm.model.search("") }) { Text("Clear search") }
                }
                return@Column
            }
            if (state.highlighted.isNotEmpty()) {
                LaunchedEffect(state.highlighted) {
                    // After every row's fade has ended (clearing restarts their effects).
                    delay(HaliteMotion.highlight.durationMs.toLong() + HaliteMotion.REDUCED_MS + 400)
                    vm.model.highlightShown()
                }
            }
            val reduceMotion = remember {
                Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
            }
            // TalkBack hears "Copied" once per copy: this live region exists only while a row
            // says it (the rows' own semantics are their sentence).
            copied?.let { c ->
                key(c) {
                    Box(Modifier.size(1.dp).semantics { liveRegion = LiveRegionMode.Polite; contentDescription = "Copied" })
                }
            }
            LazyColumn {
                items(state.accounts, key = { it.id.toLong() }) { account ->
                    val fresh = account.id.toLong() in state.highlighted
                    val glow = remember { Animatable(if (fresh) 1f else 0f) }
                    LaunchedEffect(fresh) {
                        if (fresh) {
                            glow.snapTo(1f)
                            if (reduceMotion) {
                                // Animations off: full colour for the whole 2 s, then a 100 ms change.
                                delay(HaliteMotion.highlight.durationMs.toLong())
                                glow.animateTo(0f, tween(HaliteMotion.REDUCED_MS))
                            } else {
                                // Pattern 14: a just-added row's accent.subtle tint fades out over 2 s, starting at once.
                                glow.animateTo(0f, HaliteMotion.highlight.spec())
                            }
                        }
                    }
                    val code = state.codes[account.id.toLong()]
                    // This row's own time: its period may not be the title's.
                    val rowLeft = code?.secondsLeft?.toInt() ?: secondsLeft
                    val hidden = hideCodes && revealed?.first != account.id.toLong()
                    val id = account.id.toLong()
                    val copy = {
                        if (code != null) {
                            copySensitive(context, code.digits)
                            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) // haptic.selection (D18)
                            copied = id to ((copied?.second ?: 0) + 1)
                        }
                    }
                    AccountRow(
                        account = account,
                        code = code,
                        next = if (hidden) null else state.next[id],
                        rowLeft = rowLeft,
                        ownPeriod = code != null && code.period.toInt() != period,
                        hidden = hidden,
                        hideCodes = hideCodes,
                        copied = copied?.first == id,
                        tint = lerp(MaterialTheme.colorScheme.surface, Halite.colors.accentSubtle, glow.value),
                        swipedOpen = swiped == id,
                        onSwiped = { open -> swiped = if (open) id else if (swiped == id) null else swiped },
                        reduceMotion = reduceMotion,
                        actions = RowActions(
                            copy = copy,
                            show = { revealed = id to ((revealed?.second ?: 0) + 1) },
                            hide = { revealed = null },
                            edit = { swiped = null; editing = account; route = Route.EDIT },
                            delete = { swiped = null; deleting = account },
                        ),
                    )
                    HorizontalDivider()
                }
            }
        }
    }
    deleting?.let { account ->
        DeleteAccountDialog(account, onDismiss = { deleting = null }) {
            deleting = null
            vm.model.remove(account.id.toLong())
        }
    }
}


/** What a row does (vault.md §3); every one is also reachable without gestures. */
private class RowActions(
    /** Also a tap's only meaning, with Hide codes on too (it copies without showing). */
    val copy: () -> Unit,
    val show: () -> Unit,
    val hide: () -> Unit,
    val edit: () -> Unit,
    val delete: () -> Unit,
)

/** How far a swipe opens a row to reveal Edit. */
private val EDIT_REVEAL = 96.dp

/**
 * One account (vault.md §3): a tap copies; a long press opens the menu (Copy code, Show code,
 * Edit, Delete…); swiping toward the start reveals Edit, which stays until tapped or swiped
 * back, never a delete. TalkBack reads one sentence and gets the menu's items as actions.
 */
@Composable
private fun AccountRow(
    account: AccountInfo,
    code: CodeInfo?,
    next: CodeInfo?,
    rowLeft: Int,
    ownPeriod: Boolean,
    hidden: Boolean,
    /** Hide codes is on: the code has its Show / Hide button. */
    hideCodes: Boolean,
    copied: Boolean,
    tint: androidx.compose.ui.graphics.Color,
    swipedOpen: Boolean,
    onSwiped: (Boolean) -> Unit,
    reduceMotion: Boolean,
    actions: RowActions,
) {
    var menu by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val revealPx = with(LocalDensity.current) { EDIT_REVEAL.toPx() }
    // Toward the start: left in left-to-right layouts, right in right-to-left ones.
    val towardStart = if (LocalLayoutDirection.current == LayoutDirection.Rtl) 1f else -1f
    val offset = remember { Animatable(0f) }
    suspend fun settle(open: Boolean) {
        val target = if (open) towardStart * revealPx else 0f
        if (reduceMotion) offset.snapTo(target) else offset.animateTo(target, HaliteMotion.state.spec())
    }
    // Closed from outside (another row opened, or an action ran).
    LaunchedEffect(swipedOpen) { if (!swipedOpen && offset.value != 0f) settle(false) }

    val sentence = when {
        hidden -> "${account.title}, ${account.account}, code hidden"
        else -> "${account.title}, ${account.account}, code ${spelled(code?.digits ?: "")}, changes in $rowLeft seconds" +
            (next?.let { n -> ", next code ${spelled(n.digits)}" } ?: "")
    }
    Box {
        // The revealed action, behind the row at its end.
        Box(
            Modifier.matchParentSize().background(Halite.colors.actionPrimarySubtle),
            contentAlignment = Alignment.CenterEnd,
        ) {
            Box(
                Modifier.width(EDIT_REVEAL).fillMaxHeight()
                    .then(
                        if (swipedOpen) Modifier.clickable(role = Role.Button, onClick = actions.edit)
                        // Covered by the row: not there for TalkBack either (Edit is a row action).
                        else Modifier.clearAndSetSemantics {},
                    ),
                contentAlignment = Alignment.Center,
            ) {
                // Components §10: pencil-simple with the word "Edit" (the icon is decorative).
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(HaliteIcons.PencilSimple, contentDescription = null, tint = Halite.colors.actionPrimarySubtleOn)
                    Spacer(Modifier.height(4.dp))
                    Text("Edit", color = Halite.colors.actionPrimarySubtleOn, style = MaterialTheme.typography.labelLarge)
                }
            }
        }
        ListItem(
            modifier = Modifier
                .absoluteOffset { IntOffset(offset.value.roundToInt(), 0) }
                .draggable(
                    orientation = Orientation.Horizontal,
                    state = rememberDraggableState { delta ->
                        val lo = minOf(0f, towardStart * revealPx)
                        val hi = maxOf(0f, towardStart * revealPx)
                        scope.launch { offset.snapTo((offset.value + delta).coerceIn(lo, hi)) }
                    },
                    onDragStopped = { velocity ->
                        val flung = velocity * towardStart > 1000f
                        val open = flung || (kotlin.math.abs(offset.value) > revealPx / 2 && velocity * towardStart > -1000f)
                        onSwiped(open)
                        settle(open)
                    },
                )
                // One sentence for the row; its texts are cleared below so they don't repeat it.
                // Not clearAndSetSemantics: the Show / Hide button stays its own control.
                .semantics(mergeDescendants = true) {
                    contentDescription = sentence
                    role = Role.Button
                    customActions = buildList {
                        add(CustomAccessibilityAction("Copy code") { actions.copy(); true })
                        if (hidden) add(CustomAccessibilityAction("Show code") { actions.show(); true })
                        else if (hideCodes) add(CustomAccessibilityAction("Hide code") { actions.hide(); true })
                        add(CustomAccessibilityAction("Edit") { actions.edit(); true })
                        add(CustomAccessibilityAction("Delete") { actions.delete(); true })
                    }
                    onClick { actions.copy(); true }
                }
                .combinedClickable(onClick = actions.copy, onLongClick = { menu = true })
                .heightIn(min = 72.dp),
            colors = ListItemDefaults.colors(containerColor = tint),
            leadingContent = { Box(Modifier.clearAndSetSemantics {}) { LetterTile(account.title) } },
            // The names and the code side by side, or the code under the names when they don't
            // fit beside it (vault.md §3 and §10: large text).
            headlineContent = { NamesAndCode(names = {
                Column(Modifier.clearAndSetSemantics { testTag = "row-names" }) {
                    Text(account.title)
                    // "Copied" takes the account line's place; the line keeps its space, so the
                    // layout doesn't move while it shows. The code stays readable.
                    Box {
                        Text(
                            account.account,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.alpha(if (copied) 0f else 1f),
                        )
                        if (copied) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(HaliteIcons.CheckCircle, contentDescription = null, modifier = Modifier.size(16.dp), tint = Halite.colors.textDefault)
                                Spacer(Modifier.width(4.dp))
                                Text("Copied", style = MaterialTheme.typography.bodyMedium, color = Halite.colors.textDefault)
                            }
                        }
                    }
                    if (ownPeriod) {
                        Text(
                            "Changes in $rowLeft s",
                            style = nextCode(),
                            color = if (rowLeft <= sh.halite.vault.NEXT_CODE_SECONDS) Halite.colors.warning else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }, code = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.clearAndSetSemantics { testTag = "row-code" }, horizontalAlignment = Alignment.End) {
                        Text(if (hidden) "••• •••" else code?.display ?: "", style = codeRow(), color = MaterialTheme.colorScheme.primary)
                        next?.let { Text("Next: ${it.display}", style = nextCode(), color = Halite.colors.textMuted) }
                    }
                    if (hideCodes) {
                        // Shows this code for 10 s; while shown, hides it early (components §10).
                        IconButton(onClick = if (hidden) actions.show else actions.hide, modifier = Modifier.size(48.dp)) {
                            Icon(
                                if (hidden) HaliteIcons.Eye else HaliteIcons.EyeSlash,
                                contentDescription = if (hidden) "Show code for ${account.title}" else "Hide code for ${account.title}",
                            )
                        }
                    }
                }
            }) },
        )
        // The long-press menu ("More"), anchored to the row; Delete… last, in danger (components §2).
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text("Copy code") }, onClick = { menu = false; actions.copy() })
            if (hidden) DropdownMenuItem(text = { Text("Show code") }, onClick = { menu = false; actions.show() })
            else if (hideCodes) DropdownMenuItem(text = { Text("Hide code") }, onClick = { menu = false; actions.hide() })
            DropdownMenuItem(text = { Text("Edit") }, onClick = { menu = false; actions.edit() })
            DropdownMenuItem(text = { Text("Delete…", color = Halite.colors.danger) }, onClick = { menu = false; actions.delete() })
        }
    }
}

/** Deleting an account (vault.md §5's confirmation, also from a row). */
@Composable
private fun DeleteAccountDialog(account: AccountInfo, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { ScreenTitle("Delete ${account.title} (${account.account})?") },
        text = { Text("You'll need the service's setup link or QR code again to add it back.") },
        confirmButton = { TextButton(onClick = onConfirm) { Text("Delete ${account.title}", color = Halite.colors.danger) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

/**
 * Add account (vault.md §4, Android layout): three stacked ways, most common first. [Paste a
 * setup link] reads the clipboard once and shows the field: filled with what was there, or
 * empty and focused.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AddScreen(vm: VaultHost, onScan: () -> Unit, onKey: () -> Unit, onDone: () -> Unit) {
    val context = LocalContext.current
    var link by remember { mutableStateOf("") }
    var pasting by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val field = remember { FocusRequester() }
    var focusField by remember { mutableStateOf(false) }
    LaunchedEffect(pasting, focusField) {
        if (pasting && focusField) {
            field.requestFocus()
            focusField = false
        }
    }
    val hasCamera = remember { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) }
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Add account") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (hasCamera) Button(onClick = onScan, modifier = Modifier.fillMaxWidth()) { Text("Scan a QR code") }
            SecondaryButton(
                onClick = {
                    val pasted = pasteText(context)?.trim().orEmpty()
                    link = pasted
                    error = null
                    pasting = true
                    focusField = pasted.isEmpty()
                },
                modifier = Modifier.fillMaxWidth(),
            ) { Text("Paste a setup link") }
            if (pasting) {
                OutlinedTextField(
                    value = link,
                    onValueChange = { link = it; error = null },
                    label = { Text("Setup link") },
                    placeholder = { Text("otpauth://…", style = setupKeyStyle()) },
                    textStyle = setupKeyStyle(),
                    isError = error != null,
                    // The hint, which an error replaces while shown (pattern 4).
                    supportingText = {
                        val message = error
                        if (message != null) {
                            FieldError(message)
                        } else {
                            Text("Or paste the setup link (it starts with otpauth://) that the service shows next to its QR code.")
                        }
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth().focusRequester(field),
                )
                Button(
                    enabled = link.isNotBlank(),
                    modifier = Modifier.fillMaxWidth(),
                    onClick = {
                        error = vm.model.addLink(link.trim().toByteArray())
                        if (error == null) {
                            link = ""
                            onDone()
                        }
                    },
                ) { Text("Add account") }
            }
            SecondaryButton(onClick = onKey, modifier = Modifier.fillMaxWidth()) { Text("Enter a setup key") }
        }
    }
}

/** Adding an account from a setup key typed by hand. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SetupKeyScreen(vm: VaultHost, onBack: () -> Unit, onDone: () -> Unit) {
    var service by remember { mutableStateOf("") }
    var account by remember { mutableStateOf("") }
    var key by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var options by remember { mutableStateOf(SetupKey.Options()) }
    var moreOpen by rememberSaveable { mutableStateOf(false) }
    BackHandler(onBack = onBack)
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Enter a setup key") },
            navigationIcon = { IconButton(onClick = onBack) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        Column(
            Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            OutlinedTextField(service, { service = it; error = null }, label = { Text("Service") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(account, { account = it; error = null }, label = { Text("Account") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(
                key, { key = it; error = null },
                label = { Text("Setup key") },
                isError = error != null,
                // The hint, which an error replaces while shown (pattern 4).
                supportingText = {
                    val message = error
                    if (message != null) {
                        FieldError(message)
                    } else {
                        Text("Spaces don't matter.")
                    }
                },
                textStyle = setupKeyStyle(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, autoCorrectEnabled = false),
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            // vault.md §3: collapsed, with its summary; defaults pre-set.
            ListItem(
                headlineContent = { Text("More options") },
                supportingContent = { Text(options.summary) },
                trailingContent = { Text(if (moreOpen) "Hide" else "Show", color = MaterialTheme.colorScheme.primary) },
                modifier = Modifier.clickable(role = Role.Button, onClickLabel = if (moreOpen) "Hide more options" else "Show more options") {
                    moreOpen = !moreOpen
                }.semantics { stateDescription = if (moreOpen) "Expanded" else "Collapsed" },
            )
            if (moreOpen) {
                Text("Change these only if the service says so.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Choice("Digits", SetupKey.Options.DIGITS, options.digits, { "$it" }) { options = options.copy(digits = it); error = null }
                Choice("Changes every", SetupKey.Options.PERIODS, options.period, { "$it seconds" }) { options = options.copy(period = it); error = null }
                Choice("Algorithm", SetupKey.Algorithm.entries, options.algorithm, { it.label }) { options = options.copy(algorithm = it); error = null }
            }
            Button(
                enabled = account.isNotBlank() && key.isNotBlank(),
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    val link = SetupKey.link(service, account, key, options)
                    error = if (link == null) "That setup key has characters that can't be in one. Check it and try again."
                    else vm.model.addLink(link.toByteArray())
                    if (error == null) {
                        key = ""
                        onDone()
                    }
                },
            ) { Text("Add account") }
        }
    }
}

/**
 * Scan a QR code (vault.md §4). Asks for the camera when opened; refused, a full-screen state
 * in its place with one way on: [Allow camera] while the system can still ask, [Open settings]
 * once it can't. Back returns to where it was opened from.
 */
@Composable
private fun ScanScreen(vm: VaultHost, onBack: () -> Unit, onDone: () -> Unit) {
    val context = LocalContext.current
    fun granted() = androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.CAMERA) ==
        PackageManager.PERMISSION_GRANTED
    val prefs = LocalAppPrefs.current
    var access by remember { mutableStateOf(if (granted()) CameraAccess.GRANTED else CameraAccess.ASKING) }
    // The request came from [Allow camera] (not the ask on opening).
    var byButton by remember { mutableStateOf(false) }
    val ask = rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) {
            prefs.cameraRefused = false
            access = CameraAccess.GRANTED
        } else {
            val activity = context.findActivity()
            val rationale = activity != null &&
                androidx.core.app.ActivityCompat.shouldShowRequestPermissionRationale(activity, android.Manifest.permission.CAMERA)
            access = CameraAccess.afterRefusal(rationale, refusedBefore = prefs.cameraRefused, askedByButton = byButton)
            if (rationale) prefs.cameraRefused = true
        }
    }
    LaunchedEffect(Unit) { if (access == CameraAccess.ASKING) ask.launch(android.Manifest.permission.CAMERA) }
    // Back from the system settings with the camera allowed: the scanner, with no extra step.
    LifecycleResumeEffect(Unit) {
        if ((access == CameraAccess.CAN_ASK || access == CameraAccess.BLOCKED) && granted()) access = CameraAccess.GRANTED
        onPauseOrDispose {}
    }
    BackHandler(onBack = onBack)
    when (access) {
        CameraAccess.GRANTED, CameraAccess.ASKING -> CameraScanner(vm, camera = access == CameraAccess.GRANTED, onBack = onBack, onDone = onDone)
        CameraAccess.CAN_ASK, CameraAccess.BLOCKED -> NoCameraScreen(
            canAsk = access == CameraAccess.CAN_ASK,
            onAllow = {
                byButton = true
                ask.launch(android.Manifest.permission.CAMERA)
            },
            onBack = onBack,
        )
    }
}

/** The activity a context belongs to, through any wrappers. */
private fun android.content.Context.findActivity(): android.app.Activity? {
    var c: android.content.Context? = this
    while (c is android.content.ContextWrapper) {
        if (c is android.app.Activity) return c
        c = c.baseContext
    }
    return null
}

/** No camera permission (vault.md §4): pattern 17's layout, in the app's own theme. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun NoCameraScreen(canAsk: Boolean, onAllow: () -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Scan a QR code") },
            navigationIcon = { IconButton(onClick = onBack) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                Text(
                    "Halite Vault needs the camera to scan QR codes. You can also paste the setup link or enter the setup key.",
                    color = Halite.colors.textDefault,
                    textAlign = TextAlign.Center,
                )
                if (canAsk) {
                    Button(onClick = onAllow, modifier = Modifier.fillMaxWidth()) { Text("Allow camera") }
                } else {
                    Button(
                        onClick = {
                            context.startActivity(
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.fromParts("package", context.packageName, null)),
                            )
                        },
                        modifier = Modifier.fillMaxWidth(),
                    ) { Text("Open settings") }
                }
            }
        }
    }
}

/**
 * The scanner (vault.md §4, Android layout): the camera fills the screen behind a transparent
 * top bar, always in the dark theme's colours (it sits on a camera image), with the frame guide
 * and the prompt card near the bottom. [camera] is false while the permission is being asked:
 * the same screen, without the camera yet.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CameraScanner(vm: VaultHost, camera: Boolean, onBack: () -> Unit, onDone: () -> Unit) {
    var error by remember { mutableStateOf<String?>(null) }
    // vault.md §4: a QR code that isn't a setup code is ignored; after 5 s on one, the scanner says so.
    var notASetupCode by remember { mutableStateOf(false) }
    val notice = remember { sh.halite.vault.ScanNotice() }
    val main = remember { android.os.Handler(android.os.Looper.getMainLooper()) }
    // vault.md §4, components §10: a torch toggle when the camera has a flash. It's off again
    // when the app goes to the background (the camera closes then) or the screen is left.
    var hasTorch by remember { mutableStateOf(false) }
    var torchOn by remember { mutableStateOf(false) }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { torchOn = false }
    HaliteTheme(HaliteApp.VAULT, dark = true) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            if (camera) {
                QrScanner(
                    modifier = Modifier.fillMaxSize(),
                    torchOn = torchOn,
                    onHasTorch = { hasTorch = it },
                    onFrame = { luma, w, h, stride ->
                        // On the camera's thread: the result goes to the screen on the main one.
                        val result = vm.model.scanFrame(luma, w, h, stride)
                        val scan = result.getOrNull()
                        val show = scan?.let { notice.frame(it, android.os.SystemClock.elapsedRealtime()) } ?: false
                        main.post {
                            result.onFailure { e -> error = e.message }
                            notASetupCode = show
                            if (scan is sh.halite.vault.Scan.Added) onDone()
                        }
                        scan is sh.halite.vault.Scan.Added || result.isFailure
                    },
                )
            }
            ScanGuide(Modifier.fillMaxSize())
            TopAppBar(
                title = { ScreenTitle("Scan a QR code") },
                navigationIcon = { IconButton(onClick = onBack) { Icon(HaliteIcons.ArrowLeft, "Back") } },
                actions = {
                    if (hasTorch) {
                        IconButton(onClick = { torchOn = !torchOn }) {
                            Icon(
                                if (torchOn) HaliteIcons.FlashlightFill else HaliteIcons.Flashlight,
                                contentDescription = if (torchOn) "Turn off torch" else "Turn on torch",
                            )
                        }
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = Color.Transparent),
            )
            // The prompt card (surface.raised), near the bottom above the navigation bar; the
            // not-a-setup-code notice is its second line.
            Surface(
                color = Halite.colors.surfaceRaised,
                contentColor = Halite.colors.textDefault,
                shape = RoundedCornerShape(sh.halite.ui.HaliteRadius.container),
                modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding().padding(16.dp),
            ) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("Point the camera at the QR code")
                    if (notASetupCode) {
                        // Nothing failed: text.default, said once (politely) when it appears.
                        Text(
                            sh.halite.vault.ScanNotice.SENTENCE,
                            color = Halite.colors.textDefault,
                            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                        )
                    }
                    error?.let { ErrorLine(it) }
                }
            }
        }
    }
}

/**
 * The frame guide (vault.md §4): a centred square, 70 % of the shorter side and at most 280 dp,
 * drawn as corner brackets (3 dp, radius.container corners) in text.default; outside it,
 * overlay.scrim at 55 %. Decorative: screen readers have the prompt card.
 */
@Composable
private fun ScanGuide(modifier: Modifier) {
    val scrim = Halite.colors.overlayScrim.copy(alpha = 0.55f)
    val line = Halite.colors.textDefault
    androidx.compose.foundation.Canvas(modifier.clearAndSetSemantics {}) {
        val side = minOf(size.minDimension * 0.7f, 280.dp.toPx())
        val left = (size.width - side) / 2
        val top = (size.height - side) / 2
        val radius = androidx.compose.ui.geometry.CornerRadius(sh.halite.ui.HaliteRadius.container.toPx())
        val hole = androidx.compose.ui.graphics.Path().apply {
            addRoundRect(androidx.compose.ui.geometry.RoundRect(left, top, left + side, top + side, radius))
        }
        clipPath(hole, androidx.compose.ui.graphics.ClipOp.Difference) { drawRect(scrim) }
        val stroke = 3.dp.toPx()
        val arm = side * 0.2f
        for ((x, y) in listOf(left to top, left + side - arm to top, left to top + side - arm, left + side - arm to top + side - arm)) {
            clipRect(x - stroke, y - stroke, x + arm + stroke, y + arm + stroke) {
                drawRoundRect(
                    line,
                    topLeft = androidx.compose.ui.geometry.Offset(left, top),
                    size = androidx.compose.ui.geometry.Size(side, side),
                    cornerRadius = radius,
                    style = androidx.compose.ui.graphics.drawscope.Stroke(stroke),
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EditScreen(vm: VaultHost, account: AccountInfo, onDone: () -> Unit) {
    val state by vm.model.state.collectAsState()
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current
    val hideCodes = LocalAppPrefs.current.hideCodes
    var issuer by remember { mutableStateOf(account.issuer) }
    var name by remember { mutableStateOf(account.account) }
    // DM26: optional; shown in its Unicode form, stored by the core in ASCII.
    var website by remember { mutableStateOf(account.websiteDisplay) }
    var websiteError by remember { mutableStateOf<String?>(null) }
    // The core's sentence for the names ("The account name can't be empty."), under Account.
    var nameError by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmLeave by remember { mutableStateOf(false) }
    var copiedAt by remember { mutableStateOf(0) }
    if (copiedAt > 0) {
        LaunchedEffect(copiedAt) {
            delay(COPIED_MS)
            copiedAt = 0
        }
    }
    // With Hide codes on, Show as on the rows (vault.md §5): 10 s, restarted by each Show, and
    // hidden again on leaving the screen (it isn't kept) or the app.
    var shownAt by remember { mutableStateOf(0) }
    if (shownAt > 0) {
        LaunchedEffect(shownAt) {
            delay(SHOW_CODE_MS)
            shownAt = 0
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { shownAt = 0 }
    LaunchedEffect(Unit) {
        while (true) {
            vm.model.tick()
            delay(1000)
        }
    }
    val code = state.codes[account.id.toLong()]
    // Pattern 12: leaving with changes asks first.
    // Read when Back comes, not from the last composition.
    val changed = { issuer != account.issuer || name != account.account || website.trim() != account.websiteDisplay }
    val leave = { if (changed()) confirmLeave = true else onDone() }
    BackHandler(onBack = leave)

    Scaffold(
        topBar = {
            TopAppBar(
                title = { ScreenTitle("Edit account") },
                navigationIcon = { IconButton(onClick = leave) { Icon(HaliteIcons.ArrowLeft, "Back") } },
            )
        },
        // Android: Save at the bottom (vault.md §5), the screen's one primary action.
        bottomBar = {
            Button(
                onClick = {
                    // The website first: if the core refuses it, nothing is saved yet.
                    if (website.trim() != account.websiteDisplay) {
                        websiteError = vm.model.setWebsite(account.id.toLong(), website)
                        if (websiteError != null) return@Button
                    }
                    nameError = vm.model.edit(account.id.toLong(), issuer.trim(), name.trim())
                    if (nameError == null) onDone()
                },
                modifier = Modifier.fillMaxWidth().navigationBarsPadding().imePadding().padding(16.dp),
            ) { Text("Save") }
        },
    ) { pad ->
        Column(
            Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // The code, large (code.display), with [Copy code]; with Hide codes on, hidden until
            // Show, and Copy code copies without showing it.
            val hidden = hideCodes && shownAt == 0
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (hidden) "••• •••" else code?.display ?: "",
                    style = MaterialTheme.typography.displaySmall.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"),
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.weight(1f).semantics {
                        contentDescription = if (hidden) "Code hidden" else "Code ${spelled(code?.digits ?: "")}"
                    },
                )
                if (hideCodes) {
                    // A full 48 dp target: the big code and Copy code leave it little room.
                    IconButton(onClick = { shownAt = if (hidden) shownAt + 1 else 0 }, modifier = Modifier.size(48.dp)) {
                        Icon(
                            if (hidden) HaliteIcons.Eye else HaliteIcons.EyeSlash,
                            contentDescription = if (hidden) "Show code for ${account.title}" else "Hide code for ${account.title}",
                        )
                    }
                }
                TextButton(onClick = {
                    if (code != null) {
                        copySensitive(context, code.digits)
                        haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) // haptic.selection (D18)
                        copiedAt += 1
                    }
                }) {
                    // Pattern 11: confirmed in place for 2 s.
                    Text(
                        if (copiedAt > 0) "Copied" else "Copy code",
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                    )
                }
            }
            OutlinedTextField(issuer, { issuer = it }, label = { Text("Service") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(
                value = name,
                onValueChange = { name = it; nameError = null },
                label = { Text("Account") },
                supportingText = nameError?.let { { FieldError(it) } },
                isError = nameError != null,
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            // vault.md §5: after Account; the core's sentence under the field when it can't be one.
            OutlinedTextField(
                value = website,
                onValueChange = { website = it; websiteError = null },
                label = { Text("Website") },
                supportingText = { websiteError?.let { FieldError(it) } ?: Text("Where you use these codes, for example github.com.") },
                isError = websiteError != null,
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, autoCorrectEnabled = false),
                modifier = Modifier.fillMaxWidth(),
            )
            SecondaryButton(onClick = { confirmDelete = true }, modifier = Modifier.fillMaxWidth()) { Text("Delete ${account.title}…") }
        }
    }
    if (confirmDelete) {
        DeleteAccountDialog(account, onDismiss = { confirmDelete = false }) {
            confirmDelete = false
            nameError = vm.model.remove(account.id.toLong())
            if (nameError == null) onDone()
        }
    }
    if (confirmLeave) {
        AlertDialog(
            onDismissRequest = { confirmLeave = false },
            title = { ScreenTitle("Leave without saving?") },
            text = { Text("Your changes to ${account.title} are lost.") },
            confirmButton = { TextButton(onClick = { confirmLeave = false; onDone() }) { Text("Leave") } },
            dismissButton = { TextButton(onClick = { confirmLeave = false }) { Text("Keep editing") } },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BackupScreen(vm: VaultHost, required: Boolean, onDone: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var pass by remember { mutableStateOf("") }
    var pass2 by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf(false) }
    var file by remember { mutableStateOf<ByteArray?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }
    val state by vm.model.state.collectAsState()
    val name = "halite-backup-${LocalDate.now()}.halb"

    // How the backup left (vault.md section 6, states): the screen says so, and [Done] leaves.
    var outcome by remember { mutableStateOf<sh.halite.vault.BackupOutcome?>(null) }
    var saveFailed by remember { mutableStateOf(false) }
    var explainBack by remember { mutableStateOf(false) }

    // Reminders are offered once, right after the first backup is saved, with a sentence before
    // the system prompt (DM9, vault.md section 9), over the outcome screen.
    var offerReminders by remember { mutableStateOf(false) }
    val askNotifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}

    fun finished(how: sh.halite.vault.BackupOutcome) {
        sh.halite.vault.BackupReminderWorker.dismiss(context)
        vm.model.backupDone()
        pass = ""
        pass2 = ""
        file?.fill(0)
        file = null
        outcome = how
        if (vm.model.shouldOfferReminders(granted = !sh.halite.vault.BackupReminderWorker.canAsk(context))) {
            offerReminders = true
        }
    }

    fun notNow() {
        offerReminders = false
        vm.model.remindersOffered()
    }

    // The first, required backup has no Cancel; Back says why instead (vault.md section 6).
    BackHandler(enabled = required && outcome == null) { explainBack = true }

    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        val bytes = file
        if (uri != null && bytes != null) {
            val written = runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(bytes) } != null }
            if (written.getOrDefault(false)) {
                finished(sh.halite.vault.BackupOutcome.Saved(displayName(context, uri) ?: name, state.accountCount))
            } else {
                // vault.md §6: never the system's text; the details go to the local log only.
                written.exceptionOrNull()?.let { android.util.Log.w("HaliteVault", "Saving the backup failed", it) }
                saveFailed = true
                error = sh.halite.vault.BackupSaveFailure.sentence(written.exceptionOrNull())
            }
        }
    }

    fun make(then: (ByteArray) -> Unit) {
        error = when {
            pass.length < MIN_PASSPHRASE -> "Use at least $MIN_PASSPHRASE characters (a few words work well)."
            pass != pass2 -> "The two passphrases don't match."
            else -> null
        }
        if (error != null) return
        working = true
        scope.launch {
            val made = vm.model.backup(pass.toByteArray())
            working = false
            made.onFailure { error = it.message }.onSuccess { file = it; then(it) }
        }
    }

    outcome?.let { done ->
        BackHandler(onBack = onDone)
        Scaffold(topBar = { TopAppBar(title = { ScreenTitle("Back up your accounts") }) }) { pad ->
            Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
                    Text(done.title, style = MaterialTheme.typography.titleMedium)
                    Text(done.detail)
                }
                // vault.md §6 (DM29): once saved, why the file matters.
                if (done is sh.halite.vault.BackupOutcome.Saved) {
                    WarningNote("Removing this phone's screen lock deletes the key to your accounts. This file and its passphrase are then the only way back.")
                }
                Button(onClick = onDone, modifier = Modifier.fillMaxWidth()) { Text("Done") }
            }
        }
        if (offerReminders) ReminderOffer(onTurnOn = {
            offerReminders = false
            vm.model.remindersOffered()
            askNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        }, onNotNow = ::notNow)
        return
    }

    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Back up your accounts") },
            navigationIcon = { if (!required) IconButton(onClick = onDone) { Icon(HaliteIcons.ArrowLeft, "Cancel") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            // vault.md section 6, step 1: the explanation, and the first time why it's needed now.
            Text("Saves an encrypted copy of your accounts. Keep it somewhere other than this phone.")
            if (required) {
                Text("This is needed once, now: if this phone's screen lock is removed, your accounts can only come back from a backup.")
            }
            // Step 2: a live count while it's short; a mismatch said as soon as the second is complete.
            PassphraseField(
                value = pass,
                onChange = { pass = it; saved = false },
                label = "Passphrase",
                supporting = if (pass.isNotEmpty() && pass.length < MIN_PASSPHRASE) "${pass.length} of $MIN_PASSPHRASE characters" else null,
            )
            val mismatch = pass2.length >= pass.length && pass2.isNotEmpty() && pass2 != pass
            PassphraseField(
                value = pass2,
                onChange = { pass2 = it; saved = false },
                label = "Passphrase again",
                supporting = if (mismatch) "The two passphrases don't match." else null,
                isError = mismatch,
            )
            // The acknowledgement (pattern 10, vault.md section 6 step 3): it turns the buttons on, and
            // a changed passphrase needs it again.
            Text("Halite Vault can't recover this passphrase. Keep it somewhere safe.")
            Row(
                Modifier.fillMaxWidth()
                    .toggleable(value = saved, role = Role.Checkbox, enabled = !working, onValueChange = { saved = it })
                    .padding(vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Checkbox(checked = saved, onCheckedChange = null)
                Spacer(Modifier.width(12.dp))
                Text("I've saved it")
            }
            error?.let { ErrorLine(it) }
            // Step 4: on once the passphrase is long enough, matches and is acknowledged.
            val ready = pass.length >= MIN_PASSPHRASE && pass == pass2 && saved && !working
            Button(enabled = ready, modifier = Modifier.fillMaxWidth(), onClick = { make { save.launch(name) } }) {
                Text(if (working) "Encrypting…" else if (saveFailed) "Try again" else "Save to a file")
            }
            SecondaryButton(enabled = ready, modifier = Modifier.fillMaxWidth(), onClick = {
                make { bytes ->
                    val out = runCatching {
                        context.cacheDir.resolve("share").apply { mkdirs() }.resolve(name).apply { writeBytes(bytes) }
                    }.getOrElse {
                        android.util.Log.w("HaliteVault", "Writing the backup to share failed", it)
                        saveFailed = true
                        // vault.md §6: the copy to share is the app's own; the general line, no named reason.
                        error = sh.halite.vault.BackupSaveFailure.GENERAL
                        return@make
                    }
                    val uri = FileProvider.getUriForFile(context, "${context.packageName}.share", out)
                    val send = Intent(Intent.ACTION_SEND).setType("application/octet-stream")
                        .putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    context.startActivity(Intent.createChooser(send, "Share the backup"))
                    finished(sh.halite.vault.BackupOutcome.Shared)
                }
            }) { Text("Share…") }
            if (required) {
                // Vault entries are deleted, and the button names the service (glossary, D11).
                val only = state.accounts.singleOrNull()
                TextButton(onClick = { confirmDelete = true }, enabled = !working, modifier = Modifier.fillMaxWidth()) {
                    Text(if (only != null) "Delete ${only.title} instead" else "Delete these ${state.accounts.size} accounts instead")
                }
            }
            Spacer(Modifier.height(8.dp))
        }
    }
    if (explainBack) {
        AlertDialog(
            onDismissRequest = { explainBack = false },
            text = { Text("Your first backup is needed before you go on.") },
            confirmButton = { TextButton(onClick = { explainBack = false }) { Text("Back up now") } },
        )
    }
    if (confirmDelete) {
        val only = state.accounts.singleOrNull()
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { ScreenTitle(if (only != null) "Delete ${only.title} (${only.account})?" else "Delete these ${state.accounts.size} accounts?") },
            text = {
                Text(
                    if (only != null) "You'll need the service's setup link or QR code again to add it back."
                    else "${sh.halite.vault.serviceList(state.accounts.map { it.title })}. " +
                        "You'll need each service's setup link or QR code again to add them back.",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    error = vm.model.deleteUnbackedUp()
                    if (error == null) onDone()
                }) { Text(if (only != null) "Delete ${only.title}" else "Delete ${state.accounts.size} accounts", color = Halite.colors.danger) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
}

/** The reminders offer (DM9, vault.md section 9): only [onTurnOn] opens the system prompt. */
@Composable
private fun ReminderOffer(onTurnOn: () -> Unit, onNotNow: () -> Unit) {
    AlertDialog(
        onDismissRequest = onNotNow,
        title = { ScreenTitle("Get a reminder when accounts aren't in your backup?") },
        text = { Text("Halite Vault reminds you at most once a month.") },
        confirmButton = { TextButton(onClick = onTurnOn) { Text("Turn on reminders") } },
        dismissButton = { TextButton(onClick = onNotNow) { Text("Not now") } },
    )
}

/**
 * Check backup file (vault.md §7a, DM29): opens a backup with its passphrase and says whether it
 * has every account on this phone. Nothing here changes. File, passphrase, errors and the
 * damaged-copy hint work as on Restore (§7).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CheckBackupScreen(vm: VaultHost, onBackup: () -> Unit, onDone: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var file by remember { mutableStateOf<ByteArray?>(null) }
    var chosen by remember { mutableStateOf<String?>(null) }
    var passphrase by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val hint = remember { sh.halite.vault.RestoreHint() }
    var showHint by remember { mutableStateOf(false) }
    var working by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<sh.halite.vault.Checked?>(null) }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            file = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            error = if (file == null) "That file couldn't be read. Try choosing it again." else null
            chosen = if (file == null) null else chosenFile(context, uri)
            hint.fileChosen()
            showHint = false
        }
    }
    BackHandler(onBack = onDone)
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Check backup file") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            result?.let { r ->
                Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
                    Text(r.title, style = MaterialTheme.typography.titleMedium)
                    Text(r.detail)
                }
                if (r.missing > 0) {
                    Button(onClick = onBackup, modifier = Modifier.fillMaxWidth()) { Text("Back up now") }
                    SecondaryButton(onClick = onDone, modifier = Modifier.fillMaxWidth()) { Text("Done") }
                } else {
                    Button(onClick = onDone, modifier = Modifier.fillMaxWidth()) { Text("Done") }
                }
                return@Column
            }
            Text("Choose a backup file, then enter its passphrase. Nothing on this phone changes.")
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                SecondaryButton(onClick = { pick.launch(arrayOf("*/*")) }, modifier = Modifier.fillMaxWidth()) {
                    Text(if (file == null) "Choose backup file" else "Choose another file")
                }
                chosen?.let {
                    Text(it, style = MaterialTheme.typography.bodyMedium, color = Halite.colors.textMuted, modifier = Modifier.padding(horizontal = 4.dp))
                }
            }
            PassphraseField(value = passphrase, onChange = { passphrase = it }, label = "Passphrase", supporting = null)
            error?.let { ErrorLine(it) }
            if (showHint) {
                Text(sh.halite.vault.RestoreHint.SENTENCE, style = MaterialTheme.typography.bodyMedium, color = Halite.colors.textMuted)
            }
            Button(
                enabled = file != null && passphrase.isNotEmpty() && !working,
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    working = true
                    error = null
                    showHint = false
                    scope.launch {
                        vm.model.checkBackup(file!!, passphrase.toByteArray())
                            .onSuccess { passphrase = ""; result = it }
                            .onFailure { error = it.message; showHint = hint.failed(it) }
                        working = false
                    }
                },
            ) { Text(if (working) "Checking…" else "Check") }
        }
    }
}

/**
 * A chosen backup file as the Restore screen names it: "halite-backup-2026-12-01.halb · 1 December
 * 2026", from what the picker says; the name alone when it gives no date.
 */
private fun chosenFile(context: android.content.Context, uri: android.net.Uri): String? = runCatching {
    val cols = arrayOf(android.provider.OpenableColumns.DISPLAY_NAME, android.provider.DocumentsContract.Document.COLUMN_LAST_MODIFIED)
    context.contentResolver.query(uri, cols, null, null, null)?.use { c ->
        if (!c.moveToFirst()) return@use null
        val name = c.getString(0) ?: return@use null
        val i = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_LAST_MODIFIED)
        val modified = if (i >= 0 && !c.isNull(i)) c.getLong(i) else 0L
        if (modified <= 0) name
        else "$name · ${longDate(modified)}"
    }
}.getOrNull()

/** The name the person gave the file in the system picker, if it says. */
private fun displayName(context: android.content.Context, uri: android.net.Uri): String? = runCatching {
    context.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    }
}.getOrNull()

/**
 * A row's names and code: side by side when the names fit on one line beside the code, else the
 * code under the names, at the start (vault.md §10: rows stack at large text). Placed relative to
 * the layout direction, so right-to-left mirrors it.
 */
@Composable
private fun NamesAndCode(names: @Composable () -> Unit, code: @Composable () -> Unit) {
    Layout(contents = listOf(names, code)) { (namesM, codeM), c ->
        val n = namesM.single()
        val gap = 16.dp.roundToPx()
        val codeP = codeM.single().measure(c.copy(minWidth = 0, minHeight = 0))
        val fits = n.maxIntrinsicWidth(androidx.compose.ui.unit.Constraints.Infinity) + gap + codeP.width <= c.maxWidth
        if (fits) {
            val namesP = n.measure(c.copy(minWidth = 0, minHeight = 0, maxWidth = c.maxWidth - gap - codeP.width))
            val h = maxOf(namesP.height, codeP.height)
            layout(c.maxWidth, h) {
                namesP.placeRelative(0, (h - namesP.height) / 2)
                codeP.placeRelative(c.maxWidth - codeP.width, (h - codeP.height) / 2)
            }
        } else {
            val namesP = n.measure(c.copy(minWidth = 0, minHeight = 0))
            val space = 4.dp.roundToPx()
            layout(c.maxWidth, namesP.height + space + codeP.height) {
                namesP.placeRelative(0, 0)
                codeP.placeRelative(0, namesP.height + space)
            }
        }
    }
}

/** A persistent warning in pattern 17's style: the `warning` glyph, then the sentence (DM29). */
@Composable
private fun WarningNote(text: String, modifier: Modifier = Modifier) {
    Row(modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(HaliteIcons.Warning, contentDescription = null, tint = Halite.colors.warning, modifier = Modifier.size(20.dp))
        Text(text, style = MaterialTheme.typography.bodyMedium)
    }
}

/** A date as Settings and Restore say it: "3 November 2026" (the phone's language and format). */
private fun longDate(ms: Long): String =
    java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.LONG)
        // In the app's language (English for now) with the phone's region, so a phone set to
        // Japanese doesn't put "2026年12月7日" inside an English sentence.
        .withLocale(java.util.Locale.Builder().setLanguage("en").setRegion(java.util.Locale.getDefault().country).build())
        .format(java.time.Instant.ofEpochMilli(ms).atZone(java.time.ZoneId.systemDefault()).toLocalDate())

/** How long Show code shows a hidden code (vault.md §3). */
private const val SHOW_CODE_MS = 10_000L

/** How long a row says "Copied" (pattern 11). */
private const val COPIED_MS = 2_000L

/** The shortest backup passphrase. */
private const val MIN_PASSPHRASE = 12

/** A passphrase field with show/hide (vault.md section 6, components.md: secret field). */
@Composable
private fun PassphraseField(value: String, onChange: (String) -> Unit, label: String, supporting: String?, isError: Boolean = false) {
    var shown by remember { mutableStateOf(false) }
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        label = { Text(label) },
        singleLine = true,
        isError = isError,
        supportingText = supporting?.let { { if (isError) FieldError(it) else Text(it) } },
        visualTransformation = if (shown) VisualTransformation.None else PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
        trailingIcon = {
            IconButton(onClick = { shown = !shown }) {
                Icon(
                    if (shown) HaliteIcons.EyeSlash else HaliteIcons.Eye,
                    contentDescription = if (shown) "Hide $label" else "Show $label",
                )
            }
        },
        modifier = Modifier.fillMaxWidth(),
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SettingsScreen(vm: VaultHost, onBackup: () -> Unit, onRestore: () -> Unit, onCheck: () -> Unit, onLicences: () -> Unit, onDone: () -> Unit) {
    val state by vm.model.state.collectAsState()
    var confirmDeleteAll by remember { mutableStateOf(false) }
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Settings") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        val prefs = LocalAppPrefs.current
        Column(Modifier.padding(pad).verticalScroll(rememberScrollState())) {
            Box(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                Choice("Appearance", Appearance.entries, prefs.appearance, { it.label }) { prefs.changeAppearance(it) }
            }
            ListItem(
                headlineContent = { Text("Hide codes") },
                supportingContent = { Text("Shows codes only when you ask. Useful when others can see your screen.") },
                // The whole row is the switch: one target, read as one control.
                trailingContent = { Switch(checked = prefs.hideCodes, onCheckedChange = null) },
                modifier = Modifier.toggleable(value = prefs.hideCodes, role = Role.Switch) { prefs.changeHideCodes(it) },
            )
            var reminders by remember { mutableStateOf(vm.model.remindersEnabled) }
            val context = LocalContext.current
            var notificationsOn by remember { mutableStateOf(sh.halite.vault.BackupReminderWorker.allowed(context)) }
            LifecycleResumeEffect(Unit) {
                notificationsOn = sh.halite.vault.BackupReminderWorker.allowed(context)
                onPauseOrDispose {}
            }
            ListItem(
                headlineContent = { Text("Backup reminders") },
                supportingContent = {
                    if (reminders && !notificationsOn) {
                        Column {
                            Text("Notifications are off for Halite Vault.")
                            TextButton(onClick = {
                                context.startActivity(
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName),
                                )
                            }) { Text("Open settings") }
                        }
                    } else {
                        Text("At most once a month, when changes aren't in your backup.")
                    }
                },
                trailingContent = {
                    Switch(
                        checked = reminders,
                        onCheckedChange = { reminders = it; vm.model.setRemindersEnabled(it) },
                        modifier = Modifier.semantics { contentDescription = "Backup reminders" },
                    )
                },
            )
            // vault.md §8: the whole row backs up; when, and what isn't in it yet.
            val last = vm.model.lastBackupAt
            ListItem(
                headlineContent = { Text("Back up now") },
                supportingContent = {
                    if (last == null) {
                        Text("No backup yet")
                    } else {
                        Column {
                            Text("Last backup: ${longDate(last)}")
                            if (state.backupNeed == BackupNeed.STALE) Text(sh.halite.vault.backupGap(state.notBackedUp))
                        }
                    }
                },
                modifier = Modifier.clickable(role = Role.Button, onClick = onBackup),
            )
            ListItem(
                headlineContent = { Text("Restore from backup file") },
                supportingContent = { Text("Adds the accounts from a backup file.") },
                modifier = Modifier.clickable(role = Role.Button, onClick = onRestore),
            )
            // vault.md §8 (DM29): always there, under the backup rows.
            WarningNote(
                "Removing this phone's screen lock deletes the key to your accounts. Before you remove it, check that your backup file is up to date and that you know its passphrase.",
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            )
            // vault.md §7a (DM29): so checking the backup is something people can do.
            ListItem(
                headlineContent = { Text("Check backup file") },
                supportingContent = { Text("Opens a backup with its passphrase, without changing anything here.") },
                modifier = Modifier.clickable(role = Role.Button, onClick = onCheck),
            )
            // Fixed for the suite (D31): information, not a control.
            ListItem(
                headlineContent = { Text("Auto-lock") },
                supportingContent = { Text("Locks after 1 minute away.") },
                // One stop for screen readers, like the rows that are actions.
                modifier = Modifier.semantics(mergeDescendants = true) {},
            )
            // About: the version, then the licences.
            Text(
                "About",
                style = MaterialTheme.typography.titleSmall, // title.group
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 4.dp).semantics { heading() },
            )
            // A long-press copies both lines for a bug report; no tap action (vault.md §8). "Copied"
            // takes the core line's place for 2 s, which keeps its space (pattern 11).
            val haptics = LocalHapticFeedback.current
            var versionCopied by remember { mutableIntStateOf(0) }
            val copyVersion = {
                sh.halite.vault.copyPlain(context, "Version", sh.halite.vault.About.copied())
                haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) // haptic.selection (D18)
                versionCopied++
            }
            if (versionCopied > 0) {
                LaunchedEffect(versionCopied) {
                    delay(COPIED_MS)
                    versionCopied = 0
                }
                // TalkBack hears "Copied" once per copy.
                key(versionCopied) {
                    Box(Modifier.size(1.dp).semantics { liveRegion = LiveRegionMode.Polite; contentDescription = "Copied" })
                }
            }
            ListItem(
                headlineContent = { Text(sh.halite.vault.About.version()) },
                supportingContent = {
                    Box {
                        Text(sh.halite.vault.About.core(), modifier = Modifier.alpha(if (versionCopied > 0) 0f else 1f))
                        if (versionCopied > 0) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(HaliteIcons.CheckCircle, contentDescription = null, modifier = Modifier.size(16.dp), tint = Halite.colors.textDefault)
                                Spacer(Modifier.width(4.dp))
                                Text("Copied", color = Halite.colors.textDefault)
                            }
                        }
                    }
                },
                modifier = Modifier
                    .pointerInput(Unit) { detectTapGestures(onLongPress = { copyVersion() }) }
                    .semantics(mergeDescendants = true) {
                        onLongClick("Copy") { copyVersion(); true }
                    },
            )
            ListItem(
                headlineContent = { Text("Licences") },
                supportingContent = { Text("The open-source software in Halite Vault.") },
                modifier = Modifier.clickable(role = Role.Button, onClick = onLicences),
            )
            HorizontalDivider()
            ListItem(
                headlineContent = { Text("Delete all accounts and start over…", color = Halite.colors.danger) },
                modifier = Modifier.clickable(role = Role.Button) { confirmDeleteAll = true },
            )
        }
    }
    if (confirmDeleteAll) {
        DeleteAllDialog(count = state.accountCount, only = state.accounts.singleOrNull(), onDismiss = { confirmDeleteAll = false }) {
            confirmDeleteAll = false
            vm.launch { startOver() }
        }
    }
}

/**
 * The app's open-source notices, read from its assets off the main thread: null while reading,
 * a failure if they can't be read (the screen then says so, without a reason: vault.md §8).
 */
@Composable
private fun rememberNotices(): Result<Notices>? {
    val context = LocalContext.current
    val notices by produceState<Result<Notices>?>(null) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { HaliteLicences.load(context) }
                .onFailure { android.util.Log.w("HaliteVault", "Reading the licences failed", it) }
        }
    }
    return notices
}

/** vault.md §8: the list or a text can't be read. */
@Composable
private fun LicencesNotShown(pad: PaddingValues) {
    Text(
        "The licences couldn't be shown.",
        modifier = Modifier.padding(pad).padding(16.dp),
        color = Halite.colors.textMuted,
    )
}

/** Settings → About → Licences (vault.md): grouped by kind, each row "name · licence". */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LicencesScreen(onOpen: (sh.halite.ui.licences.NoticeGroup) -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val notices = rememberNotices()
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle("Licences") },
            navigationIcon = { IconButton(onClick = onBack) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        notices?.onSuccess { LicencesList(it, onOpen, contentPadding = pad) }?.onFailure { LicencesNotShown(pad) }
    }
}

/** One licence row's packages and texts. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LicenceScreen(name: String, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val notices = rememberNotices()
    val loaded = notices?.getOrNull()
    val group = loaded?.sections?.flatMap { it.groups }?.firstOrNull { it.name == name }
    Scaffold(topBar = {
        TopAppBar(
            title = { ScreenTitle(name) },
            navigationIcon = { IconButton(onClick = onBack) { Icon(HaliteIcons.ArrowLeft, "Back") } },
        )
    }) { pad ->
        when {
            loaded != null && group != null -> LicenceText(group, loaded, contentPadding = pad)
            notices != null -> LicencesNotShown(pad)
        }
    }
}

/** One of More options' settings: its label, then a segmented choice (single selection). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun <T> Choice(label: String, values: List<T>, selected: T, name: (T) -> String, onSelect: (T) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(label, style = MaterialTheme.typography.labelLarge)
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().semantics { contentDescription = label }) {
            values.forEachIndexed { i, v ->
                SegmentedButton(
                    selected = v == selected,
                    onClick = { onSelect(v) },
                    shape = SegmentedButtonDefaults.itemShape(i, values.size),
                ) { Text(name(v)) }
            }
        }
    }
}
