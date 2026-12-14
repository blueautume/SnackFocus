import SwiftUI

/// A cross-section of the snake seen from above. Offsets span the two sides
/// of the brush, with the continuous dark back at zero.
private struct BrushSection {
    let distance: Double
    let center: CGPoint
    let flank: CGVector
    let bend: Double

    func point(_ across: Double) -> CGPoint {
        CGPoint(x: center.x + flank.dx * across, y: center.y + flank.dy * across)
    }
}

/// The sampled wash and the dry edges are drawn in the same material coordinates.
/// Distance zero stays at the head during interpolation, growth and wrapping.
struct InkBrush {
    private(set) var outline = Path()
    private(set) var underprint = Path()
    private(set) var drySplits = Path()
    private var rows: [InkBrushTexture.Row] = []
    private let space: SnakeSurfaceGeometry

    init(space: SnakeSurfaceGeometry, underprint: Bool = false) {
        self.space = space
        let samples = space.frame.samples
        guard samples.count > 1, let length = samples.last?.bodyPosition else { return }
        let sections = samples.indices.map { index in
            Self.section(at: index, samples: samples, length: length, space: space)
        }

        // Keep paths local: even a long snake can wind around a torus repeatedly.
        // Adjacent pieces share both end vertices and are filled in one operation.
        for start in stride(from: 0, to: sections.count - 1, by: 48) {
            let part = sections[start...min(start + 48, sections.count - 1)]
            var shape = Path()
            Self.addEdge(part, to: &shape, move: true) { $0.point(-1) }
            Self.addEdge(part.reversed(), to: &shape, move: false) { $0.point(1) }
            shape.closeSubpath()
            Self.append(shape, in: space, to: &outline)

            if underprint {
                // Feather the two edges independently. Relative width follows
                // pressure even at the tip, where the brush tapers to zero.
                var base = Path()
                Self.addEdge(part, to: &base, move: true) {
                    $0.point(-1.09 - Self.variation($0.distance * 1.4, seed: 53) * 0.10)
                }
                Self.addEdge(part.reversed(), to: &base, move: false) {
                    $0.point(1.09 + Self.variation($0.distance * 1.4, seed: 29) * 0.10)
                }
                base.closeSubpath()
                Self.append(base, in: space, to: &self.underprint)
            }

            var gaps = Path()
            for side in [-1.0, 1.0] {
                Self.addDryEdges(to: &gaps, along: part, side: side, length: length)
            }
            Self.append(gaps, in: space, to: &drySplits)
        }
        rows = sections.map { InkBrushTexture.Row(distance: $0.distance, back: $0.point(-1), flank: $0.point(1)) }
    }

    func drawPigment(_ theme: SnakeTheme, in context: inout GraphicsContext) {
        // Limit work on a crowded board. Only the mottled wash is sampled at
        // this density; the head, brush silhouette and slits retain display scale.
        let paintedArea = 0.52 * space.unitX * space.unitY * CGFloat(space.frame.centers.count)
        let pigmentScale = min(space.displayScale, 2, sqrt(160_000 / max(1, paintedArea)))
        InkBrushTexture.paint(rows: rows, theme: theme, size: space.size, displayScale: pigmentScale, unit: space.unit,
                              wrapsX: space.configuration.wrapsHorizontally,
                              wrapsY: space.configuration.wrapsVertically, into: &context)
    }

    private static func section(at index: Int, samples: [SnakeVisualSample],
                                length: Double, space: SnakeSurfaceGeometry) -> BrushSection {
        let sample = samples[index]
        let previous = samples[max(0, index - 1)].center
        let next = samples[min(index + 1, samples.count - 1)].center
        let tangent = (next - previous).normalized
        let normal = SnakeVisualPoint(x: tangent.y, y: -tangent.x)
        // Average pressure over a wider span than the tangent. This avoids
        // a sudden width change at the entrance and exit of a circular turn.
        let incoming = sample.center - samples[max(0, index - 2)].center
        let outgoing = samples[min(index + 2, samples.count - 1)].center - sample.center
        let bend: Double
        if incoming.length > 0.0001 && outgoing.length > 0.0001 {
            let cross = incoming.x * outgoing.y - incoming.y * outgoing.x
            let curvature = 2 * cross / max(1e-10, incoming.length * outgoing.length * (incoming + outgoing).length)
            bend = min(1, max(-1, curvature / 3))
        } else {
            bend = 0
        }

        let distance = sample.bodyPosition
        let remaining = length - distance
        let lift = max(0, 1 - remaining / min(0.72, length))
        let pressure = 1.035 + (variation(distance * 0.57, seed: 11) - 0.5) * 0.08
        let radius = sample.radius * pressure * (1 - lift * lift)
        // Press into the outside of an elbow. The inside radius stays small
        // enough to follow a tight turn. Lift gently across the last half-cell.
        let offset = radius * bend * 0.052 + 0.095 * lift * lift
        let center = space.point(sample.center + normal * offset)
        let brushWidth = radius * (1 + abs(bend) * 0.052)
        return BrushSection(distance: distance, center: center,
                            flank: CGVector(dx: normal.x * brushWidth * space.unitX,
                                            dy: normal.y * brushWidth * space.unitY),
                            bend: bend)
    }

    // Midpoints join adjacent quadratic arcs with a common tangent. Keep
    // each piece's end vertices exact so wrapped pieces still meet.
    private static func addEdge<S: Sequence>(_ rows: S, to path: inout Path, move: Bool,
                                             point: (S.Element) -> CGPoint) {
        var iterator = rows.makeIterator()
        guard let first = iterator.next() else { return }
        var control = point(first)
        if move { path.move(to: control) } else { path.addLine(to: control) }
        while let row = iterator.next() {
            let next = point(row)
            let middle = CGPoint(x: (control.x + next.x) * 0.5, y: (control.y + next.y) * 0.5)
            path.addQuadCurve(to: middle, control: control)
            control = next
        }
        path.addLine(to: control)
    }

    private static func variation(_ distance: Double, seed: Int) -> Double {
        let start = Int(floor(distance))
        let t = distance - Double(start)
        let blend = t * t * (3 - 2 * t)
        let a = SnakeSurfaceGeometry.noise(start &+ seed)
        let b = SnakeSurfaceGeometry.noise(start &+ seed &+ 1)
        return a + (b - a) * blend
    }

    /// Long, tapered gaps read as brushwork at phone size. Keep the variation
    /// well below the trail's eight samples per cell, even at the fastest speed.
    private static func addDryEdges(to path: inout Path, along part: ArraySlice<BrushSection>,
                                    side: Double, length: Double) {
        let seed = side > 0 ? 234 : 871
        var outside: [CGPoint] = []
        addEdge(part, to: &path, move: true) { row in
            let s = row.distance
            let pull = variation(s * 1.13, seed: seed) + max(0, side * row.bend) * 0.21
            let fade = min(1, max(0, (s - 0.42) * 2), max(0, (length - s - 0.55) * 0.75))
            let opening = min(1, max(0, (pull - 0.52) * 2.4)) * fade
            let edge = 0.815 + variation(s * 1.52, seed: seed + 9) * 0.13
            outside.append(row.point(side * (edge + opening * 0.056)))
            return row.point(side * (edge - opening * 0.104))
        }
        addEdge(outside.reversed(), to: &path, move: false) { $0 }
        path.closeSubpath()
    }

    /// Bring this small continuous piece back from its unwrapped coordinates
    /// before asking the shared board geometry for any visible edge copies.
    private static func append(_ path: Path, in space: SnakeSurfaceGeometry, to output: inout Path) {
        guard !path.isEmpty else { return }
        let rect = path.boundingRect
        let dx = space.configuration.wrapsHorizontally ? -floor(rect.midX / space.size.width) * space.size.width : 0
        let dy = space.configuration.wrapsVertically ? -floor(rect.midY / space.size.height) * space.size.height : 0
        for copy in space.copies(intersecting: rect.offsetBy(dx: dx, dy: dy)) {
            output.addPath(path, transform: CGAffineTransform(translationX: dx + copy.width, y: dy + copy.height))
        }
    }
}
