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
    @State private var error: String?
    @State private var confirmingDelete = false
    @State private var confirmingLeave = false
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
    }

    private var changed: Bool { service != account.issuer || name != account.account }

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
                            if masked && !captured {
                                Button { reveal.show(account.id, at: Date()) } label: {
                                    HaliteIconView(.eye, size: 24).foregroundStyle(colors.actionPrimary)
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Show code")
                            }
                        }
                        Button("Copy code") {
                            UIPasteboard.general.setItems(
                                [[UTType.utf8PlainText.identifier: code.digits]],
                                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(TimeInterval(code.secondsLeft))])
                        }
                    }
                }
            }
            Section {
                TextField("Service", text: $service)
                TextField("Account", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let error {
                    Text(error).font(HaliteType.detail).foregroundStyle(colors.danger)
                }
            }
            Section {
                Button("Delete \(account.title)…", role: .destructive) { confirmingDelete = true }
            }
        }
        .navigationTitle(account.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(changed)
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
        .confirmationDialog("Discard your changes?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .alert("Delete \(account.title)\(account.issuer.isEmpty ? "" : " (\(account.account))")?", isPresented: $confirmingDelete) {
            Button("Delete \(account.title)", role: .destructive) {
                if let e = model.remove(id: account.id) { error = e } else { dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need the service's setup link or QR code again to add it back.")
        }
    }

    private func save() {
        if let e = model.edit(id: account.id, issuer: service, account: name) {
            error = e
        } else {
            dismiss()
        }
    }
}
