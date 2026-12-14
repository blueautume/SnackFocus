import Combine
import Foundation

@MainActor
final class SnakeThemeStore: ObservableObject {
    @Published private(set) var theme: SnakeTheme
    private static let preferenceKey = "SnakeFocus.selectedTheme"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Older versions saved a material name here. All used light paper.
        let saved = defaults.string(forKey: Self.preferenceKey)
        theme = saved.flatMap(SnakeTheme.init(rawValue:)) ?? .light
        #if DEBUG
        if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--snake-theme=") }),
           let preview = SnakeTheme(rawValue: String(argument.dropFirst("--snake-theme=".count))) {
            theme = preview
        }
        #endif
    }

    func select(_ next: SnakeTheme) {
        defaults.set(next.rawValue, forKey: Self.preferenceKey)
        theme = next
    }
}
