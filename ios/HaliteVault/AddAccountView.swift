import HaliteUI
import SwiftUI
import VaultModel

/// Add account (vault.md §4): scan a QR code, paste a setup link, or enter a setup key.
struct AddAccountView: View {
    let model: AppModel
    /// Where it opens: its choices; the scanner (the quick action, the empty state); or the key
    /// form (the empty state's "Enter a setup key instead").
    enum Start { case choices, scan, key }
    var start = Start.choices
    @Environment(\.dismiss) private var dismiss
    @Environment(\.haliteColors) private var colors
    @Environment(\.haliteMode) private var mode
    @State private var link = ""
    @State private var linkError: String?
    @State private var scanning = false
    @State private var enteringKey = false

    var body: some View {
        NavigationStack {
            Form {
                if ScannerView.available {
                    Section {
                        Button { scanning = true } label: {
                            Text("Scan a QR code").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.halite(.primary))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    HStack {
                        TextField("otpauth://…", text: $link)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(HaliteType.mono)
                        // Fills the field only (§4): the person sees the link, then taps [Add].
                        PasteButton(payloadType: String.self) { strings in
                            guard let s = strings.first else { return }
                            Task { @MainActor in
                                link = s.trimmingCharacters(in: .whitespacesAndNewlines)
                                linkError = nil
                            }
                        }
                        .labelStyle(.iconOnly)
                        // System-drawn, so HaliteButtonStyle can't apply. It stays filled with the
                        // tint and labels in white whatever its button style, so it takes the swipe
                        // rule's tint, white-safe in every mode (pattern 1).
                        .tint(colors.swipeTint(.primary, dark: mode.isDark))
                    }
                    if let linkError {
                        Text(linkError).font(HaliteType.detail).foregroundStyle(colors.danger)
                    }
                    Button("Add") { add(link) }
                        .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("Paste a setup link")
                }
                Section {
                    NavigationLink("Enter a setup key") { EnterKeyView(model: model, done: { dismiss() }) }
                }
            }
            .navigationDestination(isPresented: $enteringKey) { EnterKeyView(model: model, done: { dismiss() }) }
            .navigationTitle("Add account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear {
            switch start {
            case .choices: break
            case .scan: scanning = ScannerView.available
            case .key: enteringKey = true
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            ScannerView(model: model) { added in
                scanning = false
                if added { dismiss() }
            }
        }
    }

    private func add(_ text: String) {
        link = text
        if let error = model.addLink(Data(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8)) {
            linkError = error
        } else {
            link = ""
            dismiss()
        }
    }
}

/// Enter a setup key: Service, Account, Setup key, and More options (vault.md §4).
struct EnterKeyView: View {
    let model: AppModel
    let done: () -> Void
    @Environment(\.haliteColors) private var colors
    @State private var service = ""
    @State private var account = ""
    @State private var key = ""
    @State private var options = SetupKey.Options()
    @State private var moreOptions = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("Service", text: $service)
                    .textContentType(.organizationName)
                TextField("Account", text: $account)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
            }
            Section {
                TextField("Setup key", text: $key, axis: .vertical)
                    .font(HaliteType.mono)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onChange(of: key) { error = nil }
            } footer: {
                // The hint, which an error replaces while it's shown (§4, pattern 4).
                if let error {
                    Text(error).foregroundStyle(colors.danger)
                } else {
                    Text("Spaces don't matter.")
                }
            }
            Section {
                DisclosureGroup(isExpanded: $moreOptions) {
                    Text("Change these only if the service says so.")
                        .font(HaliteType.detail)
                        .foregroundStyle(colors.textMuted)
                    Picker("Digits", selection: $options.digits) {
                        ForEach(SetupKey.Options.digitChoices, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Changes every", selection: $options.period) {
                        ForEach(SetupKey.Options.periodChoices, id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Algorithm", selection: $options.algorithm) {
                        ForEach(SetupKey.Algorithm.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } label: {
                    // One line (§4): "More options · 6 digits, every 30 s, SHA-1".
                    Text("More options \(Text("· \(options.summary)").foregroundStyle(colors.textMuted))")
                }
            }
        }
        .navigationTitle("Enter a setup key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { add() }
                    .disabled(account.trimmingCharacters(in: .whitespaces).isEmpty || key.isEmpty)
            }
        }
    }

    private func add() {
        guard let link = SetupKey.link(service: service, account: account, key: key, options: options) else {
            error = "That setup key has characters that can't be in one. Check it and try again."
            return
        }
        if let e = model.addLink(Data(link.utf8)) {
            error = e
        } else {
            done()
        }
    }
}
