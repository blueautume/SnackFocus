import SwiftUI

extension SnakeVisualFrame {
    static let empty = Self(centers: [], samples: [], headCenter: SnakeVisualPoint(x: 0, y: 0),
                            headHeading: SnakeVisualPoint(x: 1, y: 0), motionDistance: 0)
}

struct SnakeSurfaceGeometry {
    let frame: SnakeVisualFrame
    let configuration: SnakeConfiguration
    let size: CGSize
    let displayScale: CGFloat

    var unitX: CGFloat { size.width / CGFloat(configuration.columns) }
    var unitY: CGFloat { size.height / CGFloat(configuration.rows) }
    var unit: CGFloat { min(unitX, unitY) }
    var bounds: CGRect { CGRect(origin: .zero, size: size) }

    var playablePath: Path {
        var result = Path(bounds)
        for wall in configuration.walls {
            result.addRect(CGRect(x: CGFloat(wall.x) * unitX, y: CGFloat(wall.y) * unitY,
                                  width: unitX, height: unitY))
        }
        return result
    }

    func point(_ value: SnakeVisualPoint) -> CGPoint {
        CGPoint(x: CGFloat(value.x) * unitX, y: CGFloat(value.y) * unitY)
    }

    func normalized(_ value: SnakeVisualPoint) -> SnakeVisualPoint {
        func wrap(_ coordinate: Double, period: Int, enabled: Bool) -> Double {
            guard enabled else { return coordinate }
            let length = Double(period)
            let remainder = coordinate.truncatingRemainder(dividingBy: length)
            return remainder < 0 ? remainder + length : remainder
        }
        return SnakeVisualPoint(x: wrap(value.x, period: configuration.columns, enabled: configuration.wrapsHorizontally),
                                y: wrap(value.y, period: configuration.rows, enabled: configuration.wrapsVertically))
    }

    func copies(intersecting rect: CGRect) -> [CGSize] {
        let xs: [CGFloat] = configuration.wrapsHorizontally ? [-size.width, 0, size.width] : [0]
        let ys: [CGFloat] = configuration.wrapsVertically ? [-size.height, 0, size.height] : [0]
        var result: [CGSize] = []
        for x in xs {
            for y in ys where rect.offsetBy(dx: x, dy: y).intersects(bounds) {
                result.append(CGSize(width: x, height: y))
            }
        }
        return result
    }

    func polygon(_ points: [CGPoint]) -> Path {
        guard let first = points.first else { return Path() }
        var path = Path()
        path.move(to: first)
        for value in points.dropFirst() { path.addLine(to: value) }
        path.closeSubpath()
        return path
    }

    static func noise(_ seed: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: seed) &+ 0x9e3779b97f4a7c15
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        value ^= value >> 31
        return Double(value & 0xFFFF) / 65_535
    }
}
