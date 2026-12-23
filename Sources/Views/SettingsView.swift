import SwiftUI

struct SettingsView: View {
    let store: AppStore

    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showsChangeServerConfirmation = false

    var body: some View {
        ZStack {
            theme.screen.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("SETTINGS")
                                .font(.pixel(.title))
                            Text("APP PREFERENCES")
                                .font(.pixel(.caption2))
                                .foregroundStyle(theme.accent)
                        }
                        Spacer()
                        Button("DONE") { dismiss() }
                            .buttonStyle(PixelCompactButtonStyle())
                            .accessibilityLabel("Close settings")
                    }
                    .foregroundStyle(theme.ink)
                    .pixelPanel(padding: 10)

                    VStack(alignment: .leading, spacing: 16) {
                        Text("COLOR PALETTE")
                            .font(.pixel(.caption))
                        PalettePicker()
                    }
                    .foregroundStyle(theme.ink)
                    .pixelPanel()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("CONNECTION")
                            .font(.pixel(.caption))
                        settingRow("SIGNED IN AS", store.session?.username.uppercased() ?? "NONE")
                        if store.isDemo || !store.isConnected {
                            settingRow("SERVER", displayServer)
                        } else {
                            serverRow
                        }
                        settingRow("LIBRARY", displayLibrary)
                        if let connectionError = store.connectionError {
                            Text(connectionError)
                                .font(.pixel(.caption2))
                                .foregroundStyle(theme.ink)
                        }
                    }
                    .foregroundStyle(theme.ink)
                    .pixelPanel()

                    Text("YOUR SIGN-IN TOKEN IS KEPT IN KEYCHAIN. USE HTTPS OUTSIDE YOUR HOME NETWORK.")
                        .font(.pixel(.caption2))
                        .lineSpacing(4)
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .pixelPanel()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("HELP")
                            .font(.pixel(.caption))
                        HStack(spacing: 10) {
                            Button("SUPPORT") { openURL(Self.supportURL) }
                                .buttonStyle(PixelOutlineButtonStyle())
                            Button("PRIVACY") { openURL(Self.privacyURL) }
                                .buttonStyle(PixelOutlineButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(theme.ink)
                    .pixelPanel()

                    if store.isConnected {
                        Button(store.isDemo ? "EXIT SAMPLE LIBRARY" : "CHANGE SERVER") {
                            showsChangeServerConfirmation = true
                        }
                        .buttonStyle(PixelButtonStyle())
                    }
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
        #endif
        #if os(macOS)
            .frame(minWidth: 360, idealWidth: 520, minHeight: 460, idealHeight: 620)
        #endif
        .overlay {
            if showsChangeServerConfirmation {
                PixelConfirmationDialog(
                    title: store.isDemo ? "EXIT SAMPLE LIBRARY?" : "CHANGE SERVER?",
                    message: store.isDemo
                        ? "RETURN TO THE CONNECTION SCREEN."
                        : changeServerMessage,
                    actionTitle: store.isDemo ? "EXIT" : "CHANGE",
                    onConfirm: {
                        if store.signOut() {
                            dismiss()
                        } else {
                            showsChangeServerConfirmation = false
                        }
                    },
                    onDismiss: { showsChangeServerConfirmation = false }
                )
            }
        }
    }

    private var displayServer: String {
        if store.isDemo { return "LOCAL DEMO" }
        return store.session?.serverURL ?? "NONE"
    }

    private var displayLibrary: String {
        if store.isDemo { return "SAMPLE LIBRARY" }
        return store.isConnected ? "JELLYFIN" : "NONE"
    }

    private static let supportURL = URL(
        string: "https://therealparmesh.github.io/jellyboy/support"
    )!
    private static let privacyURL = URL(
        string: "https://therealparmesh.github.io/jellyboy/privacy"
    )!

    private var changeServerMessage: String {
        "RETURN TO CONNECTION? THIS URL STAYS IN RECENTS. "
            + "THE SAVED LOGIN IS REMOVED, AND DOWNLOADS STAY ON THIS DEVICE."
    }

    private func settingRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.pixel(.caption2))
                .foregroundStyle(theme.accent)
            Spacer()
            Text(value)
                .font(.pixel(.caption))
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var serverRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SERVER")
                .font(.pixel(.caption2))
                .foregroundStyle(theme.accent)
            Text(displayServer)
                .font(.pixel(.caption2))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
