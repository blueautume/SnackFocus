import Foundation

struct SnakeVisualPoint: Equatable, Sendable {
    let x: Double
    let y: Double

    static func + (lhs: Self, rhs: Self) -> Self { Self(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    static func - (lhs: Self, rhs: Self) -> Self { Self(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    static func * (lhs: Self, rhs: Double) -> Self { Self(x: lhs.x * rhs, y: lhs.y * rhs) }
    var length: Double { hypot(x, y) }
    var normalized: Self { length > 0.000_001 ? self * (1 / length) : Self(x: 1, y: 0) }
}

struct SnakeVisualSample: Sendable {
    let center: SnakeVisualPoint
    let radius: Double
    /// Logical path distance from the visible head, with one grid edge = one.
    let bodyPosition: Double
}

struct SnakeVisualFrame: Sendable {
    /// Logical anchors, before the stationary wave and the small head sway.
    let centers: [SnakeVisualPoint]
    let samples: [SnakeVisualSample]
    let headCenter: SnakeVisualPoint
    let headHeading: SnakeVisualPoint
    let motionDistance: Double
    var isEntering = false
}

/// Both ink palettes follow the same stationary wave and rounded trail.
enum SnakeVisualGeometry {
    static let waveLength = 2.0
    static let waveAmplitude = 0.16
    private static let samplesPerEdge = 8
    private static let bodyRadius = 0.26

    static func frame(configuration: SnakeConfiguration, snake: [GridCell], previousSnake: [GridCell],
                      progress: Double, completedMoves: Int = 0, reduceMotion: Bool = false,
                      nextCell: GridCell? = nil, entryProgress: Double? = nil,
                      entryEdge: SnakeEntryEdge = .left) -> SnakeVisualFrame {
        let p = reduceMotion ? 1 : min(1, max(0, progress))
        var centers = interpolate(snake: snake, previous: previousSnake, progress: p, configuration: configuration)
        let moving = snake != previousSnake && !previousSnake.isEmpty
            && snake.first.map { configuration.areNeighbors(previousSnake[0], $0) } == true
        let moves = max(0, completedMoves)
        let distance = moving ? max(0, Double(moves) - 1 + p) : Double(moves)
        // The ink brush can see one committed turn ahead. Include that control
        // point in the curve, never in the painted length or the wave phase.
        var cells = moving ? [snake[0]] + previousSnake : snake
        var lead = 0
        if let nextCell, cells.count > 1, configuration.areNeighbors(cells[0], nextCell), nextCell != cells[1] {
            cells.insert(nextCell, at: 0)
            lead = 1
        }
        var path = unwrap(cells, configuration: configuration)
        if (moving || lead > 0), let logicalHead = centers.first {
            let pathHead = moving ? path[lead + 1] * (1 - p) + path[lead] * p : path[lead]
            let delta = logicalHead - pathHead
            let translation = SnakeVisualPoint(
                x: configuration.wrapsHorizontally ? (delta.x / Double(configuration.columns)).rounded() * Double(configuration.columns) : 0,
                y: configuration.wrapsVertically ? (delta.y / Double(configuration.rows)).rounded() * Double(configuration.rows) : 0)
            path = path.map { $0 + translation }
        }
        let entering = (entryProgress ?? 1) < 1 && !moving && moves == 0 && snake.count > 1
        var start = moving ? 1 - p : 0
        let end: Double
        if entering, let entryProgress, let tail = path.last {
            // Extend the real starting trail behind the board. Advance a
            // constant-length window over it, keeping the ordinary ink phase
            // and lookahead right up to the first simulation step.
            let count = Double(snake.count)
            let travel = max(0, entryProgress) * count
            start = count - (reduceMotion ? ceil(travel) : travel)
            end = start + count - 1
            let step = entryEdge.inward
            let inward = SnakeVisualPoint(x: Double(step.x), y: Double(step.y))
            for i in 1...snake.count { path.append(tail - inward * Double(i)) }
            let first = lead + Int(floor(start))
            let fraction = start - floor(start)
            centers = snake.indices.map { i in
                let index = first + i
                return fraction == 0 ? path[index] : path[index] * (1 - fraction) + path[index + 1] * fraction
            }
        } else if moving {
            end = Double(previousSnake.count) - (snake.count > previousSnake.count ? 0 : p)
        } else {
            end = Double(max(0, snake.count - 1))
        }
        let swaySlope = reduceMotion || snake.count < 2 ? 0
            : -0.04 * 2 * .pi / waveLength * cos((start - Double(moves)) * 2 * .pi / waveLength)
        let trail = Trail(path: path, start: start + Double(lead), end: end + Double(lead), moves: moves + lead,
                          tail: centers.last ?? SnakeVisualPoint(x: 0, y: 0), reduceMotion: reduceMotion)
        let samples = trail.samples()
        return SnakeVisualFrame(centers: centers, samples: samples,
                                headCenter: samples.first?.center ?? SnakeVisualPoint(x: 0, y: 0),
                                headHeading: trail.curveHeading(swaySlope: swaySlope), motionDistance: distance,
                                isEntering: entering)
    }

    private static func shortest(_ value: Double, period: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: period)
        if result > period / 2 { result -= period }
        if result < -period / 2 { result += period }
        return result
    }

    private static func unwrap(_ cells: [GridCell], configuration: SnakeConfiguration) -> [SnakeVisualPoint] {
        var result: [SnakeVisualPoint] = []
        for cell in cells {
            let point = SnakeVisualPoint(x: Double(cell.x) + 0.5, y: Double(cell.y) + 0.5)
            if let last = result.last {
                result.append(SnakeVisualPoint(
                    x: configuration.wrapsHorizontally ? last.x + shortest(point.x - last.x, period: Double(configuration.columns)) : point.x,
                    y: configuration.wrapsVertically ? last.y + shortest(point.y - last.y, period: Double(configuration.rows)) : point.y))
            } else { result.append(point) }
        }
        return result
    }

    private static func interpolate(snake: [GridCell], previous: [GridCell], progress: Double,
                                    configuration: SnakeConfiguration) -> [SnakeVisualPoint] {
        var result: [SnakeVisualPoint] = []
        for (index, cell) in snake.enumerated() {
            let old = previous.indices.contains(index) ? previous[index] : (previous.last ?? cell)
            let dx = Double(cell.x - old.x), dy = Double(cell.y - old.y)
            let x = Double(old.x) + 0.5 + (configuration.wrapsHorizontally ? shortest(dx, period: Double(configuration.columns)) : dx) * progress
            let y = Double(old.y) + 0.5 + (configuration.wrapsVertically ? shortest(dy, period: Double(configuration.rows)) : dy) * progress
            if let last = result.last {
                result.append(SnakeVisualPoint(
                    x: configuration.wrapsHorizontally ? last.x + shortest(x - last.x, period: Double(configuration.columns)) : x,
                    y: configuration.wrapsVertically ? last.y + shortest(y - last.y, period: Double(configuration.rows)) : y))
            } else { result.append(SnakeVisualPoint(x: x, y: y)) }
        }
        return result
    }

    private struct Trail {
        private static let quietCornerCore = 0.50
        private static let fullWaveDistance = 1.38
        let path: [SnakeVisualPoint]
        let start: Double
        let end: Double
        let moves: Int
        let reduceMotion: Bool
        let tailCorrection: SnakeVisualPoint
        let taperLength: Double

        init(path: [SnakeVisualPoint], start: Double, end: Double, moves: Int,
             tail: SnakeVisualPoint, reduceMotion: Bool) {
            self.path = path
            self.start = start
            self.end = end
            self.moves = moves
            self.reduceMotion = reduceMotion
            tailCorrection = tail - Self.base(path: path, at: end).point
            taperLength = min(5, max(1.5, (end - start) * 0.45))
        }

        // Use a short chord on the same arc as the neck. It eases the change
        // of direction where the straight lane meets the circular portion.
        func curveHeading(swaySlope: Double) -> SnakeVisualPoint {
            let ahead = Self.base(path: path, at: start - 0.16).point
            let behind = Self.base(path: path, at: start + 0.16).point
            let forward = (ahead - behind).normalized
            let normal = SnakeVisualPoint(x: -forward.y, y: forward.x)
            return (forward + normal * (swaySlope * turnEnvelope(at: start))).normalized
        }

        /// Smooth the fixed controls before clipping. A grid edge retains its
        /// unit parameter even at bends; Euclidean arc length would drift.
        private static func base(path: [SnakeVisualPoint], at parameter: Double) -> (point: SnakeVisualPoint, backward: SnakeVisualPoint) {
            guard path.count > 1 else { return (path.first ?? SnakeVisualPoint(x: 0, y: 0), SnakeVisualPoint(x: -1, y: 0)) }
            let last = path.count - 1
            let u = min(Double(last), max(0, parameter))
            if u <= 0.5 { return (path[0] + (path[1] - path[0]) * u, (path[1] - path[0]).normalized) }
            if u >= Double(last) - 0.5 {
                return (path[last] + (path[last] - path[last - 1]) * (u - Double(last)),
                        (path[last] - path[last - 1]).normalized)
            }
            let index = min(last - 1, max(1, Int(floor(u + 0.5))))
            let incoming = path[index] - path[index - 1]
            let outgoing = path[index + 1] - path[index]
            if incoming == outgoing {
                return (path[index] + outgoing * (u - Double(index)), outgoing.normalized)
            }
            let control = path[index]
            let offset = u - Double(index)
            // A half-cell quarter circle leaves room for both sides of the
            // brush. Consecutive turns share their midpoint and tangent.
            let angle = (offset + 0.5) * (.pi / 2)
            let s = sin(angle), c = cos(angle)
            let point = control + incoming * ((s - 1) * 0.5) + outgoing * ((1 - c) * 0.5)
            return (point, incoming * c + outgoing * s)
        }

        /// Waves belong to the straight limbs of an elbow. Applying their full
        /// displacement while its normal rotates tilts alternate corners and
        /// pinches the inner material edge. This symmetric envelope leaves the
        /// same stationary wave untouched beyond the local turn neighborhood.
        private func turnEnvelope(at u: Double) -> Double {
            guard path.count > 2 else { return 1 }
            let nearest = Int(u.rounded())
            let first = max(1, nearest - 1)
            let last = min(path.count - 2, nearest + 1)
            guard first <= last else { return 1 }
            func smooth(_ value: Double) -> Double {
                let t = min(1, max(0, value))
                return t * t * (3 - 2 * t)
            }
            var envelope = 1.0
            for index in first...last {
                let incoming = path[index] - path[index - 1]
                let outgoing = path[index + 1] - path[index]
                guard incoming != outgoing else { continue }
                let distance = abs(u - Double(index))
                let wave = smooth((distance - Self.quietCornerCore) / (Self.fullWaveDistance - Self.quietCornerCore))
                // When a new turn becomes visible a cell ahead, fade its
                // influence in before reaching the arc, without a tick jump.
                if index == 1 && start > 1.5 {
                    envelope *= 1 - (1 - wave) * smooth((2 - start) * 2)
                } else {
                    envelope *= wave
                }
            }
            return envelope
        }

        private func sample(at u: Double) -> SnakeVisualSample {
            let s = max(0, u - start), remaining = max(0, end - u)
            let fixed = Self.base(path: path, at: u)
            let tailWeight = max(0, 1 - remaining / 0.75)
            let tailBlend = tailWeight * tailWeight
            var point = fixed.point + tailCorrection * tailBlend
            let normal = SnakeVisualPoint(x: fixed.backward.y, y: -fixed.backward.x)
            let headAmplitude = reduceMotion ? 0 : 0.04
            // Preserve the existing endpoint presentation and its tick-boundary
            // continuity. The protection falls away before the interior elbow.
            let cornerWave = turnEnvelope(at: u)
            let waveEnvelope = cornerWave + (1 - cornerWave) * tailBlend
            let amplitude = (headAmplitude + (waveAmplitude - headAmplitude) * min(1, s / 1.25))
                * min(1, 0.35 + remaining / 1.5) * waveEnvelope
            // u increments by one at the next logical move, as does moves.
            // Their difference fixes every middle wave to its world position.
            let phase = (u - Double(moves)) * 2 * .pi / waveLength
            point = point + normal * (amplitude * sin(phase))
            let radius = remaining >= taperLength ? bodyRadius
                : max(0.035, bodyRadius * pow(remaining / taperLength, 0.65))
            return SnakeVisualSample(center: point, radius: radius, bodyPosition: s)
        }

        func samples() -> [SnakeVisualSample] {
            guard !path.isEmpty else { return [] }
            guard end > start else { return [sample(at: start)] }
            var result = [sample(at: start)]
            // Sampling stays on the full trail's fixed lattice, rather than
            // sliding with the clipped head and making the outer pixels flicker.
            let first = Int(floor(start * Double(samplesPerEdge))) + 1
            let last = Int(ceil(end * Double(samplesPerEdge))) - 1
            if first <= last {
                for index in first...last { result.append(sample(at: Double(index) / Double(samplesPerEdge))) }
            }
            result.append(sample(at: end))
            return result
        }
    }
}
