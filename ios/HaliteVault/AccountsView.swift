import HaliteCore
import HaliteUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VaultModel

/// Accounts, the main screen (vault.md §3): every code with one countdown, tap to copy.
struct AccountsView: View {
    let model: AppModel
    @State private var query = ""
    @State private var adding = false
    @State private var path = NavigationPath()
    /// Back up from the stale banner (Cancel allowed).
    @State private var backingUp = false
    /// The first, required backup (D30): shown once the first account is in, until its [Done].
    /// Kept apart from `backupNeed`, which turns `.none` as soon as the file is saved, so the
    /// outcome stays on screen until the person leaves it.
    @State private var requiredBackup = false
    /// vault.md §9: once, right after the first backup is saved, before the system's prompt.
    @State private var offeringReminders = false
    @State private var editing: AccountInfo?
    /// The search field has the focus (the "Search accounts" quick action puts it there).
    @FocusState private var searching: Bool
    @Environment(\.scenePhase) private var scenePhase
    /// "Scan a QR code" quick action: Add opens straight on the scanner.
    @State private var addStart = AddAccountView.Start.choices

    var body: some View {
        // The list is its own view: it reads the codes, which change every second, so this view
        // (the navigation, the toolbar's menu, the sheets) isn't rebuilt with them.
        NavigationStack(path: $path) {
            AccountsList(model: model, query: $query, add: { addStart = $0; adding = true }, backingUp: $backingUp, editing: $editing)
            .navigationTitle("Accounts")
            .searchable(text: $query, prompt: "Search")
            .searchFocused($searching)
            // vault.md §9: a quick action waits behind the lock, then happens here.
            .task(id: QuickActionMoment(action: QuickActions.shared.pending, active: scenePhase == .active)) {
                await takeQuickAction()
            }
            .onChange(of: query) { _, q in model.search(q) }
            .toolbar {
                Menu {
                    Button("Lock now", systemImage: "lock") { model.lock() }
                    Button("Settings", systemImage: "gearshape") { path.append(SettingsRoute.settings) }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    adding = true
                } label: {
                    Text("Add account").frame(maxWidth: .infinity)
                }
                .buttonStyle(.halite(.primary))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .sheet(isPresented: $adding, onDismiss: { addStart = .choices; checkRequiredBackup() }) {
                AddAccountView(model: model, start: addStart)
            }
            .sheet(isPresented: $backingUp) { BackupView(model: model, required: false) { backingUp = false } }
            .fullScreenCover(isPresented: $requiredBackup, onDismiss: offerReminders) {
                BackupView(model: model, required: true) { requiredBackup = false }
            }
            .alert("Get a reminder when accounts aren't in your backup?", isPresented: $offeringReminders) {
                Button("Turn on reminders") {
                    model.remindersOffered()
                    Task { _ = await ReminderNotifications.request() }
                }
                Button("Not now", role: .cancel) { model.remindersOffered() }
            } message: {
                Text("Halite Vault reminds you at most once a month.")
            }
            .onAppear(perform: checkRequiredBackup)
            .onChange(of: model.backupNeed) { checkRequiredBackup() }
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .settings: SettingsView(model: model) { path = NavigationPath() }
                case .licences: LicencesScreen()
                }
            }
            .navigationDestination(item: $editing) { account in
                AccountView(model: model, account: account)
            }
        }
        .task {
            while !Task.isCancelled {
                model.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// After the required backup: only if it was saved (not left by deleting the account), and
    /// only while notifications were never asked about.
    private func offerReminders() {
        guard model.lastBackupAt != nil else { return }
        Task {
            let status = await ReminderNotifications.status()
            if status == .notDetermined && model.shouldOfferReminders(granted: false) { offeringReminders = true }
        }
    }

    /// Only once the app is active: right after the unlock prompt it's inactive for a moment,
    /// and focus set then is dropped.
    private func takeQuickAction() async {
        guard scenePhase == .active, !requiredBackup, QuickActions.shared.pending != nil else { return }
        // Focus set in the same pass that shows Accounts is dropped, so wait until it's on screen.
        // Taking the action ends this task (its id changes), so take it only after the wait.
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        guard let action = QuickActions.shared.take() else { return }
        path = NavigationPath()
        editing = nil
        switch action {
        case .scan:
            addStart = .scan
            adding = true
        case .search:
            searching = true
        }
    }

    /// The required backup starts once nothing else is on screen (the Add sheet has closed).
    private func checkRequiredBackup() {
        if model.backupNeed == .first && !adding && !backingUp { requiredBackup = true }
    }
}

/// The banners, the countdown and the rows: everything on Accounts that follows the codes.
struct AccountsList: View {
    let model: AppModel
    @Binding var query: String
    /// Opens Add account, at its choices, the scanner or the key form.
    let add: (AddAccountView.Start) -> Void
    @Binding var backingUp: Bool
    @Binding var editing: AccountInfo?
    @State private var copied: UInt64?
    /// Settings → Hide codes: codes show only when asked, one at a time for 10 s.
    @AppStorage("hide-codes") private var hideCodes = false
    @State private var reveal = Reveal()
    /// Delete… from a row's menu: §5's confirmation.
    @State private var deleting: AccountInfo?
    @State private var deleteError: String?
    @Environment(\.haliteColors) private var colors
    /// The screen is recorded or mirrored: no code shows, and none can be shown (pattern 10).
    @Environment(\.isSceneCaptured) private var captured
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mainPeriod: Int { Countdown.mainPeriod(model.codes.values.map { Int($0.period) }) }

    var body: some View {
        List {
            if let notice = model.notice {
                Section { noticeBanner(notice) }
            }
            if model.biometryWarning {
                Section { biometryBanner }
                    .onAppear { model.biometryWarningShown() }
            }
            if model.backupNeed == .stale {
                Section { staleBanner }
            }
            if !model.accounts.isEmpty {
                Section {
                    ForEach(model.accounts, id: \.id) { account in
                        row(account)
                    }
                } header: {
                    CountdownHeader(codes: Array(model.codes.values), period: mainPeriod)
                        // Pinned while the rows scroll under it: the page behind it, edge to edge,
                        // so the rows don't show through (at large text sizes it's several lines).
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .systemBackground))
                        .listRowInsets(EdgeInsets())
                }
            }
        }
        .listStyle(.plain)
        .overlay { emptyState }
        .deleteAccountAlert(deleting, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), model: model) { e in
            deleteError = e
        }
        // The core's sentence, as it is.
        .alert(deleteError ?? "", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
            Button("OK", role: .cancel) {}
        }
        // On copying only, not when "Copied" clears.
        .sensoryFeedback(.selection, trigger: copied) { _, now in now != nil }
        // Leaving the screen hides a shown code (vault.md §3).
        .onDisappear { reveal.hide() }
    }

    /// A one-off sentence ("Restored 3 accounts."): announced, then gone after a few seconds.
    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 12) {
            HaliteIconView(.checkCircle, size: 20).foregroundStyle(colors.success).accessibilityHidden(true)
            Text(text).font(HaliteType.body).foregroundStyle(colors.successSubtleOn)
            Spacer(minLength: 0)
        }
        .listRowBackground(colors.successSubtle)
        .task(id: text) {
            AccessibilityNotification.Announcement(text).post()
            try? await Task.sleep(for: .seconds(4))
            model.noticeShown()
        }
    }

    /// Pattern 4, warning (DM29): the faces or fingers changed since the last unlock. Once, until
    /// dismissed or locked.
    private var biometryBanner: some View {
        BannerLayout(icon: .warning, tint: colors.warning, textColor: colors.warningSubtleOn,
                     text: "Face ID or Touch ID changed on this iPhone. If that wasn't you, change your passcode.") {
            Button("Dismiss") { model.dismissBiometryWarning() }
                .buttonStyle(.halite(.quiet))
        }
        .listRowBackground(colors.warningSubtle)
    }

    /// Pattern 4, calm: changes that aren't in the backup yet.
    private var staleBanner: some View {
        BannerLayout(icon: .info, tint: colors.info, textColor: colors.infoSubtleOn,
                     text: Backup.staleSentence(notBackedUp: model.notBackedUp)) {
            Button("Back up") { backingUp = true }
                .buttonStyle(.halite(.quiet))
        }
        .listRowBackground(colors.infoSubtle)
    }

    @ViewBuilder private var emptyState: some View {
        if model.accounts.isEmpty && !query.isEmpty {
            ContentUnavailableView {
                Text("No accounts match “\(query)”.")
            } actions: {
                Button("Clear search") { query = "" }
            }
        } else if model.accountCount == 0 {
            ContentUnavailableView {
                Text("No accounts yet").font(HaliteType.titleSection)
            } description: {
                Text("When a service offers two-factor sign-in, scan its QR code here.")
            } actions: {
                // vault.md §3: the camera is the usual way; the key form for services without a
                // QR code (and the only way on a device without a camera).
                VStack(spacing: 12) {
                    if ScannerView.available {
                        Button("Scan a QR code") { add(.scan) }
                            .buttonStyle(.halite(.secondary))
                    }
                    Button("Enter a setup key instead") { add(.key) }
                        .buttonStyle(.halite(.quiet))
                }
            }
        }
    }

    private func row(_ account: AccountInfo) -> some View {
        let code = model.codes[account.id]
        let next = model.next[account.id]
        // The list redraws every second with the codes, so a shown code hides again on time.
        let hidden = hideCodes && !reveal.isShown(account.id, at: Date())
        let canShow = hidden && !captured
        let canHide = hideCodes && !hidden
        return AccountRow(account: account, code: code, next: next, mainPeriod: mainPeriod, copied: copied == account.id,
                          hidden: hidden, reveal: hideCodes && !captured ? { show in
                              if show { reveal.show(account.id, at: Date()) } else { reveal.hide() }
                          } : nil)
            .contentShape(Rectangle())
            .onTapGesture { copy(account) }
            .contextMenu {
                Button("Copy code", systemImage: "doc.on.doc") { copy(account) }
                if canShow {
                    Button("Show code", systemImage: "eye") { reveal.show(account.id, at: Date()) }
                }
                Button("Edit", systemImage: "pencil") { editing = account }
                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = account }
            }
            .swipeActions(edge: .trailing) {
                Button { editing = account } label: {
                    Label { Text("Edit") } icon: { HaliteIcon.pencilSimple.image() }
                }
                .haliteSwipeTint(.primary)
            }
            .accessibilityAction(named: "Copy code") { copy(account) }
            .accessibilityActions {
                if canShow {
                    Button("Show code") { reveal.show(account.id, at: Date()) }
                }
                if canHide {
                    Button("Hide code") { reveal.hide() }
                }
            }
            .accessibilityAction(named: "Edit") { editing = account }
            // Action names drop the menu's ellipsis (§3).
            .accessibilityAction(named: "Delete") { deleting = account }
            .listRowBackground(model.highlighted.contains(account.id) ? colors.accentSubtle : Color.clear)
            // Pattern 14: `accent.subtle` fading over 2 s, decelerating (`motion.highlight`); with
            // reduced motion it stays 2 s, then clears in a 100 ms colour change.
            .task(id: model.highlighted) {
                guard model.highlighted.contains(account.id) else { return }
                do {
                    if reduceMotion {
                        try await Task.sleep(for: .seconds(2))
                        withAnimation(.linear(duration: 0.1)) { model.highlightShown() }
                    } else {
                        // Drawn highlighted first, so the fade starts from it.
                        try await Task.sleep(for: .milliseconds(300))
                        withAnimation(.easeOut(duration: 2)) { model.highlightShown() }
                    }
                } catch {}
            }
    }

    /// Copies the code: this device only, and gone from the clipboard when the code changes.
    private func copy(_ account: AccountInfo) {
        guard let code = model.codes[account.id] else { return }
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: code.digits]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(TimeInterval(code.secondsLeft))])
        copied = account.id
        // Said once, after anything already being read (pattern 11).
        var said = AttributedString("Copied")
        said.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(said).post()
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == account.id { copied = nil }
        }
    }
}

/// "Codes change in 12 s" with a thin bar; the warning colour and words in the last 5 s.
struct CountdownHeader: View {
    let codes: [CodeInfo]
    let period: Int
    @Environment(\.haliteColors) private var colors

    var body: some View {
        let left = Int(codes.first { Int($0.period) == period }?.secondsLeft ?? UInt32(period))
        let ending = left <= nextCodeSeconds
        VStack(alignment: .leading, spacing: 6) {
            Text("Codes change in \(left) s")
                .font(HaliteType.detail.monospacedDigit())
                .foregroundStyle(ending ? colors.warning : colors.textMuted)
                .accessibilityLabel("Codes change in \(left) seconds")
            ProgressView(value: Double(left), total: Double(period))
                .tint(ending ? colors.warning : colors.accent)
                .accessibilityHidden(true)
        }
        .textCase(nil)
        .padding(.vertical, 4)
        // vault.md §10: never each second; once, at 5 s left, politely.
        .onChange(of: left) { _, now in
            guard now == nextCodeSeconds else { return }
            var said = AttributedString("Codes change in \(now) seconds")
            said.accessibilitySpeechAnnouncementPriority = .low
            AccessibilityNotification.Announcement(said).post()
        }
    }
}

/// Hide codes' button (vault.md §3, §5): `eye`, "Show code for GitHub" (10 s); while shown,
/// `eye-slash`, "Hide code for GitHub", which hides it early.
struct RevealButton: View {
    let title: String
    let shown: Bool
    var size: CGFloat = 22
    let reveal: (Bool) -> Void
    @Environment(\.haliteColors) private var colors

    var body: some View {
        Button { reveal(!shown) } label: {
            HaliteIconView(shown ? .eyeSlash : .eye, size: size).foregroundStyle(colors.actionPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shown ? "Hide code for \(title)" : "Show code for \(title)")
    }
}

/// A row: letter tile, service and account, the code (and the next one in its last 5 s).
struct AccountRow: View {
    let account: AccountInfo
    let code: CodeInfo?
    let next: CodeInfo?
    let mainPeriod: Int
    let copied: Bool
    /// Hide codes is on and this code isn't being shown.
    let hidden: Bool
    /// Hide codes' [Show] (true, for 10 s) and [Hide] (false, early); nil when Hide codes is off
    /// or the screen is recorded.
    let reveal: ((Bool) -> Void)?
    @Environment(\.haliteColors) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The screen is recorded or mirrored: codes don't show (pattern 10).
    @Environment(\.isSceneCaptured) private var captured

    private var masked: Bool { hidden || captured }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                Text(String(account.title.prefix(1)).uppercased())
                    .font(HaliteType.titleRow)
                    .foregroundStyle(colors.textDefault)
                    .frame(width: 40, height: 40)
                    .background(colors.surfaceContainer, in: RoundedRectangle(cornerRadius: HaliteRadius.container))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.title).font(HaliteType.titleRow)
                    // Pattern 11: "Copied" takes the account line's place for 2 s; the code stays.
                    if copied {
                        HStack(spacing: 4) {
                            HaliteIconView(.checkCircle, size: 16).accessibilityHidden(true)
                            Text("Copied")
                        }
                        .font(HaliteType.detail)
                        .foregroundStyle(colors.textDefault)
                    } else if !account.issuer.isEmpty {
                        Text(account.account).font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                    if let code, Int(code.period) != mainPeriod {
                        Text("Changes in \(code.secondsLeft) s")
                            .font(HaliteType.detail.monospacedDigit())
                            .foregroundStyle(code.secondsLeft <= nextCodeSeconds ? colors.warning : colors.textMuted)
                    }
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                HStack(spacing: 8) {
                    Text(code.map { masked ? Masked.code($0.display) : $0.display } ?? "")
                        .font(HaliteType.codeRow)
                        .foregroundStyle(colors.textDefault)
                    if let reveal {
                        RevealButton(title: account.title, shown: !hidden, size: 22, reveal: reveal)
                    }
                }
                if let next, !masked {
                    Text("Next: \(next.display)")
                        .font(HaliteType.detail.monospacedDigit())
                        .foregroundStyle(colors.textMuted)
                }
            }
        }
        .frame(minHeight: 44)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("account-row")
    }

    /// "GitHub, you@example.net, code 1 2 3 4 5 6, changes in 12 seconds"; hidden: "…, code hidden".
    private var spoken: String {
        var parts = [account.title]
        if !account.issuer.isEmpty { parts.append(account.account) }
        if masked {
            parts.append("code hidden")
        } else if let code {
            parts.append("code " + code.digits.map(String.init).joined(separator: " "))
            parts.append("changes in \(code.secondsLeft) seconds")
        }
        return parts.joined(separator: ", ")
    }
}

/// A banner's sentence with its action beside it, or under it at accessibility sizes (vault.md
/// §10), where side by side would break the words a few letters to a line.
private struct BannerLayout<Action: View>: View {
    let icon: HaliteIcon
    let tint: Color
    let textColor: Color
    let text: String
    @ViewBuilder let action: Action
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { glyph; sentence }
                action
            }
        } else {
            HStack(spacing: 12) {
                glyph
                sentence
                Spacer(minLength: 8)
                action
            }
        }
    }

    private var glyph: some View { HaliteIconView(icon, size: 20).foregroundStyle(tint).accessibilityHidden(true) }
    private var sentence: some View { Text(text).font(HaliteType.body).foregroundStyle(textColor) }
}
