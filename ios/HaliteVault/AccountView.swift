import HaliteCore
import HaliteUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VaultModel

/// One account (vault.md §5): its code large, the names to edit, and Delete.
struct AccountView: View {
    let model: AppModel
    let account: AccountInfo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.haliteColors) private var colors
    @State private var service: String
    @State private var name: String
    /// DM26: optional; shown in its Unicode form, stored by the core in ASCII.
    @State private var website: String
    @State private var websiteError: String?
    @State private var error: String?
    @State private var confirmingDelete = false
    @State private var confirmingLeave = false
    /// [Copy code] says "Copied" for 2 s (pattern 11).
    @State private var copied = false
    /// The screen is recorded or mirrored: the code doesn't show (pattern 10).
    @Environment(\.isSceneCaptured) private var captured
    /// Settings → Hide codes: shown for 10 s on request, as in the list.
    @AppStorage("hide-codes") private var hideCodes = false
    @State private var reveal = Reveal()

    init(model: AppModel, account: AccountInfo) {
        self.model = model
        self.account = account
        _service = State(initialValue: account.issuer)
        _name = State(initialValue: account.account)
        _website = State(initialValue: account.websiteDisplay)
    }

    private var websiteChanged: Bool { website.trimmingCharacters(in: .whitespacesAndNewlines) != account.websiteDisplay }
    private var changed: Bool { service != account.issuer || name != account.account || websiteChanged }

    var body: some View {
        Form {
            if let code = model.codes[account.id] {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        let masked = captured || (hideCodes && !reveal.isShown(account.id, at: Date()))
                        HStack(spacing: 8) {
                            Text(masked ? Masked.code(code.display) : code.display)
                                .font(HaliteType.codeDisplay)
                                .accessibilityLabel(masked ? "Code hidden" : code.digits.map(String.init).joined(separator: " "))
                            if hideCodes && !captured {
                                RevealButton(title: account.title, shown: !masked, size: 24) { show in
                                    if show { reveal.show(account.id, at: Date()) } else { reveal.hide() }
                                }
                            }
                        }
                        Button {
                            UIPasteboard.general.setItems(
                                [[UTType.utf8PlainText.identifier: code.digits]],
                                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(TimeInterval(code.secondsLeft))])
                            copied = true
                            var said = AttributedString("Copied")
                            said.accessibilitySpeechAnnouncementPriority = .low
                            AccessibilityNotification.Announcement(said).post()
                        } label: {
                            if copied {
                                Label { Text("Copied") } icon: { HaliteIconView(.checkCircle, size: 20) }
                            } else {
                                Text("Copy code")
                            }
                        }
                        .sensoryFeedback(.selection, trigger: copied) { _, now in now }
                        .task(id: copied) {
                            guard copied else { return }
                            try? await Task.sleep(for: .seconds(2))
                            copied = false
                        }
                    }
                }
            }
            Section {
                TextField("Service", text: $service)
                TextField("Account", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: name) { error = nil }
                if let error {
                    Text(error).font(HaliteType.detail).foregroundStyle(colors.danger)
                }
            }
            // vault.md §5: after Account; the core's sentence under the field when it can't be one.
            Section {
                TextField("Website", text: $website)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: website) { websiteError = nil }
                if let websiteError {
                    Text(websiteError).font(HaliteType.detail).foregroundStyle(colors.danger)
                }
            } footer: {
                Text("Halite Vault suggests this account's codes on this website, for example github.com.")
            }
            // Plain secondary: only the confirmation's button is danger (§5, pattern 1).
            Section {
                Button { confirmingDelete = true } label: {
                    Text("Delete \(account.title)…").frame(maxWidth: .infinity)
                }
                .buttonStyle(.halite(.secondary))
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        .navigationTitle(account.title)
        .navigationBarTitleDisplayMode(.inline)
        // Apple's edit pattern (pattern 12): with changes, "Cancel" in place of back (the edge
        // swipe goes with it) opens the guard; VoiceOver's escape does the same.
        .navigationBarBackButtonHidden(changed)
        .accessibilityAction(.escape) { if changed { confirmingLeave = true } else { dismiss() } }
        .toolbar {
            if changed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { confirmingLeave = true }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(!changed)
            }
        }
        // Pattern 12's guard.
        .alert("Leave without saving?", isPresented: $confirmingLeave) {
            Button("Leave", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your changes to \(account.title) are lost.")
        }
        .deleteAccountAlert(account, isPresented: $confirmingDelete, model: model) { e in
            if let e { error = e } else { dismiss() }
        }
    }

    private func save() {
        // The website first: if the core refuses it, nothing is saved yet.
        if websiteChanged, let e = model.setWebsite(id: account.id, website: website) {
            websiteError = e
            return
        }
        if let e = model.edit(id: account.id, issuer: service, account: name) {
            error = e
        } else {
            dismiss()
        }
    }
}

extension View {
    /// §5's confirmation, shared by the account screen and the row's menu: "Delete GitHub
    /// (you@example.net)?" [Delete GitHub] (danger) [Cancel]. `done` gets the error to show, or nil.
    func deleteAccountAlert(_ account: AccountInfo?, isPresented: Binding<Bool>, model: AppModel,
                            done: @escaping (String?) -> Void = { _ in }) -> some View {
        let title = account.map { a in "Delete \(a.title)\(a.issuer.isEmpty ? "" : " (\(a.account))")?" } ?? ""
        return alert(title, isPresented: isPresented, presenting: account) { a in
            Button("Delete \(a.title)", role: .destructive) { done(model.remove(id: a.id)) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You'll need the service's setup link or QR code again to add it back.")
        }
    }
}
