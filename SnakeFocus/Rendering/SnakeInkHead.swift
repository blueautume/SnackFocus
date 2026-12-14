import SwiftUI

extension SnakeInkSurface {
    // Both eyes flank the dorsal midline. The rear of the right-facing print
    // feathers into the brush so the head and neck turn as one stroke.
    private static let blackHead = headPrint(.light)
    private static let whiteHead = headPrint(.dark)

    private static func headPrint(_ theme: SnakeTheme) -> Image? {
        InkBrushTexture.printImage(named: "InkBrushHead", theme: theme).map {
            Image(decorative: $0, scale: 1).interpolation(.high)
        }
    }

    func drawInkHead(in context: inout GraphicsContext, underprint: Bool = false) {
        guard let image = theme == .dark || underprint ? Self.whiteHead : Self.blackHead else { return }
        let forward = space.frame.headHeading
        let origin = space.point(space.normalized(space.frame.headCenter))
        var transform = CGAffineTransform(a: forward.x * space.unitX, b: forward.y * space.unitY,
                                          c: -forward.y * space.unitX, d: forward.x * space.unitY,
                                          tx: origin.x, ty: origin.y)
        if underprint { transform = transform.scaledBy(x: 1.08, y: 1.11) }
        // One cell spans 256 print pixels. The neck centerline meets the
        // head anchor at (154, 88), with the snout 0.44 cells farther forward.
        let rect = CGRect(x: -154.0 / 256, y: -0.375, width: 288.0 / 256, height: 0.75)
        for offset in space.copies(intersecting: rect.applying(transform)) {
            var face = context
            face.translateBy(x: offset.width, y: offset.height)
            face.concatenate(transform)
            face.clip(to: Self.headMask)
            face.draw(image, in: rect)
            if underprint { continue }
            drawFeatures(in: face)
            face.scaleBy(x: 1, y: -1)
            drawFeatures(in: face)
        }
    }

    // Round the trailing corners of the print. At a tight elbow its straight
    // neck would otherwise stick out beyond the bending brush like a fin.
    private static let headMask = Path { path in
        path.move(to: CGPoint(x: 0.53, y: -0.38))
        path.addLine(to: CGPoint(x: -0.04, y: -0.38))
        path.addCurve(to: CGPoint(x: -0.46, y: 0),
                      control1: CGPoint(x: -0.24, y: -0.38),
                      control2: CGPoint(x: -0.46, y: -0.14))
        path.addCurve(to: CGPoint(x: -0.04, y: 0.38),
                      control1: CGPoint(x: -0.46, y: 0.14),
                      control2: CGPoint(x: -0.24, y: 0.38))
        path.addLine(to: CGPoint(x: 0.53, y: 0.38))
        path.closeSubpath()
    }

    // A tapered corner toward the neck and a rounder lid over the pupil.
    // The two lids have different arcs even though the *pair* is mirrored.
    private static let eye = Path { path in
        path.move(to: CGPoint(x: -0.043, y: 0.190))
        path.addCurve(to: CGPoint(x: 0.138, y: 0.239),
                      control1: CGPoint(x: 0.009, y: 0.250),
                      control2: CGPoint(x: 0.086, y: 0.255))
        path.addCurve(to: CGPoint(x: 0.211, y: 0.145),
                      control1: CGPoint(x: 0.189, y: 0.225),
                      control2: CGPoint(x: 0.215, y: 0.188))
        path.addCurve(to: CGPoint(x: 0.118, y: 0.076),
                      control1: CGPoint(x: 0.207, y: 0.096),
                      control2: CGPoint(x: 0.166, y: 0.071))
        path.addCurve(to: CGPoint(x: -0.043, y: 0.190),
                      control1: CGPoint(x: 0.031, y: 0.082),
                      control2: CGPoint(x: -0.011, y: 0.134))
        path.closeSubpath()
    }

    private func drawFeatures(in face: GraphicsContext) {
        var context = face
        let ink = Color(red: 0.055, green: 0.047, blue: 0.038)
        let paper = Color(red: 1, green: 0.976, blue: 0.905)
        if theme == .dark {
            // Restore the dark nostril over its light imprint.
            context.fill(Path(ellipseIn: CGRect(x: 0.363, y: 0.046, width: 0.028, height: 0.035)),
                         with: .color(ink))
        }
        context.translateBy(x: 0.042, y: 0)
        context.scaleBy(x: 0.96, y: 0.96)
        context.stroke(Self.eye, with: .color(ink), style: StrokeStyle(lineWidth: theme == .dark ? 0.043 : 0.029,
                                                                      lineJoin: .round))
        context.fill(Self.eye, with: .color(paper))
        var iris = context
        iris.clip(to: Self.eye)
        // Leave a sliver of paper at the snout end of each eye.
        iris.fill(Path(ellipseIn: CGRect(x: 0.044, y: 0.078, width: 0.151, height: 0.151)),
                  with: .color(ink))
        iris.fill(Path(ellipseIn: CGRect(x: 0.119, y: 0.155, width: 0.039, height: 0.039)),
                  with: .color(paper))
    }
}
