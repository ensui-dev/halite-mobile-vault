import HaliteUI
import SwiftUI

/// Halite Vault for iOS: two-factor codes, encrypted on this iPhone (vault.md). SwiftUI on the
/// shared Rust core (HaliteCore) and the suite's design (HaliteUI).
@main
struct HaliteVaultApp: App {
    var body: some Scene {
        WindowGroup {
            WelcomeView()
                .haliteTheme(.vault)
        }
    }
}

/// The first screen (vault.md §1, iOS wording, D11): what the app does and how it opens.
struct WelcomeView: View {
    @Environment(\.haliteColors) private var colors

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            HaliteIconView(.lock, size: 32)
                .foregroundStyle(colors.accent)
            Text("Your codes, protected")
                .font(HaliteType.titlePage)
                .accessibilityAddTraits(.isHeader)
            Text("Halite Vault keeps your two-factor codes encrypted on this iPhone. Opening it needs Face ID, Touch ID or your passcode.")
                .font(HaliteType.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(colors.textMuted)
            Spacer()
            Button("Set up Halite Vault") {}
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Button("Restore a backup") {}
        }
        .padding(24)
    }
}

#Preview {
    WelcomeView().haliteTheme(.vault)
}
