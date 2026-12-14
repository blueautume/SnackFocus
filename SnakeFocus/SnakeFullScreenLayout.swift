import Foundation

/// Select the full-screen grid once when a game begins. Tablet windows use
/// their short/long-axis ratio, keeping cells close to square in either pose.
/// Subsequent window changes fit this same configuration without restarting it.
struct SnakeFullScreenLayout: Equatable {
    let configuration: SnakeConfiguration

    init(viewport: CGSize, isTablet: Bool, cutout: SnakeScreenCutout = .none) {
        guard isTablet else {
            configuration = SnakeMap.fullScreenConfiguration(cutout: cutout)
            return
        }

        let columns: Int
        if Self.isValid(viewport) {
            let ratio = min(viewport.width, viewport.height) / max(viewport.width, viewport.height)
            let nearestEven = Int((32 * ratio / 2).rounded()) * 2
            columns = min(32, max(8, nearestEven))
        } else {
            // Window geometry may not be available during initial presentation.
            // A 3:4 portrait grid is a safe, tileable tablet fallback.
            columns = 24
        }
        configuration = SnakeConfiguration(columns: columns, rows: 32,
                                           wrapsHorizontally: false, wrapsVertically: false)
    }

    /// Tablets follow the current window shape, including multitasking windows.
    static func rotatesBoard(in viewport: CGSize) -> Bool {
        isValid(viewport) && viewport.width > viewport.height
    }

    /// Canonical, unrotated board size. Rotate it by 90 degrees when
    /// `rotatesBoard(in:)` is true, then center it in the window. One shared
    /// scale keeps cells square as a running game's window changes shape.
    static func boardSize(in viewport: CGSize, configuration: SnakeConfiguration) -> CGSize {
        guard isValid(viewport), configuration.columns > 0, configuration.rows > 0 else {
            return CGSize(width: 0, height: 0)
        }
        let available = rotatesBoard(in: viewport)
            ? CGSize(width: viewport.height, height: viewport.width) : viewport
        let scale = min(available.width / CGFloat(configuration.columns),
                        available.height / CGFloat(configuration.rows))
        return CGSize(width: CGFloat(configuration.columns) * scale,
                      height: CGFloat(configuration.rows) * scale)
    }

    private static func isValid(_ viewport: CGSize) -> Bool {
        viewport.width.isFinite && viewport.height.isFinite && viewport.width > 0 && viewport.height > 0
    }
}
