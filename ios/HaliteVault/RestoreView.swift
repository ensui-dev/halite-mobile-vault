import HaliteCore
import HaliteUI
import SwiftUI
import UniformTypeIdentifiers
import VaultModel

/// Halite Vault backup files (exported in Config/HaliteVault-Info.plist).
extension UTType {
    static let haliteBackup = UTType(exportedAs: "sh.halite.vault.backup", conformingTo: .data)
}

/// Restore from backup file (vault.md §7): choose the file, enter its passphrase, restore.
/// `merging`: from Settings, with accounts already here (DM13): adds the ones that aren't.
/// `checking`: Check backup file (§7a), the same steps, comparing without changing anything.
struct RestoreView: View {
    let model: AppModel
    let merging: Bool
    var checking = false
    /// [Back up now] after a check that found accounts missing.
    var backUp: (() -> Void)? = nil
    /// Cancel, or [Done] after a merge. A first-run or key-lost restore needs no call: the vault
    /// opens and Accounts replaces the screen.
    let done: () -> Void
    @Environment(\.haliteColors) private var colors
    @State private var file: Data?
    @State private var fileLine: String?
    @State private var passphrase = ""
    @State private var picking = false
    @State private var working = false
    @State private var error: String?
    @State private var merged: String?
    @State private var checked: BackupCheck?
    /// A restore was tried: the model's status (set when opening the vault fails) is this screen's.
    @State private var tried = false

    var body: some View {
        NavigationStack {
            Group {
                if let checked { checkResult(checked) } else if let merged { result(merged) } else { steps }
            }
            .navigationTitle(checking ? "Check backup file" : "Restore from backup file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if merged == nil && checked == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { done() }.disabled(working)
                    }
                }
            }
        }
        .interactiveDismissDisabled(working)
        // Files whose type was lost on the way (mail, other clouds) arrive as plain data.
        .fileImporter(isPresented: $picking, allowedContentTypes: [.haliteBackup, .data]) { result in
            switch result {
            case .success(let url): read(url)
            // §7: never the system's text; the picker failing is the file not being readable.
            case .failure: error = unreadableFile
            }
        }
    }

    private var steps: some View {
        Form {
            Section {
                Text(checking
                     ? "Choose a backup file, then enter its passphrase. Nothing on this iPhone changes."
                     : merging
                     ? "Choose a backup file, then enter its passphrase. Accounts already on this iPhone aren't added twice."
                     : "Choose your backup file, then enter its passphrase.")
            }
            Section {
                Button { picking = true } label: {
                    Text(file == nil ? "Choose backup file" : "Choose another file").frame(maxWidth: .infinity)
                }
                .buttonStyle(.halite(file == nil ? .primary : .secondary))
                .disabled(working)
                if let fileLine {
                    Text(fileLine)
                        .font(HaliteType.detail)
                        .foregroundStyle(colors.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            Section {
                PassphraseField(label: "Passphrase", text: $passphrase)
                    .disabled(working)
            }
            if let message = error ?? (tried && !working ? model.status : nil) {
                Section {
                    StatusLine(text: message)
                    if error != nil, let hint = model.restoreHint {
                        Text(hint).font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                }
            }
            Section {
                Button { restore() } label: {
                    // §1: after the restore's new key couldn't be made, "Try again".
                    Text(checking ? (working ? "Checking…" : "Check") : working || model.busy ? "Restoring…"
                         : tried && model.status == KeySetup.failed ? "Try again" : "Restore")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.halite(file == nil ? .secondary : .primary))
                .disabled(file == nil || passphrase.isEmpty || working || model.busy)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    /// Reads the chosen file (the picker grants access to it for this read only).
    private func read(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            file = data
            fileLine = Backup.fileLine(name: url.lastPathComponent, date: values?.contentModificationDate)
            error = nil
            model.backupFileChosen()
        } catch {
            file = nil
            fileLine = nil
            self.error = unreadableFile
        }
    }

    private func restore() {
        guard let file, !passphrase.isEmpty, !working else { return }
        working = true
        error = nil
        let p = Data(passphrase.utf8)
        Task {
            defer { working = false }
            do {
                _ = try await model.readBackup(file: file, passphrase: p)
                passphrase = ""
                if checking {
                    let c = try await model.checkRestored()
                    checked = c
                    AccessibilityNotification.Announcement("\(BackupCheckCopy.opens) \(BackupCheckCopy.detail(c))").post()
                } else if merging {
                    let m = try await model.mergeRestored()
                    merged = m.sentence
                    // Politely, after anything already being read (§7).
                    var said = AttributedString(m.sentence)
                    said.accessibilitySpeechAnnouncementPriority = .low
                    AccessibilityNotification.Announcement(said).post()
                } else {
                    // Opens the vault: the screen gives way to Accounts. A failure is in status.
                    tried = true
                    await model.restore()
                }
            } catch ModelError.locked {
                // The lock screen is up: nothing to say.
            } catch {
                self.error = describe(error)
            }
        }
    }

    /// After a check (§7a): it opens, and how it compares; [Back up now] when some are missing.
    private func checkResult(_ check: BackupCheck) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(BackupCheckCopy.opens).font(HaliteType.titleSection).accessibilityAddTraits(.isHeader)
                Text(BackupCheckCopy.detail(check)).font(HaliteType.body).foregroundStyle(colors.textMuted)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if BackupCheckCopy.offersBackUp(check), let backUp {
                Button { backUp() } label: { Text("Back up now").frame(maxWidth: .infinity) }
                    .buttonStyle(.halite(.primary))
                    .accessibilityIdentifier("check-back-up-now")
            }
            Button { done() } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(BackupCheckCopy.offersBackUp(check) && backUp != nil ? .secondary : .primary))
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// After a merge: what it did, then [Done] to Accounts, where the new rows are highlighted.
    private func result(_ sentence: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(sentence).font(HaliteType.titleSection).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { done() } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(.halite(.primary))
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// §7: the file can't be opened at all (no access, not downloaded), or the picker failed.
private let unreadableFile = "That file couldn't be read. Try choosing it again."
