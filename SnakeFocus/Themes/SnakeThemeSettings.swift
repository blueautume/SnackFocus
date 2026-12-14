import SwiftUI

private struct SnakeThemeKey: EnvironmentKey {
    static let defaultValue = SnakeTheme.light
}

extension EnvironmentValues {
    var snakeTheme: SnakeTheme {
        get { self[SnakeThemeKey.self] }
        set { self[SnakeThemeKey.self] = newValue }
    }
}

struct SnakeThemeSettings: View {
    @ObservedObject var store: SnakeThemeStore
    let dismiss: () -> Void
    @Environment(\.locale) private var locale
    private var strings: SnakeStrings { SnakeStrings(locale: locale) }

    var body: some View {
        PixelDialog(title: strings.text("settings.title"), id: "settings",
                    closeLabel: strings.text("action.close"), maximumWidth: 440, dismiss: dismiss) {
            ViewThatFits(in: .vertical) {
                choices.fixedSize(horizontal: false, vertical: true)
                ScrollView { choices }
            }
        }
    }

    private var choices: some View {
        HStack(spacing: 12) {
            ForEach(SnakeTheme.allCases) { theme in
                appearanceChoice(theme)
            }
        }
    }

    private func appearanceChoice(_ theme: SnakeTheme) -> some View {
        let selected = store.theme == theme
        return Button { store.select(theme) } label: {
            VStack(spacing: 0) {
                SnakeMaterialBoard(frame: Self.preview, configuration: Self.board,
                                   food: GridCell(x: 5, y: 1), theme: theme,
                                   showsWalls: false, time: 0, reduceMotion: true)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { Rectangle().strokeBorder(theme.colors.outline, lineWidth: 1) }
                HStack(spacing: 6) {
                    PixelControlLabel(text: strings.text(theme.labelKey), size: 18)
                    if selected { PixelIcon(symbol: .check) }
                }
                .padding(.horizontal, 4)
                .frame(minHeight: 42)
            }
            .padding([.top, .horizontal], 7)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PixelChoiceStyle(selected: selected))
        .accessibilityIdentifier(theme.labelKey)
        .accessibilityLabel(strings.format("theme.a11y", strings.text(theme.labelKey),
                                           strings.text("theme.\(theme.rawValue).detail")))
        .accessibilityValue(strings.text(selected ? "a11y.selected" : "a11y.notSelected"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Both swatches use the same stationary stroke from the game renderer.
    private static let board = SnakeConfiguration(columns: 7, rows: 7,
                                                  wrapsHorizontally: false, wrapsVertically: false)
    private static let preview: SnakeVisualFrame = {
        let snake = [(4, 1), (3, 1), (2, 1), (1, 1), (1, 2), (1, 3), (2, 3), (3, 3),
                     (4, 3), (5, 3), (5, 4), (5, 5), (4, 5), (3, 5), (2, 5), (1, 5)].map(GridCell.init)
        return SnakeVisualGeometry.frame(configuration: board, snake: snake, previousSnake: snake,
                                         progress: 1, reduceMotion: true)
    }()
}
