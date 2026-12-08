import HaliteCore
import HaliteUI
import SwiftUI
import VaultModel

/// What the system asked for.
enum AutoFillRequest {
    /// A page or app at this domain (nil when the system gave none).
    case page(host: String?)
    /// A QuickType suggestion: this account, registered for that website.
    case account(id: UInt64, host: String)
}

/// The sheet (vault.md §9a): title "Halite Vault"; after the device's unlock, "Code for github.com"
/// with the matching accounts, or, with none, every account to choose from and then "Use GitHub for
/// … from now on?". The domain is shown exactly as the system passed it.
struct AutoFillSheet: View {
    let model: AppModel
    let request: AutoFillRequest
    let fill: (String) -> Void
    let cancel: () -> Void
    @Environment(\.haliteColors) private var colors
    @State private var search = ""
    @State private var asking: AccountInfo?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Halite Vault")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { cancel() } }
                }
        }
        // Once the sheet is up: a prompt raised while it's still sliding in can fail.
        // (Also: the system refuses a prompt asked for too early as "not interactive"; then a
        // few more tries, silently. Cancelled: it waits for [Unlock].)
        .task {
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, await unlock(auto: true) else { return }
            }
        }
        // The codes follow the clock while the sheet is open.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                model.tick()
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .unlocked:
            if model.accountCount == 0 {
                noAccounts
            } else if let asking, let host {
                question(asking, host: host)
            } else {
                accounts
            }
        case .locked:
            if model.busy {
                // Only while the system prompt is up (§1's rule).
                message(title: nil, text: "Waiting for you to confirm…")
            } else {
                // Pattern 17, without "Locked after…": every fill asks.
                message(title: "Halite Vault is locked", text: Biometry.current.unlockSentence, status: model.status) {
                    Button { Task { await unlock() } } label: { Text("Unlock").frame(maxWidth: .infinity) }
                        .buttonStyle(.halite(.primary))
                }
            }
        case .keyLost:
            message(title: "Halite Vault can't open your accounts",
                    text: "Open Halite Vault to restore them from your backup file.")
        case .setup:
            noAccounts
        }
    }

    /// No vault yet, or every account deleted: an extension can't open its app, so no button.
    private var noAccounts: some View {
        message(title: "No accounts in Halite Vault yet", text: "Open Halite Vault to add your accounts.")
    }

    /// A state of the sheet (§9a): title, sentence, an error if any, then its button.
    private func message(title: String?, text: String, status: String? = nil,
                         @ViewBuilder button: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let title {
                Text(title).font(HaliteType.titleSection).accessibilityAddTraits(.isHeader)
            }
            Text(text).foregroundStyle(title == nil ? colors.textMuted : colors.textDefault)
            if let status {
                // §2's line: danger with the error glyph (pattern 4), announced once.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    HaliteIconView(.xDiamondFill, size: 20).accessibilityHidden(true)
                    Text(status)
                }
                .foregroundStyle(colors.danger)
                .onAppear { announce(status) }
                .onChange(of: status) { _, s in announce(s) }
            }
            Spacer()
            button()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var host: String? {
        switch request {
        case .page(let host): host
        case .account(_, let host): host
        }
    }

    /// Unlocks (the system's prompt), then fills straight away for a QuickType suggestion. `auto`:
    /// the sheet's own prompt (once, like the app's Locked screen); true if it should be tried again.
    @discardableResult
    private func unlock(auto: Bool = false) async -> Bool {
        guard model.phase == .locked, !model.busy else { return false }
        var again = false
        if auto { again = await model.autoUnlock() } else { await model.unlock() }
        guard model.phase == .unlocked, case .account(let id, _) = request else { return again }
        if let code = model.codes[id] { fill(code.digits) }
        return false
    }

    // MARK: Accounts

    @ViewBuilder private var accounts: some View {
        let matches = host.map { model.accounts(forHost: $0) } ?? []
        List {
            if let first = matches.first {
                Section {
                    ForEach(matches, id: \.id) { account in row(account) { fill(code(for: account)) } }
                } header: {
                    Text("Code for \(first.websiteDisplay)").textCase(nil)
                }
            } else {
                if let host {
                    Section {
                        Text("No account saved for \(host). Choose one if you trust this website.")
                    }
                }
                Section {
                    ForEach(choices, id: \.id) { account in
                        row(account) {
                            if host == nil { fill(code(for: account)) } else { asking = account }
                        }
                    }
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(colors.danger) }
            }
        }
        .searchable(text: $search)
    }

    private var choices: [AccountInfo] {
        let all = autoFillChoices(model.allAccounts(), host: host ?? "")
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.lowercased().contains(q) || $0.account.lowercased().contains(q) }
    }

    private func code(for account: AccountInfo) -> String { model.codes[account.id]?.digits ?? "" }

    /// As on the main screen: letter tile, service, account, code. Tapping it fills (or asks first).
    private func row(_ account: AccountInfo, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                Text(String(account.title.prefix(1)).uppercased())
                    .font(HaliteType.titleRow)
                    .foregroundStyle(colors.textDefault)
                    .frame(width: 40, height: 40)
                    .background(colors.surfaceContainer, in: RoundedRectangle(cornerRadius: HaliteRadius.container))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.title).font(HaliteType.titleRow).foregroundStyle(colors.textDefault)
                    if !account.issuer.isEmpty {
                        Text(account.account).font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                }
                Spacer(minLength: 8)
                Text(model.codes[account.id]?.display ?? "")
                    .font(HaliteType.codeRow)
                    .foregroundStyle(colors.textDefault)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Remember

    /// Asked before the fill (iOS ends the sheet on fill): [Remember] saves the website first.
    private func question(_ account: AccountInfo, host: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Use \(account.title) for \(host) from now on?")
                .font(HaliteType.titleSection)
                .accessibilityAddTraits(.isHeader)
            if let error {
                Text(error).foregroundStyle(colors.danger)
            }
            Spacer()
            Button {
                if let e = model.setWebsite(id: account.id, website: host) { error = e } else { fill(code(for: account)) }
            } label: { Text("Remember").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.primary))
            Button { fill(code(for: account)) } label: { Text("Just this once").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.secondary))
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A status line read out once, politely (a low-priority announcement).
@MainActor private func announce(_ text: String) {
    var said = AttributedString(text)
    said.accessibilitySpeechAnnouncementPriority = .low
    AccessibilityNotification.Announcement(said).post()
}
