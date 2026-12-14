import SwiftUI

struct SnakeThemeColors {
    let background: Color
    let ink: Color
    let snake: Color
    let food: Color
    let wall: Color
    let outline: Color
}

/// Both appearances use identical brush geometry, clipping and food placement.
struct SnakeMaterialBoard: View {
    let frame: SnakeVisualFrame
    let configuration: SnakeConfiguration
    let food: GridCell?
    let theme: SnakeTheme
    let showsWalls: Bool
    let time: Double
    let reduceMotion: Bool
    var immersion: Double = 0
    @Environment(\.displayScale) private var displayScale

    // While entering, the unexposed tail is outside the board. Never repeat
    // those samples on the opposite side of a map with open seams.
    private var drawingConfiguration: SnakeConfiguration {
        guard frame.isEntering, configuration.wrapsHorizontally || configuration.wrapsVertically else {
            return configuration
        }
        return SnakeConfiguration(columns: configuration.columns, rows: configuration.rows,
                                  wrapsHorizontally: false, wrapsVertically: false, walls: configuration.walls)
    }

    var body: some View {
        Canvas { context, size in
            let space = SnakeSurfaceGeometry(frame: frame, configuration: drawingConfiguration,
                                             size: size, displayScale: displayScale)
            let surface = SnakeInkSurface(space: space, theme: theme, time: time, reduceMotion: reduceMotion,
                                          immersion: min(1, max(0, immersion)))
            surface.drawBackground(in: &context)
            if showsWalls { surface.drawWalls(in: &context) }
            var playable = context
            playable.clip(to: space.playablePath, style: FillStyle(eoFill: true))
            surface.drawSnake(in: &playable)
            if let food { surface.drawFood(food, in: &playable) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Thumbnails and the surrounding interface use the same physical substrate and
/// wall materials as the live board. This drawing never measures or moves UI.
struct SnakeThemeMapSurface: View {
    let configuration: SnakeConfiguration
    let theme: SnakeTheme
    var showsWalls = true
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            let space = SnakeSurfaceGeometry(frame: .empty, configuration: configuration,
                                             size: size, displayScale: displayScale)
            let surface = SnakeInkSurface(space: space, theme: theme, time: 0, reduceMotion: true)
            surface.drawBackground(in: &context)
            if showsWalls { surface.drawWalls(in: &context) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Texture is painted behind the interface and cannot affect its layout.
struct SnakeThemeSurface: View {
    let theme: SnakeTheme

    var body: some View {
        SnakeThemeMapSurface(configuration: SnakeConfiguration(columns: 16, rows: 24),
                             theme: theme, showsWalls: false)
    }
}
