import SwiftUI

struct PixelLabel: View {
    let text: String
    var size: CGFloat = 16

    var body: some View {
        Text(text)
            .font(.custom("Fusion-Pixel-12px-Mono-zh-Hans-Regular", size: size))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Short controls stay on one line. Body copy uses PixelLabel and wraps freely.
struct PixelControlLabel: View {
    let text: String
    var size: CGFloat = 16

    var body: some View {
        PixelLabel(text: text, size: size)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.center)
    }
}

struct PixelControlColors {
    let action: Color
    let edge: Color
    let shadow: Color

    static let graphite = PixelControlColors(
        action: Color(white: 0.84),
        edge: Color(white: 0.38),
        shadow: Color(white: 0.34))

    static let celadon = PixelControlColors(
        action: Color(red: 0.235, green: 0.330, blue: 0.324),
        edge: Color(red: 0.432, green: 0.576, blue: 0.550),
        shadow: Color(red: 0.194, green: 0.260, blue: 0.257))
}

extension SnakeTheme {
    var controls: PixelControlColors { self == .light ? .graphite : .celadon }
}

/// Match the bitmap lettering in the header and the square controls.
struct PixelIcon: View {
    enum Symbol {
        case lock, check

        var rows: [UInt16] {
            switch self {
            case .lock:
                return [0x1F8, 0x30C, 0x606, 0x606, 0x606, 0xFFF,
                        0xC03, 0xC63, 0xC63, 0xC63, 0xC03, 0xFFF]
            case .check:
                return [0, 0, 0x003, 0x007, 0x00E, 0xC1C,
                        0xE38, 0x770, 0x3E0, 0x1C0, 0x080, 0]
            }
        }
    }

    let symbol: Symbol

    var body: some View {
        Canvas { context, size in
            let pixel = size.width / 12
            var dots = Path()
            for (y, row) in symbol.rows.enumerated() {
                for x in 0..<12 where row & (1 << (11 - x)) != 0 {
                    dots.addRect(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel,
                                        width: pixel, height: pixel))
                }
            }
            context.fill(dots, with: .foreground)
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

struct PixelButtonStyle: ButtonStyle {
    enum Appearance { case standard, outlined, emphasized }
    var appearance: Appearance = .standard
    @Environment(\.snakeTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.controls
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(theme.colors.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity)
            .overlay { Rectangle().strokeBorder(colors.edge, lineWidth: 2) }
            .background {
                if appearance != .outlined {
                    Rectangle()
                        .fill(appearance == .emphasized ? colors.action : theme.colors.background)
                        .background { Rectangle().fill(colors.shadow).offset(x: 3, y: 3) }
                }
            }
            .opacity(pressed ? 0.75 : 1)
            .offset(x: pressed ? 2 : 0, y: pressed ? 2 : 0)
            .contentShape(Rectangle())
            .transaction { $0.animation = nil }
    }
}

/// Keep the paper visible in every state, including the gaps around previews.
struct PixelChoiceStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.snakeTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(theme.colors.ink)
            .overlay {
                Rectangle().strokeBorder(selected ? theme.controls.edge : theme.colors.outline,
                                         lineWidth: selected ? 3 : 1)
            }
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
            .transaction { $0.animation = nil }
    }
}

struct PixelBoardOutline: View {
    @Environment(\.snakeTheme) private var theme
    private var palette: SnakeThemeColors { theme.colors }

    var body: some View {
        Rectangle()
            .strokeBorder(palette.outline, lineWidth: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The same substrates and real wall cells are used in previews and play.
struct PixelMapThumbnail: View {
    let configuration: SnakeConfiguration
    @Environment(\.snakeTheme) private var theme

    var body: some View {
        SnakeThemeMapSurface(configuration: configuration, theme: theme)
            .overlay { PixelBoardOutline() }
            .accessibilityHidden(true)
    }
}

/// Shared title bar, VoiceOver escape action and pixel frame.
struct PixelDialog<Content: View>: View {
    let title: String
    let id: String
    let closeLabel: String
    let maximumWidth: CGFloat
    let dismiss: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.locale) private var locale
    @Environment(\.snakeTheme) private var theme
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        let palette = theme.colors
        ZStack {
            palette.background.opacity(0.86)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: dismiss)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    PixelLabel(text: title, size: 24)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                        .accessibilityIdentifier("\(id).title")
                    Spacer(minLength: 0)
                    Button(action: dismiss) {
                        PixelControlLabel(text: SnakeStrings(locale: locale).text("action.close"), size: 18)
                    }
                    .buttonStyle(PixelButtonStyle())
                    .frame(width: 84)
                    .accessibilityLabel(closeLabel)
                    .accessibilityIdentifier("\(id).close")
                }
                content()
            }
            .padding(20)
            .frame(maxWidth: maximumWidth)
            .foregroundStyle(palette.ink)
            .background(palette.background)
            .overlay { Rectangle().strokeBorder(palette.ink, lineWidth: 2) }
            .background { Rectangle().fill(palette.ink).offset(x: 5, y: 5) }
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { dismiss() }
            .onAppear { titleFocused = true }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
