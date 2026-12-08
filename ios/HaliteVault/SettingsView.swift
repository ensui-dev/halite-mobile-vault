import HaliteUI
import SwiftUI
import UIKit
import UserNotifications
import VaultModel

/// Settings → Appearance (vault.md §8; D3: the system's by default). Kept on this phone.
enum Appearance: String, CaseIterable {
    case system, light, dark

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// For haliteTheme and preferredColorScheme: nil follows the system.
    var dark: Bool? {
        switch self {
        case .system: nil
        case .light: false
        case .dark: true
        }
    }
}

/// Settings (vault.md §8), pushed from Accounts' menu.
struct SettingsView: View {
    let model: AppModel
    /// Back to Accounts (after a merge, where the new rows are highlighted).
    let close: () -> Void
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("hide-codes") private var hideCodes = false
    @Environment(\.haliteColors) private var colors
    @State private var backingUp = false
    @State private var restoring = false
    @State private var checking = false
    /// [Back up now] on the check's result: Back up opens once the check's sheet has gone.
    @State private var backUpAfterCheck = false
    @State private var deletingAll = false
    @State private var reminders = true
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    /// Halite Vault turned on under AutoFill & Passwords (nil until known).
    @State private var autoFill: Bool?
    /// The system's prompt to turn AutoFill on is up (it can take a moment to appear).
    @State private var askingAutoFill = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Appearance")
            }
            Section {
                Toggle(isOn: $hideCodes) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hide codes")
                        Text("Shows codes only when you ask. Useful when others can see your screen.")
                            .font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                }
                .tint(colors.actionPrimary)
                Toggle(isOn: $reminders) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Backup reminders")
                        Text("At most once a month, when changes aren't in your backup.")
                            .font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                }
                .tint(colors.actionPrimary)
                if reminders && notifications == .denied {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notifications are off for Halite Vault.")
                            .font(HaliteType.detail).foregroundStyle(colors.textMuted)
                        Button("Open settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.halite(.quiet))
                    }
                }
            }
            if let autoFill {
                Section {
                    if autoFill {
                        Text("Halite Vault can fill codes in other apps.")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Fill codes in other apps")
                                Text("Turn it on in Settings › General › AutoFill & Passwords.")
                                    .font(HaliteType.detail).foregroundStyle(colors.textMuted)
                            }
                            .accessibilityElement(children: .combine)
                            Button("Turn on AutoFill") {
                                askingAutoFill = true
                                Task {
                                    if await SystemAutoFillIdentities.requestTurnOn() { await checkAutoFill() }
                                    askingAutoFill = false
                                }
                            }
                            .buttonStyle(.halite(.quiet))
                            .disabled(askingAutoFill)
                        }
                    }
                } header: {
                    Text("AutoFill")
                }
            }
            Section {
                // §8: with changes not backed up, the Accounts banner's sentence as a second line.
                row("Back up now", detail: model.lastBackupAt.map { "Last backup: \(Backup.dayLine($0))" } ?? "No backup yet",
                    more: model.backupNeed == .stale ? Backup.staleSentence(notBackedUp: model.notBackedUp) : nil) {
                    backingUp = true
                }
                row("Restore from backup file", detail: "Adds the accounts from a backup file.") { restoring = true }
            } footer: {
                PasscodeWarning(text: "Removing this iPhone's passcode deletes the key to your accounts. Before you remove it, check that your backup file is up to date and that you know its passphrase.")
                    .padding(.top, 8)
            }
            Section {
                row("Check backup file", detail: "Opens a backup with its passphrase, without changing anything here.") { checking = true }
            }
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-lock")
                    Text("Locks after 1 minute away.").font(HaliteType.detail).foregroundStyle(colors.textMuted)
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                AboutRow()
                NavigationLink(value: SettingsRoute.licences) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Licences")
                        Text("The open-source software in Halite Vault.").font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                }
                // Read as the rows above: the name, then its line.
                .accessibilityLabel("Licences")
                .accessibilityValue("The open-source software in Halite Vault.")
            } header: {
                Text("About")
            }
            Section {
                Button("Delete all accounts and start over…") { deletingAll = true }
                    .foregroundStyle(colors.danger)
            }
        }
        .task {
            reminders = model.remindersEnabled
            notifications = await ReminderNotifications.status()
            await checkAutoFill()
        }
        // Back from the system's settings, notifications may have been allowed.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task {
                notifications = await ReminderNotifications.status()
                await checkAutoFill()
            }
        }
        .onChange(of: reminders) { _, on in
            model.remindersEnabled = on
            // Turned on before ever being asked: the system's prompt, now that it's wanted.
            if on && notifications == .notDetermined {
                Task {
                    _ = await ReminderNotifications.request()
                    model.remindersOffered()
                    notifications = await ReminderNotifications.status()
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $backingUp) { BackupView(model: model, required: false) { backingUp = false } }
        .sheet(isPresented: $restoring) {
            RestoreView(model: model, merging: true) {
                restoring = false
                // After a merge, Accounts shows what arrived; after Cancel, nothing was added.
                if !model.highlighted.isEmpty { close() }
            }
        }
        .sheet(isPresented: $checking, onDismiss: {
            if backUpAfterCheck { backUpAfterCheck = false; backingUp = true }
        }) {
            RestoreView(model: model, merging: false, checking: true, backUp: {
                backUpAfterCheck = true
                checking = false
            }) { checking = false }
        }
        .deleteAllAlert(isPresented: $deletingAll, count: model.accountCount, model: model)
    }

    /// Reads AutoFill's state; turned on since the last look, the accounts' websites go to the
    /// system's list now.
    private func checkAutoFill() async {
        let on = await SystemAutoFillIdentities.enabled()
        if on && autoFill == false { model.autoFillTurnedOn() }
        autoFill = on
    }

    private func row(_ title: String, detail: String, more: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(colors.actionPrimary)
                Text(detail).font(HaliteType.detail).foregroundStyle(colors.textMuted)
                if let more {
                    Text(more).font(HaliteType.detail).foregroundStyle(colors.textMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Read as the action, then its detail ("Back up now, Last backup: 3 November 2026").
        .accessibilityLabel(title)
        .accessibilityValue([detail, more].compactMap { $0 }.joined(separator: ", "))
    }

}

/// About's information row (vault.md §8): "Halite Vault 0.2.0 (2)" over "Core 0.3.4". No tap
/// action; the context menu's Copy copies both in one line, confirmed in place (pattern 11).
private struct AboutRow: View {
    private let about = About(info: Bundle.main.infoDictionary)
    @Environment(\.haliteColors) private var colors
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(about.title)
            // Pattern 11: "Copied" takes the supporting line's place for 2 s.
            if copied {
                HStack(spacing: 4) {
                    HaliteIconView(.checkCircle, size: 16).accessibilityHidden(true)
                    Text("Copied")
                }
                .font(HaliteType.detail)
                .foregroundStyle(colors.textDefault)
            } else {
                Text(about.core).font(HaliteType.detail).foregroundStyle(colors.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("about-version")
        .accessibilityAction(named: "Copy") { copy() }
        .contextMenu { Button("Copy") { copy() } }
        .sensoryFeedback(.selection, trigger: copied) { _, now in now }
    }

    private func copy() {
        UIPasteboard.general.string = about.copyText
        copied = true
        var said = AttributedString("Copied")
        said.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(said).post()
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// Settings and the screens it pushes, on Accounts' navigation path.
enum SettingsRoute: Hashable { case settings, licences }

/// Settings → About → Licences: the core's Rust crates (bundled at build time from the pinned
/// core release) and HaliteUI's icons, through HaliteUI's own list.
struct LicencesScreen: View {
    @State private var notices: Result<Notices, Error>?

    var body: some View {
        Group {
            switch notices {
            case .success(let n):
                LicencesList(notices: n)
                    .navigationDestination(for: NoticeGroup.self) { LicenceTextView(group: $0, notices: n).navigationTitle($0.name) }
            case .failure:
                // §8: no reason, never the system's text.
                Text("The licences couldn't be shown.").padding()
            case nil:
                ProgressView()
            }
        }
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            notices = await Task.detached { Result { try Notices.load(from: .main) } }.value
        }
    }
}

extension View {
    /// Deleting every account (DM14): the rare irreversible case, so the person types "delete".
    /// `count` is nil when the vault can't be opened (the key is lost).
    func deleteAllAlert(isPresented: Binding<Bool>, count: Int?, model: AppModel) -> some View {
        modifier(DeleteAllAlert(isPresented: isPresented, count: count, model: model))
    }
}

private struct DeleteAllAlert: ViewModifier {
    @Binding var isPresented: Bool
    let count: Int?
    let model: AppModel
    @State private var typed = ""

    func body(content: Content) -> some View {
        let copy = DeleteAll.copy(count: count, only: count == 1 ? model.allAccounts().first.map {
            confirmationName(title: $0.title, account: $0.account, hasService: !$0.issuer.isEmpty)
        } : nil)
        content.alert(copy.title, isPresented: $isPresented) {
            TextField("Type “delete”", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(copy.button, role: .destructive) {
                typed = ""
                Task { await model.startOver() }
            }
            .disabled(!DeleteAll.confirmed(typed))
            Button("Cancel", role: .cancel) { typed = "" }
        } message: {
            Text(copy.message)
        }
    }
}
