import HaliteUI
import SwiftUI
import VaultModel

/// Halite Vault for iOS: two-factor codes, encrypted on this iPhone (vault.md). SwiftUI on the
/// shared Rust core (HaliteCore) and the suite's design (HaliteUI).
@main
struct HaliteVaultApp: App {
    @State private var model = AppModel(
        store: CoreStore(dir: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("vault", isDirectory: true).path),
        guard: SecureEnclaveKeyGuard(),
        reminders: DefaultsReminderStore())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .haliteTheme(.vault)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.onBackground()
            case .active: model.onForeground()
            default: break
            }
        }
    }
}

/// The screen for the vault's phase.
struct RootView: View {
    let model: AppModel

    var body: some View {
        switch model.phase {
        case .setup: WelcomeView(model: model)
        case .locked: LockedView(model: model)
        case .keyLost: KeyLostView(model: model)
        case .unlocked: CodesView(model: model)
        }
    }
}

/// The first screen (vault.md §1, iOS wording, D11): what the app does and how it opens.
struct WelcomeView: View {
    let model: AppModel
    @Environment(\.haliteColors) private var colors

    var body: some View {
        CenteredMessage(icon: .lock, title: "Your codes, protected",
                        text: "Halite Vault keeps your two-factor codes encrypted on this iPhone. Opening it needs Face ID, Touch ID or your passcode.",
                        status: model.status) {
            Button("Set up Halite Vault") { Task { await model.setup() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.busy)
            Button("Restore a backup") {}
                .disabled(model.busy)
        }
    }
}

/// Locked: one button to the system prompt (which also opens by itself on arrival).
struct LockedView: View {
    let model: AppModel

    var body: some View {
        CenteredMessage(icon: .lock, title: "Halite Vault is locked",
                        text: model.lockedAfterAway ? "It locked after a minute away." : nil,
                        status: model.status) {
            Button("Unlock") { Task { await model.unlock() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.busy)
        }
        .task { await model.unlock() }
    }
}

/// The key stopped working (D30): the accounts come back from the backup file.
struct KeyLostView: View {
    let model: AppModel

    var body: some View {
        CenteredMessage(icon: .lock, title: "Restore your accounts",
                        text: "Face ID or Touch ID changed on this iPhone, or its passcode was removed, so the key that opens your accounts stopped working. Restore them from your backup file.",
                        status: nil) {
            Button("Restore a backup") {}
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Button("Start over without a backup", role: .destructive) { Task { await model.startOver() } }
        }
    }
}

/// The codes (placeholder until the list screen: names and current codes).
struct CodesView: View {
    let model: AppModel

    var body: some View {
        NavigationStack {
            List(model.accounts, id: \.id) { account in
                VStack(alignment: .leading) {
                    Text(account.issuer).font(HaliteType.body)
                    Text(model.codes[account.id]?.digits ?? "").font(HaliteType.codeRow)
                }
            }
            .overlay {
                if model.accounts.isEmpty { ContentUnavailableView("No accounts yet", systemImage: "key") }
            }
            .navigationTitle("Halite Vault")
            .toolbar { Button("Lock") { model.lock() } }
        }
        .task {
            while !Task.isCancelled {
                model.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

/// An icon, a title, a sentence, a status line and the screen's buttons, centred.
struct CenteredMessage<Buttons: View>: View {
    let icon: HaliteIcon
    let title: String
    let text: String?
    let status: String?
    @ViewBuilder let buttons: () -> Buttons
    @Environment(\.haliteColors) private var colors

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            HaliteIconView(icon, size: 32).foregroundStyle(colors.accent)
            Text(title).font(HaliteType.titlePage).accessibilityAddTraits(.isHeader)
            if let text {
                Text(text).font(HaliteType.body).multilineTextAlignment(.center).foregroundStyle(colors.textMuted)
            }
            if let status {
                Text(status).font(HaliteType.body).multilineTextAlignment(.center).foregroundStyle(colors.danger)
            }
            Spacer()
            buttons()
        }
        .padding(24)
    }
}
