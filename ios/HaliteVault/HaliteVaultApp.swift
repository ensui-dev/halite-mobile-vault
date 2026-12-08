import HaliteUI
import SwiftUI
import VaultModel

/// Halite Vault for iOS: two-factor codes, encrypted on this iPhone (vault.md). SwiftUI on the
/// shared Rust core (HaliteCore) and the suite's design (HaliteUI).
@main
struct HaliteVaultApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.forApp()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = Appearance.system

    init() {
        // A backup copy left by a share sheet the app was killed under (BackupView.share).
        ShareFolder.sweep()
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .haliteTheme(.vault, dark: appearance.dark)
                .preferredColorScheme(appearance.dark.map { $0 ? .dark : .light })
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.onBackground()
            case .active:
                model.onForeground()
                model.passcodeCheck()
            default: break
            }
        }
    }
}

extension AppModel {
    /// The vault in the App Group, behind the Secure Enclave key; in a Debug build run by the App
    /// Store screenshot test, the throwaway demo vault instead (DemoVault).
    @MainActor static func forApp() -> AppModel {
        #if DEBUG
        if let demo = DemoVault.model() { return demo }
        #endif
        return AppModel(
            store: CoreStore(dir: VaultFolder.location().path),
            guard: SecureEnclaveKeyGuard(),
            reminders: DefaultsReminderStore(),
            autoFill: SystemAutoFillIdentities(),
            flags: GroupFlags())
    }
}

/// The screen for the vault's phase, under the privacy cover while the app isn't active.
struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    /// AutoFill's state at the last look (nil: not looked yet).
    @State private var autoFillWasOn: Bool?

    var body: some View {
        Group {
            switch model.phase {
            case .setup where model.needsPasscode, .keyLost where model.needsPasscode: PasscodeNeededView()
            case .setup: WelcomeView(model: model)
            case .locked: LockedView(model: model)
            case .keyLost: KeyLostView(model: model)
            case .unlocked: AccountsView(model: model)
            }
        }
        // Pattern 10: the app switcher's snapshot, Notification Centre and Control Centre see
        // the cover, never the codes or a shown passphrase. The Locked screen has nothing to
        // hide and stays visible behind the system's unlock prompt (which makes the app inactive).
        .overlay { if scenePhase != .active && model.phase != .locked { PrivacyCover() } }
        // A quick action with no vault to open (not set up, or the key lost) just opens the app
        // here; it isn't kept for later.
        .task(id: QuickActions.shared.pending) {
            if model.phase == .setup || model.phase == .keyLost { _ = QuickActions.shared.take() }
        }
        // The backup reminder follows the model's plan (DM9).
        .task(id: model.reminderPlan) { await ReminderNotifications.schedule(model.reminderPlan) }
        .task(id: scenePhase) {
            if scenePhase == .active {
                await ReminderNotifications.collectShown(into: model)
                // AutoFill turned on in the system's settings meanwhile: the websites go to its
                // list now, not at the next unlock.
                let on = await SystemAutoFillIdentities.enabled()
                if on && autoFillWasOn == false { model.autoFillTurnedOn() }
                autoFillWasOn = on
            }
        }
    }
}

/// Halite Vault's mark (the app icon's art, light or dark with the appearance) on its rounded tile:
/// at the top of every pattern-17 state and alone on the privacy cover. Decorative: the title next
/// to it names the app.
struct AppMark: View {
    let size: CGFloat

    var body: some View {
        Image("AppMark")
            .resizable()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size / 4, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// What shows over Halite Vault while it isn't the active app: the mark (components.md, 64 pt), no
/// content.
struct PrivacyCover: View {
    @Environment(\.haliteColors) private var colors

    var body: some View {
        ZStack {
            colors.surfacePage
            AppMark(size: 64)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        // Only visual: it's there for the app switcher's snapshot and the system's overlays.
        // Right after the unlock prompt the app is still inactive for a moment, and a tap then
        // must reach the screen, not the cover. (No transition: it goes as soon as the app is active.)
        .allowsHitTesting(false)
    }
}

/// The first screen (vault.md §1, iOS wording, D11): what the app does and how it opens.
struct WelcomeView: View {
    let model: AppModel
    @Environment(\.haliteColors) private var colors
    @State private var restoring = false

    var body: some View {
        CenteredMessage(title: "Your codes, on this iPhone",
                        text: "Halite Vault keeps your two-factor codes in an encrypted vault on this iPhone. Opening it needs Face ID, Touch ID or your passcode.",
                        detail: "After your first account, you'll save an encrypted backup. It's the only way back if you remove this iPhone's passcode.",
                        status: model.status) {
            // After a key setup failure, the same action as [Try again] (§1).
            Button { Task { await model.setup() } } label: {
                Text(model.status == KeySetup.failed ? "Try again" : "Get started").frame(maxWidth: .infinity)
            }
                .buttonStyle(.halite(.primary))
                .disabled(model.busy)
            Button { if model.passcodeReady() { restoring = true } } label: { Text("Restore from backup file").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.secondary))
                .disabled(model.busy)
        }
        .sheet(isPresented: $restoring) { RestoreView(model: model, merging: false) { restoring = false } }
    }
}

/// No passcode (vault.md §1, pattern 17): shown once [Get started] or [Restore from backup file]
/// finds none; it leaves by itself when the person comes back with one set.
struct PasscodeNeededView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        CenteredMessage(title: "Set a passcode to use Halite Vault",
                        text: "Halite Vault keeps your codes behind your iPhone's passcode.",
                        detail: nil, status: nil) {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: { Text("Open settings").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.primary))
        }
    }
}

/// Locked: one button to the system prompt (which also opens by itself on arrival).
struct LockedView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Pattern 17: the iOS sentence for this iPhone, and after auto-lock the line under it.
        CenteredMessage(title: "Halite Vault is locked",
                        text: Biometry.current.unlockSentence,
                        detail: model.lockedAfterAway ? "Locked after 1 minute away." : nil,
                        status: model.status) {
            // The system prompt is up while busy (vault.md §1).
            Button { Task { await model.unlock() } } label: {
                Text(model.busy ? "Waiting for you to confirm…" : "Unlock").frame(maxWidth: .infinity)
            }
                .buttonStyle(.halite(.primary))
                .disabled(model.busy)
        }
        // Pattern 17: prompts by itself once per return, and only once the app is active (asked
        // earlier, the system refuses with "not interactive"). Right after becoming active it can
        // still refuse; then a few short retries, silently.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(400)) }
                guard !Task.isCancelled, scenePhase == .active else { return }
                guard await model.autoUnlock() else { return }
            }
        }
    }
}

/// A status line read out once, politely (a low-priority announcement).
@MainActor func announceOnce(_ text: String) {
    var said = AttributedString(text)
    said.accessibilitySpeechAnnouncementPriority = .low
    AccessibilityNotification.Announcement(said).post()
}

/// The key stopped working (D30): the accounts come back from the backup file.
struct KeyLostView: View {
    let model: AppModel
    @State private var confirmingStartOver = false
    @State private var restoring = false

    var body: some View {
        CenteredMessage(title: "Halite Vault can't open your accounts",
                        text: "This iPhone's passcode was removed, so the key that opens your accounts was deleted. Set a passcode, then restore them from your backup file.",
                        detail: nil, status: nil) {
            Button { if model.passcodeReady() { restoring = true } } label: { Text("Restore from backup file").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.primary))
            Button { confirmingStartOver = true } label: { Text("Delete all accounts and start over…").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.secondary))
        }
        .sheet(isPresented: $restoring) { RestoreView(model: model, merging: false) { restoring = false } }
        .deleteAllAlert(isPresented: $confirmingStartOver, count: nil, model: model)
    }
}

/// An icon, a title, a sentence, a status line and the screen's buttons, centred.
struct CenteredMessage<Buttons: View>: View {
    let title: String
    let text: String?
    let detail: String?
    let status: String?
    @ViewBuilder let buttons: () -> Buttons
    @Environment(\.haliteColors) private var colors
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            // Pattern 17: 64 pt, shrinking first to 48 pt at accessibility text sizes.
            AppMark(size: dynamicTypeSize.isAccessibilitySize ? 48 : 64)
            Text(title).font(HaliteType.titlePage).accessibilityAddTraits(.isHeader)
            if let text {
                Text(text).font(HaliteType.body).multilineTextAlignment(.center).foregroundStyle(colors.textMuted)
            }
            if let detail {
                Text(detail).font(HaliteType.detail).multilineTextAlignment(.center).foregroundStyle(colors.textMuted)
            }
            if let status {
                // Pattern 4: danger with the error glyph, never colour alone; announced once.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    HaliteIconView(.xDiamondFill, size: 20).accessibilityHidden(true)
                    Text(status).font(HaliteType.body).multilineTextAlignment(.center)
                }
                .foregroundStyle(colors.danger)
                .onAppear { announceOnce(status) }
                .onChange(of: status) { _, s in announceOnce(s) }
            }
            Spacer()
            buttons()
        }
        .padding(24)
    }
}
