import HaliteCore
import HaliteUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VaultModel

/// Back up (vault.md §6): the explanation, the passphrase twice, the acknowledgement, then Save
/// to a file or Share…. `required`: the first backup, with no Cancel and DM12's way out.
struct BackupView: View {
    let model: AppModel
    let required: Bool
    let done: () -> Void
    @Environment(\.haliteColors) private var colors
    @State private var form = BackupForm()
    @State private var working = false
    @State private var error: String?
    @State private var saveFailed = false
    @State private var outcome: BackupOutcome?
    @State private var exporting = false
    @State private var document: BackupDocument?
    @State private var confirmingDelete = false
    @State private var name = Backup.fileName(on: Date())

    var body: some View {
        NavigationStack {
            Group {
                if let outcome { finished(outcome) } else { steps }
            }
            .navigationTitle("Back up your accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !required && outcome == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { done() }.disabled(working)
                    }
                }
            }
        }
        .interactiveDismissDisabled(required || working)
        // A copy left by a share sheet the app was killed under.
        .onAppear { ShareFolder.sweep() }
        .fileExporter(isPresented: $exporting, document: document, contentType: .haliteBackup, defaultFilename: name) { result in
            document = nil
            switch result {
            case .success(let url):
                left(.saved(name: url.lastPathComponent, accounts: model.accountCount))
            case .failure(let e):
                failed(e)
            }
        }
        // Cancelled or done: the encrypted bytes don't stay around.
        .onChange(of: exporting) { _, open in if !open { document = nil } }
    }

    // MARK: Steps 1–4

    private var steps: some View {
        Form {
            Section {
                Text("Saves an encrypted copy of your accounts. Keep it somewhere other than this iPhone.")
                if required {
                    Text("This is needed once, now: if this iPhone's passcode is removed, your accounts can only come back from a backup.")
                }
            }
            Section {
                PassphraseField(label: "Passphrase", text: $form.passphrase)
                if let count = form.count {
                    Text(count).font(HaliteType.detail.monospacedDigit()).foregroundStyle(colors.textMuted)
                }
                PassphraseField(label: "Passphrase again", text: $form.again)
                if form.mismatch {
                    Text("The two passphrases don't match.").font(HaliteType.detail).foregroundStyle(colors.danger)
                }
            }
            .disabled(working)
            Section {
                Toggle("I've saved it", isOn: $form.acknowledged)
                    .toggleStyle(CheckboxToggleStyle())
                    .disabled(working)
            } header: {
                Text("Halite Vault can't recover this passphrase. Keep it somewhere safe.")
                    .font(HaliteType.body)
                    .foregroundStyle(colors.textDefault)
                    .textCase(nil)
            }
            if let error {
                Section { Text(error).foregroundStyle(colors.danger) }
            }
            Section {
                VStack(spacing: 12) {
                    Button { make { save($0) } } label: {
                        Text(working ? "Encrypting…" : saveFailed ? "Try again" : "Save to a file").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.halite(.primary))
                    Button { make { share($0) } } label: {
                        Text("Share…").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.halite(.secondary))
                }
                .disabled(!form.ready || working)
                if required {
                    Button { confirmingDelete = true } label: {
                        Text(deleteLabel).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.halite(.quiet))
                    .disabled(working)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        .alert(deleteCopy.alert.title, isPresented: $confirmingDelete) {
            Button(deleteCopy.alert.button, role: .destructive) {
                if let e = model.deleteUnbackedUp() { error = e } else { done() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteCopy.alert.message)
        }
    }

    /// DM12: the way out names the service (glossary D11: Halite Vault entries are deleted); with
    /// several accounts, the plural (§6). All of them: the first backup has none in a backup yet.
    private var deleteCopy: (label: String, alert: ConfirmationCopy) {
        let all = model.allAccounts()
        guard all.count == 1, let a = all.first else { return Backup.deleteInstead(titles: all.map(\.title)) }
        let name = confirmationName(title: a.title, account: a.account, hasService: !a.issuer.isEmpty)
        return ("Delete \(a.title) instead",
                ConfirmationCopy(title: "Delete \(name)?",
                                 message: "You'll need the service's setup link or QR code again to add it back.",
                                 button: "Delete \(a.title)"))
    }

    private var deleteLabel: String { deleteCopy.label }

    /// Encrypts (Argon2id, off the main thread), then hands the file on.
    private func make(then: @escaping (Data) -> Void) {
        guard form.ready, !working else { return }
        working = true
        error = nil
        name = Backup.fileName(on: Date())
        let passphrase = Data(form.passphrase.utf8)
        Task {
            do {
                let file = try await model.backup(passphrase: passphrase)
                working = false
                then(file)
            } catch ModelError.locked {
                working = false   // the lock screen is up: nothing to say
            } catch {
                working = false
                failed(error)   // §6: the default line, never the system's or the core's text
            }
        }
    }

    private func save(_ file: Data) {
        document = BackupDocument(data: file)
        exporting = true
    }

    /// The system share sheet, with the file under its backup name. The copy made for it is
    /// deleted once the sheet closes.
    private func share(_ file: Data) {
        let url: URL
        do {
            url = try ShareFolder.file(named: name)
            try file.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            // §6: the share copy not being written gets the default line.
            failed(message: BackupFailure.text)
            return
        }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, completed, _, activityError in
            try? FileManager.default.removeItem(at: url)
            if let activityError {
                failed(activityError)
            } else if completed {
                left(.shared)
            }
        }
        present(sheet)
    }

    /// Encrypting, saving or sharing failed: "Couldn't save the backup: <reason>." and [Try again]
    /// (§6), whichever step it was.
    /// §6: Vault's line for the error; a cancel shows nothing and keeps the passphrase.
    private func failed(_ e: Error) {
        guard let line = backupFailure(e) else { return }
        failed(message: line)
    }

    private func failed(message: String) {
        saveFailed = true
        error = message
    }

    /// The backup left the app: the vault records it, and the passphrase is forgotten.
    private func left(_ how: BackupOutcome) {
        model.backupDone()
        form.clear()
        saveFailed = false
        error = nil
        outcome = how
        AccessibilityNotification.Announcement("\(how.title). \(how.detail)").post()
    }

    // MARK: The outcome

    private func finished(_ outcome: BackupOutcome) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(outcome.title).font(HaliteType.titleSection).accessibilityAddTraits(.isHeader)
                Text(outcome.detail).font(HaliteType.body).foregroundStyle(colors.textMuted)
            }
            .accessibilityElement(children: .combine)
            if case .saved = outcome {
                PasscodeWarning(text: "Removing this iPhone's passcode deletes the key to your accounts. This file and its passphrase are then the only way back.")
            }
            Spacer()
            Button { done() } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.primary))
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// DM29's warning (pattern 17 style): removing the passcode loses the key.
struct PasscodeWarning: View {
    let text: String
    @Environment(\.haliteColors) private var colors

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HaliteIconView(.warning, size: 20).foregroundStyle(colors.warning).accessibilityHidden(true)
            Text(text).font(HaliteType.body).foregroundStyle(colors.textDefault)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The encrypted backup, for the system's save panel.
struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.haliteBackup]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// A passphrase with show/hide (vault.md §6; components.md, secret field).
struct PassphraseField: View {
    let label: String
    @Binding var text: String
    @State private var shown = false
    @Environment(\.haliteColors) private var colors

    var body: some View {
        HStack {
            Group {
                if shown {
                    TextField(label, text: $text)
                } else {
                    SecureField(label, text: $text)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(nil)
            Button { shown.toggle() } label: {
                HaliteIconView(shown ? .eyeSlash : .eye, size: 20).foregroundStyle(colors.actionPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shown ? "Hide \(label)" : "Show \(label)")
        }
    }
}

/// A checkbox row: the whole row toggles; screen readers hear a toggle with its state.
struct CheckboxToggleStyle: ToggleStyle {
    @Environment(\.haliteColors) private var colors
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                HaliteIconView(configuration.isOn ? .checkCircleFill : .circle, size: 24)
                    .foregroundStyle(configuration.isOn ? colors.actionPrimary : colors.borderStrong)
                configuration.label.foregroundStyle(colors.textDefault)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Presents a UIKit controller over whatever is on screen (the share sheet).
@MainActor
func present(_ controller: UIViewController) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
    guard var top = scene?.keyWindow?.rootViewController else { return }
    while let next = top.presentedViewController { top = next }
    controller.popoverPresentationController?.sourceView = top.view
    top.present(controller, animated: true)
}
