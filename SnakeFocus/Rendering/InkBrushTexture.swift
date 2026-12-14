import ImageIO
import SwiftUI

/// Warp pigment sampled from the approved painting between successive body cross-sections.
enum InkBrushTexture {
    struct Row {
        let distance: Double
        let back: CGPoint
        let flank: CGPoint

        fileprivate func inPixels(at scale: CGFloat) -> Row {
            let dx = (flank.x - back.x) * scale, dy = (flank.y - back.y) * scale
            // Cover the antialiased outer contour; the existing vector clip supplies its final edge.
            let bleed = 0.75 / max(1, hypot(dx, dy))
            return Row(distance: distance,
                       back: CGPoint(x: back.x * scale - dx * bleed, y: back.y * scale - dy * bleed),
                       flank: CGPoint(x: flank.x * scale + dx * bleed, y: flank.y * scale + dy * bleed))
        }
    }

    private static let span = 4.5
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let blackInk = load(.light)
    private static let whiteInk = load(.dark)

    /// Translate the original pigment density into pearl and slate once per
    /// print. Work in premultiplied RGB to preserve the translucent bristles.
    static func printImage(named name: String, theme: SnakeTheme) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        guard theme == .dark else { return image }
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Int(pixels[i + 3])
            let wash = (Int(pixels[i]) + 2 * Int(pixels[i + 1]) + Int(pixels[i + 2])) / 4
            pixels[i] = UInt8(clamping: min(alpha, (alpha * 105 - wash * 111) / 100))
            pixels[i + 1] = UInt8(clamping: min(alpha, (alpha * 104 - wash * 99) / 100))
            pixels[i + 2] = UInt8(clamping: min(alpha, (alpha * 101 - wash * 84) / 100))
        }
        return context.makeImage()
    }

    private struct Level {
        let width: Int
        let height: Int
        let texels: [UInt64]

        init?(image: CGImage, width: Int, height: Int) {
            var rgba = [UInt8](repeating: 0, count: width * height * 4)
            let decoded = rgba.withUnsafeMutableBytes { storage in
                guard let context = CGContext(data: storage.baseAddress, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard decoded else { return nil }
            self.width = width
            self.height = height
            // Mirror alternate repeats in advance. A one-texel gutter on both axes
            // makes bilinear sampling continuous through the last column and last row.
            let stride = 2 * width + 1
            var pixels = [UInt64](repeating: 0, count: stride * (height + 1))
            for y in 0...height {
                let sourceRow = min(y, height - 1) * width
                let destination = y * stride
                for x in 0..<width {
                    let source = (sourceRow + x) * 4
                    let value = UInt64(rgba[source]) | UInt64(rgba[source + 1]) << 16 | UInt64(rgba[source + 2]) << 32
                    pixels[destination + x] = value
                    pixels[destination + 2 * width - 1 - x] = value
                }
                pixels[destination + 2 * width] = pixels[destination]
            }
            texels = pixels
        }
    }

    private static func load(_ theme: SnakeTheme) -> [Level] {
        guard let image = printImage(named: "InkBrushSample", theme: theme) else { return [] }
        // A power-of-two horizontal period allows constant-time wrapping in the sampler.
        var width = 1
        while width * 2 <= image.width { width *= 2 }
        var height = image.height
        var levels: [Level] = []
        while width > 0, height > 0 {
            guard let level = Level(image: image, width: width, height: height) else { break }
            levels.append(level)
            width /= 2
            height /= 2
        }
        return levels
    }

    private struct Quad {
        let a: Row
        let b: Row
        let offset: CGPoint

        func draw(in target: InkTarget, origin: CGPoint, mip: InkMip) {
            func vertex(_ point: CGPoint, on row: Row, v: Double) -> InkVertex {
                InkVertex(x: point.x + offset.x - origin.x, y: point.y + offset.y - origin.y,
                          u: row.distance / span * Double(mip.width), v: v)
            }
            let backA = vertex(a.back, on: a, v: 0), backB = vertex(b.back, on: b, v: 0)
            let flankA = vertex(a.flank, on: a, v: Double(mip.height - 1))
            let flankB = vertex(b.flank, on: b, v: Double(mip.height - 1))
            InkRasterQuad(target, mip, backA, flankA, backB, flankB)
        }
    }

    private static func visibleMesh(rows: [Row], period: CGSize, scale: CGFloat,
                                    wrapsX: Bool, wrapsY: Bool) -> (quads: [Quad], bounds: CGRect) {
        let canvas = CGRect(x: 0, y: 0, width: ceil(period.width), height: ceil(period.height))
        var quads: [Quad] = [], bounds = CGRect.null
        quads.reserveCapacity(rows.count)
        var a = rows[0].inPixels(at: scale)
        for row in rows.dropFirst() {
            let b = row.inPixels(at: scale)
            let left = min(a.back.x, a.flank.x, b.back.x, b.flank.x)
            let right = max(a.back.x, a.flank.x, b.back.x, b.flank.x)
            let top = min(a.back.y, a.flank.y, b.back.y, b.flank.y)
            let bottom = max(a.back.y, a.flank.y, b.back.y, b.flank.y)
            let rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            let minX = wrapsX ? Int(ceil(-right / period.width)) : 0
            let maxX = wrapsX ? Int(floor((canvas.width - left) / period.width)) : 0
            let minY = wrapsY ? Int(ceil(-bottom / period.height)) : 0
            let maxY = wrapsY ? Int(floor((canvas.height - top) / period.height)) : 0
            if minX <= maxX, minY <= maxY {
                for y in minY...maxY {
                    for x in minX...maxX {
                        let offset = CGPoint(x: Double(x) * period.width, y: Double(y) * period.height)
                        let visible = rect.offsetBy(dx: offset.x, dy: offset.y).intersection(canvas)
                        guard !visible.isEmpty else { continue }
                        bounds = bounds.union(visible.integral)
                        quads.append(Quad(a: a, b: b, offset: offset))
                    }
                }
            }
            a = b
        }
        return (quads, bounds)
    }

    static func paint(rows: [Row], theme: SnakeTheme, size: CGSize, displayScale: CGFloat, unit: CGFloat, wrapsX: Bool,
                      wrapsY: Bool, into context: inout GraphicsContext) {
        let atlas = theme == .dark ? whiteInk : blackInk
        guard rows.count > 1, let source = atlas.first, size.width > 0, size.height > 0, displayScale > 0 else { return }
        // The pigment moves with the snake. Pick one filtered print for the
        // whole board so bends and partial end segments cannot switch levels.
        let bodyPixels = max(1, unit * displayScale * 0.52)
        let reduction = max(1, CGFloat(source.height) / bodyPixels)
        let level = atlas[min(atlas.count - 1, Int(log2(reduction).rounded()))]
        let period = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        let mesh = visibleMesh(rows: rows, period: period, scale: displayScale, wrapsX: wrapsX, wrapsY: wrapsY)
        guard !mesh.bounds.isNull else { return }
        let width = Int(mesh.bounds.width), height = Int(mesh.bounds.height)
        var data = Data(count: width * height * 4)
        data.withUnsafeMutableBytes { raw in
            let target = InkTarget(pixels: raw.bindMemory(to: UInt32.self).baseAddress,
                                   width: Int32(width), height: Int32(height))
            level.texels.withUnsafeBufferPointer { buffer in
                let mip = InkMip(texels: buffer.baseAddress, width: Int32(level.width), height: Int32(level.height))
                for quad in mesh.quads {
                    quad.draw(in: target, origin: mesh.bounds.origin, mip: mip)
                }
            }
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: colorSpace,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                                    .union(.byteOrder32Big), provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { return }
        let destination = mesh.bounds.applying(CGAffineTransform(scaleX: 1 / displayScale, y: 1 / displayScale))
        context.draw(Image(decorative: image, scale: displayScale, orientation: .up), in: destination)
    }
}
