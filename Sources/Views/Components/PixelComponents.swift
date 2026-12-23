import SwiftUI

struct PixelPanelModifier: ViewModifier {
    @Environment(GameBoyTheme.self) private var theme
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(theme.panel)
            .overlay { PixelFrame() }
    }
}

extension View {
    func pixelPanel(padding: CGFloat = 16) -> some View {
        modifier(PixelPanelModifier(padding: padding))
    }

    func pixelField() -> some View {
        modifier(PixelFieldModifier())
    }
}

private struct PixelFieldModifier: ViewModifier {
    @Environment(GameBoyTheme.self) private var theme

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.pixel(.body))
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 50)
            .background(theme.panel)
            .overlay { PixelFrame() }
    }
}

struct PixelButtonStyle: ButtonStyle {
    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var fillsWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.pixel(.body))
            .textCase(.uppercase)
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 50)
            .background(
                isEnabled
                    ? (configuration.isPressed ? theme.screen : theme.panel)
                    : theme.screen
            )
            .overlay { PixelFrame() }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : theme.disabledControlOpacity)
    }
}

struct PixelOutlineButtonStyle: ButtonStyle {
    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.pixel(.caption))
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(configuration.isPressed ? theme.screen : theme.panel)
            .overlay { PixelFrame() }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : theme.disabledControlOpacity)
    }
}

struct PixelCompactButtonStyle: ButtonStyle {
    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.pixel(.caption2))
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                !isEnabled
                    ? theme.screen
                    : (configuration.isPressed ? theme.screen : theme.panel)
            )
            .overlay { PixelFrame() }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : theme.disabledControlOpacity)
    }
}

struct PixelFrame: View {
    @Environment(GameBoyTheme.self) private var theme

    var body: some View {
        ZStack {
            Rectangle()
                .strokeBorder(theme.ink, lineWidth: 1)
                .padding(1)
            Rectangle()
                .strokeBorder(theme.ink, lineWidth: 1)
                .padding(3)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PalettePicker: View {
    @Environment(GameBoyTheme.self) private var theme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(GameVersion.allCases) { version in
                Button {
                    theme.gameVersion = version
                } label: {
                    HStack(spacing: 6) {
                        PixelCursor(isVisible: theme.gameVersion == version)
                        Text(version.title)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PixelOutlineButtonStyle())
                .accessibilityAddTraits(theme.gameVersion == version ? .isSelected : [])
            }
        }
    }
}

struct PixelCursor: View {
    let isVisible: Bool

    var body: some View {
        Text(isVisible ? "▶" : " ")
            .font(.pixel(.caption))
            .frame(width: 14)
            .accessibilityHidden(true)
    }
}

struct JellyboyMark: View {
    var body: some View {
        Image("JellyboyMark")
            .resizable()
            .interpolation(.none)
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

struct PixelProgressBar: View {
    @Environment(GameBoyTheme.self) private var theme
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(theme.panel)
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: proxy.size.width * min(max(value, 0), 1))
            }
            .overlay { Rectangle().stroke(theme.ink, lineWidth: 2) }
        }
        .frame(height: 8)
        .accessibilityLabel("Played")
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct PixelStateView: View {
    @Environment(GameBoyTheme.self) private var theme
    let title: String
    var detail: String? = nil
    var showsProgress = false
    var showsMark = true
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            if showsProgress {
                Text("...")
                    .font(.pixel(.title))
                    .accessibilityLabel("Loading")
            } else if showsMark {
                JellyboyMark().frame(width: 64, height: 64)
            }
            Text(title)
                .font(.pixel(.headline))
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.pixel(.caption))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme.accent)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PixelButtonStyle(fillsWidth: false))
            }
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
        .pixelPanel()
    }
}
