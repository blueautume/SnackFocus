import Foundation

enum SnakeTheme: String, CaseIterable, Identifiable, Sendable {
    case light
    case dark

    var id: String { rawValue }
    var labelKey: String { "theme.\(rawValue)" }
}
