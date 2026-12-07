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
struct RestoreView: View {
    let model: AppModel
    let merging: Bool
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
    /// A restore was tried: the model's status (set when opening the vault fails) is this screen's.
    @State private var tried = false

    var body: some View {
        NavigationStack {
            Group {
                if let merged { result(merged) } else { steps }
            }
            .navigationTitle("Restore from backup file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if merged == nil {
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
            case .failure(let e): error = e.localizedDescription
            }
        }
    }

    private var steps: some View {
        Form {
            Section {
                Text(merging
                     ? "Choose a backup file, then enter its passphrase. Accounts already on this phone aren't added twice."
                     : "Choose your backup file, then enter its passphrase.")
            }
            Section {
                Button { picking = true } label: {
                    Text("Choose backup file").frame(maxWidth: .infinity)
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
                    Text(message).foregroundStyle(colors.danger)
                    if error != nil, let hint = model.restoreHint {
                        Text(hint).font(HaliteType.detail).foregroundStyle(colors.textMuted)
                    }
                }
            }
            Section {
                Button { restore() } label: {
                    Text(working || model.busy ? "Restoring…" : "Restore").frame(maxWidth: .infinity)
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
            self.error = "That file couldn't be read."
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
                if merging {
                    let m = try await model.mergeRestored()
                    merged = m.sentence
                    AccessibilityNotification.Announcement(m.sentence).post()
                } else {
                    // Opens the vault: the screen gives way to Accounts. A failure is in status.
                    tried = true
                    await model.restore()
                }
            } catch {
                self.error = describe(error)
            }
        }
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
