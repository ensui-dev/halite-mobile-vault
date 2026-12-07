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
    @State private var editing: AccountInfo?
    @State private var copied: UInt64?
    @Environment(\.haliteColors) private var colors

    private var mainPeriod: Int { Countdown.mainPeriod(model.codes.values.map { Int($0.period) }) }

    var body: some View {
        NavigationStack {
            List {
                if !model.accounts.isEmpty {
                    Section {
                        ForEach(model.accounts, id: \.id) { account in
                            row(account)
                        }
                    } header: {
                        CountdownHeader(codes: Array(model.codes.values), period: mainPeriod)
                    }
                }
            }
            .listStyle(.plain)
            .overlay { emptyState }
            .navigationTitle("Accounts")
            .searchable(text: $query, prompt: "Search")
            .onChange(of: query) { _, q in model.search(q) }
            .toolbar {
                Menu {
                    Button("Lock now", systemImage: "lock") { model.lock() }
                    Button("Settings", systemImage: "gearshape") {}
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
            .sheet(isPresented: $adding) { AddAccountView(model: model) }
            .navigationDestination(item: $editing) { account in
                AccountView(model: model, account: account)
            }
            .sensoryFeedback(.selection, trigger: copied)
        }
        .task {
            while !Task.isCancelled {
                model.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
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
                Button("Add account") { adding = true }
                    .buttonStyle(.halite(.secondary))
            }
        }
    }

    private func row(_ account: AccountInfo) -> some View {
        let code = model.codes[account.id]
        let next = model.next[account.id]
        return AccountRow(account: account, code: code, next: next, mainPeriod: mainPeriod, copied: copied == account.id)
            .contentShape(Rectangle())
            .onTapGesture { copy(account) }
            .contextMenu {
                Button("Copy code", systemImage: "doc.on.doc") { copy(account) }
                Button("Edit", systemImage: "pencil") { editing = account }
            }
            .swipeActions(edge: .trailing) {
                Button("Edit") { editing = account }
            }
            .accessibilityAction(named: "Copy code") { copy(account) }
            .accessibilityAction(named: "Edit") { editing = account }
            .listRowBackground(model.highlighted.contains(account.id) ? colors.accentSubtle : Color.clear)
            .animation(.easeOut(duration: 2), value: model.highlighted)
            .task(id: model.highlighted) {
                if !model.highlighted.isEmpty {
                    try? await Task.sleep(for: .seconds(2))
                    model.highlightShown()
                }
            }
    }

    /// Copies the code: this device only, and gone from the clipboard when the code changes.
    private func copy(_ account: AccountInfo) {
        guard let code = model.codes[account.id] else { return }
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: code.digits]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(TimeInterval(code.secondsLeft))])
        copied = account.id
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
            ProgressView(value: Double(left), total: Double(period))
                .tint(ending ? colors.warning : colors.accent)
                .accessibilityHidden(true)
        }
        .textCase(nil)
        .padding(.vertical, 4)
    }
}

/// A row: letter tile, service and account, the code (and the next one in its last 5 s).
struct AccountRow: View {
    let account: AccountInfo
    let code: CodeInfo?
    let next: CodeInfo?
    let mainPeriod: Int
    let copied: Bool
    @Environment(\.haliteColors) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize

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
                    if !account.issuer.isEmpty {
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
                Text(copied ? "Copied" : (code?.display ?? ""))
                    .font(copied ? HaliteType.titleRow : HaliteType.codeRow)
                    .foregroundStyle(copied ? colors.success : colors.textDefault)
                if let next, !copied {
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
    }

    /// "GitHub, you@example.net, code 1 2 3 4 5 6, changes in 12 seconds".
    private var spoken: String {
        var parts = [account.title]
        if !account.issuer.isEmpty { parts.append(account.account) }
        if let code {
            parts.append("code " + code.digits.map(String.init).joined(separator: " "))
            parts.append("changes in \(code.secondsLeft) seconds")
        }
        return parts.joined(separator: ", ")
    }
}
