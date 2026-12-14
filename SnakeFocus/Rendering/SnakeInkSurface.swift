import SwiftUI

extension SnakeTheme {
    var colors: SnakeThemeColors {
        if self == .dark {
            return SnakeThemeColors(
                background: Color(red: 0.066, green: 0.085, blue: 0.094),
                ink: Color(red: 0.923, green: 0.912, blue: 0.853),
                snake: Color(red: 0.929, green: 0.933, blue: 0.914),
                food: Color(red: 1.00, green: 0.48, blue: 0.32),
                wall: Color(red: 0.389, green: 0.452, blue: 0.462),
                outline: Color(red: 0.78, green: 0.82, blue: 0.80).opacity(0.33))
        }
        return SnakeThemeColors(
            background: Color(red: 0.955, green: 0.933, blue: 0.879),
            ink: Color(red: 0.22, green: 0.22, blue: 0.19),
            snake: Color(red: 0.126, green: 0.113, blue: 0.096),
            food: Color(red: 0.76, green: 0.205, blue: 0.125),
            wall: Color(red: 0.51, green: 0.51, blue: 0.45),
            outline: Color(red: 0.42, green: 0.42, blue: 0.36).opacity(0.30))
    }
}

struct SnakeInkSurface {
    let space: SnakeSurfaceGeometry
    let theme: SnakeTheme
    let time: Double
    let reduceMotion: Bool
    var immersion: Double = 0

    private var colors: SnakeThemeColors { theme.colors }

    func drawBackground(in context: inout GraphicsContext) {
        guard immersion < 1 else {
            context.fill(Path(space.bounds), with: .color(.black))
            return
        }
        context.fill(Path(space.bounds), with: .color(colors.background))
        let wash = theme == .dark
            ? [Color(red: 0.23, green: 0.30, blue: 0.30).opacity(0.19), Color.black.opacity(0.25)]
            : [Color(red: 1, green: 0.99, blue: 0.95).opacity(0.31),
               Color(red: 0.64, green: 0.56, blue: 0.40).opacity(0.025)]
        context.fill(Path(space.bounds), with: .radialGradient(
            Gradient(colors: wash),
            center: CGPoint(x: space.size.width * 0.25, y: space.size.height * 0.18),
            startRadius: 0, endRadius: max(space.size.width, space.size.height)))

        var darkFibers = Path(), lightFibers = Path(), pores = Path()
        let pitch: CGFloat = 13
        let columns = max(1, Int(ceil(space.size.width / pitch)))
        let rows = max(1, Int(ceil(space.size.height / pitch)))
        for row in 0..<rows {
            for column in 0..<columns {
                let seed = column &* 73_856_093 ^ row &* 19_349_663
                let x = CGFloat(column) * pitch + CGFloat(noise(seed)) * pitch
                let y = CGFloat(row) * pitch + CGFloat(noise(seed &+ 17)) * pitch
                let length = CGFloat(0.8 + noise(seed &+ 29) * 3.6)
                let end = CGPoint(x: x + length, y: y + CGFloat(noise(seed &+ 43) - 0.5) * 1.6)
                if (row + column).isMultiple(of: 3) {
                    lightFibers.move(to: CGPoint(x: x, y: y))
                    lightFibers.addQuadCurve(to: end, control: CGPoint(x: x + length * 0.55, y: y + 0.6))
                } else {
                    darkFibers.move(to: CGPoint(x: x, y: y))
                    darkFibers.addLine(to: end)
                }
                if seed.isMultiple(of: 4) {
                    let width = CGFloat(0.25 + noise(seed &+ 71) * 0.55)
                    pores.addEllipse(in: CGRect(x: x + 3, y: y + 2, width: width, height: width * 0.58))
                }
            }
        }
        let fiber = theme == .dark ? Color.black.opacity(0.30) : colors.ink.opacity(0.045)
        context.stroke(darkFibers, with: .color(fiber), lineWidth: 0.45)
        context.stroke(lightFibers, with: .color(Color.white.opacity(theme == .dark ? 0.06 : 0.34)), lineWidth: 0.55)
        context.fill(pores, with: .color(colors.ink.opacity(0.035)))
        if immersion > 0 {
            context.fill(Path(space.bounds), with: .color(.black.opacity(immersion)))
        }
    }

    func drawWalls(in context: inout GraphicsContext) {
        var washes = [Path(), Path(), Path()]
        var borders = Path(), seams = Path(), mineralGrain = Path()
        for wall in space.configuration.walls {
            let seed = wall.x * 811 + wall.y * 1237
            let rect = CGRect(x: CGFloat(wall.x) * space.unitX, y: CGFloat(wall.y) * space.unitY,
                              width: space.unitX, height: space.unitY)
            washes[seed % washes.count].addRect(rect)
            let edge = max(0.45, space.unit * 0.025)
            borders.addRect(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: edge))
            if wall.x.isMultiple(of: 2) {
                borders.addRect(CGRect(x: rect.minX, y: rect.minY, width: edge, height: rect.height))
            }
            seams.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            seams.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            seams.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            for index in 0..<2 {
                let x = rect.minX + CGFloat(0.12 + noise(seed + index * 37) * 0.66) * rect.width
                let y = rect.minY + CGFloat(0.16 + noise(seed + index * 53 + 1) * 0.65) * rect.height
                mineralGrain.move(to: CGPoint(x: x, y: y))
                mineralGrain.addLine(to: CGPoint(x: min(rect.maxX - edge, x + space.unit * 0.13),
                                                 y: y + space.unit * 0.012))
            }
        }
        for index in washes.indices {
            context.fill(washes[index], with: .color(colors.wall.opacity(0.68 + Double(index) * 0.07)))
        }
        context.fill(borders, with: .color(colors.ink.opacity(0.12)))
        context.stroke(seams, with: .color(colors.background.opacity(0.28)), lineWidth: max(0.4, space.unit * 0.018))
        context.stroke(mineralGrain, with: .color(colors.background.opacity(0.19)), lineWidth: max(0.35, space.unit * 0.014))
    }

    func drawSnake(in context: inout GraphicsContext) {
        guard !space.frame.samples.isEmpty, space.unit > 0 else { return }
        // Preserve black pigment on black paper. A slightly broader, tapered
        // underprint follows the same brush, without blur or a glowing halo.
        let underprint = theme == .light ? max(0, (immersion - 0.45) / 0.55) : 0
        let brush = InkBrush(space: space, underprint: underprint > 0)
        if underprint > 0 {
            var base = context
            base.opacity = 0.62 * underprint
            base.fill(brush.underprint, with: .color(colors.background))
            drawInkHead(in: &base, underprint: true)
        }
        var paint = context
        paint.clip(to: brush.outline)
        paint.fill(Path(space.bounds), with: .color(colors.snake))
        brush.drawPigment(theme, in: &paint)
        // A hard cut to paper makes a thin bristle blink as it crosses pixels.
        // Let more ink remain in the dry stroke on a small board.
        let paperAmount = min(1, max(0.32, space.unit * space.displayScale / 125))
        paint.fill(brush.drySplits, with: .color(colors.background.opacity(paperAmount)))
        drawInkHead(in: &context)
    }

    func drawFood(_ cell: GridCell, in context: inout GraphicsContext) {
        let center = space.point(SnakeVisualPoint(x: Double(cell.x) + 0.5, y: Double(cell.y) + 0.5))
        let breathing = reduceMotion ? 0 : 0.5 - 0.5 * cos(time * 2 * .pi / 1.4)
        let radius = space.unit * CGFloat(0.245 + (breathing - (reduceMotion ? 0 : 0.5)) * 0.018)
        func p(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + CGFloat(x) * radius, y: center.y + CGFloat(y) * radius)
        }
        let seed = cell.x * 331 + cell.y * 977
        let seal = space.polygon([p(-0.89, -0.91), p(-0.10, -1), p(0.93, -0.88), p(1, -0.03),
                                  p(0.91, 0.95), p(0.12, 1), p(-0.96, 0.90), p(-1, 0.08)])
        let cellBounds = CGRect(x: CGFloat(cell.x) * space.unitX, y: CGFloat(cell.y) * space.unitY,
                                width: space.unitX, height: space.unitY)
        var mineral = context
        // Diffusion stays within the food's actual cell, even at a screen seam.
        mineral.clip(to: Path(cellBounds))
        if immersion < 1 {
            mineral.drawLayer { layer in
                layer.addFilter(.shadow(color: colors.food.opacity(0.20 * (1 - immersion)), radius: space.unit * 0.042))
                layer.fill(seal, with: .color(colors.food))
            }
        }
        mineral.fill(seal, with: .linearGradient(
            Gradient(colors: [colors.food, cinnabarPool]), startPoint: p(-1, -1), endPoint: p(1, 1)))
        var surface = mineral
        surface.clip(to: seal)
        var pigment = Path(), pores = Path()
        for index in 0..<31 {
            let x = -0.96 + noise(seed + index * 17) * 1.92
            let y = -0.96 + noise(seed + index * 29 + 3) * 1.92
            let spot = p(x, y)
            let width = space.unit * CGFloat(0.008 + noise(seed + index * 43 + 5) * 0.018)
            let rect = CGRect(x: spot.x, y: spot.y, width: width, height: width * 0.65)
            if index.isMultiple(of: 3) { pores.addEllipse(in: rect) }
            else { pigment.addEllipse(in: rect) }
        }
        surface.fill(pigment, with: .color(cinnabarPool.opacity(0.46)))
        surface.fill(pores, with: .color(colors.background.opacity(0.54)))
        var sealCut = Path()
        sealCut.move(to: p(-0.45, 0.40))
        sealCut.addLine(to: p(-0.47, -0.42))
        sealCut.addQuadCurve(to: p(0.39, -0.44), control: p(-0.02, -0.52))
        sealCut.move(to: p(0.37, -0.08))
        sealCut.addLine(to: p(0.40, 0.43))
        sealCut.addLine(to: p(-0.04, 0.46))
        surface.stroke(sealCut, with: .color(colors.background.opacity(0.75)),
                       style: StrokeStyle(lineWidth: space.unit * 0.030, lineCap: .round, lineJoin: .round))
        surface.fill(Path(ellipseIn: CGRect(x: p(-0.05, -0.04).x, y: p(-0.05, -0.04).y,
                                            width: space.unit * 0.044, height: space.unit * 0.037)),
                     with: .color(colors.background.opacity(0.62)))
    }

    private var cinnabarPool: Color {
        theme == .dark ? Color(red: 0.88, green: 0.238, blue: 0.153)
                       : Color(red: 0.61, green: 0.125, blue: 0.075)
    }

    private func noise(_ seed: Int) -> Double { SnakeSurfaceGeometry.noise(seed) }
}
