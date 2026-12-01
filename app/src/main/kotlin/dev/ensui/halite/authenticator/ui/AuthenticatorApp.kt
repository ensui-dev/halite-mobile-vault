package dev.ensui.halite.authenticator.ui

import android.content.Intent
import android.content.pm.PackageManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import dev.ensui.halite.authenticator.AppViewModel
import dev.ensui.halite.authenticator.Phase
import dev.ensui.halite.authenticator.copySensitive
import dev.ensui.halite.authenticator.pasteText
import dev.ensui.halite.core.AccountInfo
import dev.ensui.halite.core.BackupNeed
import java.time.LocalDate
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Screens inside the unlocked vault. */
private enum class Route { CODES, ADD, SCAN, EDIT, BACKUP, SETTINGS }

/** A placeholder theme until the suite's design tokens are agreed (halite-ui-android). */
@Composable
private fun HaliteTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme(), content = content)
}

@Composable
fun AuthenticatorApp(vm: AppViewModel) {
    val state by vm.model.state.collectAsState()
    HaliteTheme {
        when (state.phase) {
            Phase.SETUP -> SetupScreen(state.busy, state.status, onCreate = { vm.launch { setup() } }, vm)
            Phase.LOCKED -> LockedScreen(state.busy, state.status) { vm.launch { unlock() } }
            Phase.KEY_LOST -> KeyLostScreen(state.status, vm)
            Phase.UNLOCKED -> Unlocked(vm)
        }
    }
}

@Composable
private fun Centred(content: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) { content() }
}

@Composable
private fun SetupScreen(busy: Boolean, status: String?, onCreate: () -> Unit, vm: AppViewModel) {
    var restoring by rememberSaveable { mutableStateOf(false) }
    if (restoring) return RestoreScreen(vm) { restoring = false }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                Text("Your codes, protected", style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
                Text(
                    "Halite Authenticator keeps your two-factor codes in an encrypted vault on this phone. Opening it needs your fingerprint, face or screen-lock PIN.",
                    textAlign = TextAlign.Center,
                )
                Button(onClick = onCreate, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                    Text(if (busy) "Waiting for confirmation…" else "Create my vault")
                }
                OutlinedButton(onClick = { restoring = true }, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                    Text("Restore a backup")
                }
                status?.let { Text(it, color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center) }
            }
        }
    }
}

@Composable
private fun LockedScreen(busy: Boolean, status: String?, onUnlock: () -> Unit) {
    LaunchedEffect(Unit) { onUnlock() }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                Icon(Icons.Filled.Lock, contentDescription = null)
                Text("Halite Authenticator is locked", style = MaterialTheme.typography.headlineSmall)
                Text("Unlock with your fingerprint, face or screen-lock PIN.", textAlign = TextAlign.Center)
                Button(onClick = onUnlock, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text("Unlock") }
                status?.let { Text(it, color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center) }
            }
        }
    }
}

@Composable
private fun KeyLostScreen(status: String?, vm: AppViewModel) {
    var restoring by rememberSaveable { mutableStateOf(false) }
    var confirmStartOver by remember { mutableStateOf(false) }
    if (restoring) return RestoreScreen(vm) { restoring = false }
    Scaffold { pad ->
        Column(Modifier.padding(pad)) {
            Centred {
                Text("Your vault can't be opened", style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
                Text(status ?: "The vault key no longer works.", textAlign = TextAlign.Center)
                Text("Restore your backup to get your accounts back.", textAlign = TextAlign.Center)
                Button(onClick = { restoring = true }, modifier = Modifier.fillMaxWidth()) { Text("Restore a backup") }
                OutlinedButton(onClick = { confirmStartOver = true }, modifier = Modifier.fillMaxWidth()) { Text("Start over") }
            }
        }
    }
    if (confirmStartOver) {
        AlertDialog(
            onDismissRequest = { confirmStartOver = false },
            title = { Text("Start over?") },
            text = { Text("Your accounts in this vault are deleted. Only a backup can bring them back.") },
            confirmButton = { TextButton(onClick = { confirmStartOver = false; vm.launch { startOver() } }) { Text("Delete and start over") } },
            dismissButton = { TextButton(onClick = { confirmStartOver = false }) { Text("Cancel") } },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RestoreScreen(vm: AppViewModel, onCancel: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var file by remember { mutableStateOf<ByteArray?>(null) }
    var passphrase by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf(false) }
    val state by vm.model.state.collectAsState()
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            file = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            error = if (file == null) "That file couldn't be read." else null
        }
    }
    BackHandler(onBack = onCancel)
    Scaffold(topBar = {
        TopAppBar(
            title = { Text("Restore a backup") },
            navigationIcon = { IconButton(onClick = onCancel) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Choose your backup file, then type its passphrase.")
            OutlinedButton(onClick = { pick.launch(arrayOf("*/*")) }, modifier = Modifier.fillMaxWidth()) {
                Text(if (file == null) "Choose backup file" else "Backup file chosen")
            }
            OutlinedTextField(
                value = passphrase,
                onValueChange = { passphrase = it },
                label = { Text("Backup passphrase") },
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            (error ?: state.status)?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Button(
                enabled = file != null && passphrase.isNotEmpty() && !working && !state.busy,
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    working = true
                    scope.launch {
                        val read = vm.model.readBackup(file!!, passphrase.toByteArray())
                        working = false
                        read.onFailure { error = it.message }
                        read.onSuccess {
                            passphrase = ""
                            vm.model.restore()
                        }
                    }
                },
            ) { Text(if (working || state.busy) "Restoring…" else "Restore") }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Unlocked(vm: AppViewModel) {
    val state by vm.model.state.collectAsState()
    var route by rememberSaveable { mutableStateOf(Route.CODES) }
    var editing by remember { mutableStateOf<AccountInfo?>(null) }
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    // The first account: a backup is required now (D30), no way around it.
    if (state.backupNeed == BackupNeed.FIRST && route != Route.BACKUP) route = Route.BACKUP
    BackHandler(enabled = route != Route.CODES && state.backupNeed != BackupNeed.FIRST) { route = Route.CODES }

    when (route) {
        Route.ADD -> return AddScreen(vm, onScan = { route = Route.SCAN }, onDone = { route = Route.CODES })
        Route.SCAN -> return ScanScreen(vm, onDone = { route = Route.CODES })
        Route.EDIT -> return EditScreen(vm, editing!!, onDone = { route = Route.CODES })
        Route.BACKUP -> return BackupScreen(vm, required = state.backupNeed == BackupNeed.FIRST, onDone = { route = Route.CODES })
        Route.SETTINGS -> return SettingsScreen(vm, onBackup = { route = Route.BACKUP }, onDone = { route = Route.CODES })
        Route.CODES -> {}
    }

    var hideCodes by rememberSaveable { mutableStateOf(false) }
    var revealed by remember { mutableStateOf<Long?>(null) }
    var editMode by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        while (true) {
            vm.model.tick()
            delay(1000)
        }
    }
    val secondsLeft = state.codes.values.firstOrNull()?.secondsLeft?.toInt() ?: 30

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Codes") },
                actions = {
                    if (state.accountCount > 0) TextButton(onClick = { editMode = !editMode }) { Text(if (editMode) "Done" else "Edit") }
                    IconButton(onClick = { vm.model.lock() }) { Icon(Icons.Filled.Lock, "Lock") }
                    IconButton(onClick = { route = Route.SETTINGS }) { Icon(Icons.Filled.Settings, "Settings") }
                },
            )
        },
        floatingActionButton = {
            FloatingActionButton(onClick = { route = Route.ADD }) { Icon(Icons.Filled.Add, "Add an account") }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { pad ->
        Column(Modifier.padding(pad)) {
            LinearProgressIndicator(
                progress = { secondsLeft / 30f },
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Codes change in $secondsLeft seconds" },
                color = if (secondsLeft <= 5) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary,
            )
            if (state.backupNeed == BackupNeed.STALE) {
                ListItem(
                    headlineContent = { Text("Some accounts aren't in your backup yet.") },
                    trailingContent = { TextButton(onClick = { route = Route.BACKUP }) { Text("Back up") } },
                )
            }
            if (state.accountCount == 0) {
                Centred {
                    Text("No accounts yet", style = MaterialTheme.typography.titleLarge)
                    Text("When a service offers two-factor sign-in, add its setup link or QR code here.", textAlign = TextAlign.Center)
                    Button(onClick = { route = Route.ADD }) { Text("Add an account") }
                }
                return@Column
            }
            OutlinedTextField(
                value = state.query,
                onValueChange = { vm.model.search(it) },
                label = { Text("Search accounts") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
            )
            LazyColumn {
                items(state.accounts, key = { it.id.toLong() }) { account ->
                    val code = state.codes[account.id.toLong()]
                    val hidden = hideCodes && revealed != account.id.toLong()
                    val shown = when {
                        editMode -> "Edit"
                        hidden -> "••• •••"
                        else -> code?.display ?: ""
                    }
                    ListItem(
                        modifier = Modifier
                            .semantics(mergeDescendants = true) {
                                contentDescription = if (editMode) "Edit ${account.title}, ${account.account}"
                                else "${account.title}, ${account.account}, code ${if (hidden) "hidden" else code?.display}"
                            }
                            .clickable {
                                when {
                                    editMode -> { editing = account; route = Route.EDIT }
                                    hidden -> revealed = account.id.toLong()
                                    code != null -> {
                                        copySensitive(context, code.digits)
                                        scope.launch { snackbar.showSnackbar("Code copied") }
                                    }
                                }
                            },
                        headlineContent = { Text(account.title) },
                        supportingContent = { Text(account.account) },
                        trailingContent = {
                            Text(shown, fontFamily = FontFamily.Monospace, fontSize = 26.sp,
                                color = if (secondsLeft <= 5) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary)
                        },
                    )
                    HorizontalDivider()
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AddScreen(vm: AppViewModel, onScan: () -> Unit, onDone: () -> Unit) {
    val context = LocalContext.current
    var link by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val hasCamera = remember { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) }
    Scaffold(topBar = {
        TopAppBar(
            title = { Text("Add an account") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (hasCamera) Button(onClick = onScan, modifier = Modifier.fillMaxWidth()) { Text("Scan a QR code") }
            Text("Or paste the setup link (it starts with otpauth://) that the service shows next to its QR code.")
            OutlinedTextField(
                value = link,
                onValueChange = { link = it; error = null },
                label = { Text("Setup link") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedButton(onClick = { pasteText(context)?.let { link = it.trim() } }, modifier = Modifier.fillMaxWidth()) { Text("Paste") }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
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
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ScanScreen(vm: AppViewModel, onDone: () -> Unit) {
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onDone)
    Scaffold(topBar = {
        TopAppBar(
            title = { Text("Scan a QR code") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Cancel") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad)) {
            Text("Point the camera at the setup QR code.", modifier = Modifier.padding(16.dp))
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(horizontal = 16.dp)) }
            QrScanner(
                modifier = Modifier.fillMaxSize(),
                onDenied = { error = "Halite Authenticator needs the camera to scan. You can allow it in Settings, or paste the setup link instead." },
                onFrame = { luma, w, h, stride ->
                    val result = vm.model.addFromFrame(luma, w, h, stride)
                    result.onFailure { e -> error = e.message }
                    val found = result.getOrDefault(false)
                    if (found) android.os.Handler(android.os.Looper.getMainLooper()).post(onDone)
                    found || result.isFailure
                },
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EditScreen(vm: AppViewModel, account: AccountInfo, onDone: () -> Unit) {
    var issuer by remember { mutableStateOf(account.issuer) }
    var name by remember { mutableStateOf(account.account) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    Scaffold(topBar = {
        TopAppBar(
            title = { Text("Edit account") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Cancel") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedTextField(issuer, { issuer = it }, label = { Text("Service") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(name, { name = it }, label = { Text("Account") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Button(onClick = {
                error = vm.model.edit(account.id.toLong(), issuer.trim(), name.trim())
                if (error == null) onDone()
            }, modifier = Modifier.fillMaxWidth()) { Text("Save") }
            OutlinedButton(onClick = { confirmDelete = true }, modifier = Modifier.fillMaxWidth()) { Text("Delete account") }
        }
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete ${account.title}?") },
            text = { Text("Make sure you can still sign in to it another way: its codes are gone for good.") },
            confirmButton = { TextButton(onClick = { confirmDelete = false; error = vm.model.remove(account.id.toLong()); if (error == null) onDone() }) { Text("Delete") } },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BackupScreen(vm: AppViewModel, required: Boolean, onDone: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var pass by remember { mutableStateOf("") }
    var pass2 by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf(false) }
    var file by remember { mutableStateOf<ByteArray?>(null) }
    val name = "halite-backup-${LocalDate.now()}.halb"

    fun finished() {
        vm.model.backupDone()
        pass = ""
        pass2 = ""
        file?.fill(0)
        file = null
        onDone()
    }

    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        val bytes = file
        if (uri != null && bytes != null) {
            val ok = runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(bytes) } != null }.getOrDefault(false)
            if (ok) finished() else error = "The backup couldn't be saved there."
        }
    }

    fun make(then: (ByteArray) -> Unit) {
        error = when {
            pass.length < 12 -> "Use at least 12 characters (a few words work well)."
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

    Scaffold(topBar = {
        TopAppBar(
            title = { Text("Back up your accounts") },
            navigationIcon = { if (!required) IconButton(onClick = onDone) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Cancel") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (required) {
                Text("Before you go on, save a backup. If fingerprints or faces are added to this phone, or its screen lock is removed, the vault can only come back from a backup.")
            }
            Text("Choose a passphrase (12 characters or more; a few words work well). You'll need it to restore: it can't be recovered.")
            OutlinedTextField(pass, { pass = it }, label = { Text("Backup passphrase") }, singleLine = true,
                visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                modifier = Modifier.fillMaxWidth())
            OutlinedTextField(pass2, { pass2 = it }, label = { Text("Backup passphrase again") }, singleLine = true,
                visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                modifier = Modifier.fillMaxWidth())
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Button(enabled = pass.isNotEmpty() && !working, modifier = Modifier.fillMaxWidth(), onClick = { make { save.launch(name) } }) {
                Text(if (working) "Encrypting…" else "Save to a file")
            }
            OutlinedButton(enabled = pass.isNotEmpty() && !working, modifier = Modifier.fillMaxWidth(), onClick = {
                make { bytes ->
                    val dir = context.cacheDir.resolve("share").apply { mkdirs() }
                    val out = dir.resolve(name).apply { writeBytes(bytes) }
                    val uri = FileProvider.getUriForFile(context, "${context.packageName}.share", out)
                    val send = Intent(Intent.ACTION_SEND).setType("application/octet-stream")
                        .putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    context.startActivity(Intent.createChooser(send, "Share the backup"))
                    finished()
                }
            }) { Text("Share…") }
            Spacer(Modifier.height(8.dp))
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SettingsScreen(vm: AppViewModel, onBackup: () -> Unit, onDone: () -> Unit) {
    val state by vm.model.state.collectAsState()
    Scaffold(topBar = {
        TopAppBar(
            title = { Text("Settings") },
            navigationIcon = { IconButton(onClick = onDone) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } },
        )
    }) { pad ->
        Column(Modifier.padding(pad)) {
            ListItem(
                headlineContent = { Text("Backup") },
                supportingContent = {
                    Text(if (state.backupNeed == BackupNeed.STALE) "Some accounts aren't in your backup yet." else "An encrypted copy of your accounts, protected by a passphrase.")
                },
                trailingContent = { TextButton(onClick = onBackup) { Text("Back up now") } },
            )
            ListItem(headlineContent = { Text("Halite Authenticator ${dev.ensui.halite.authenticator.BuildConfig.VERSION_NAME}") })
        }
    }
}
