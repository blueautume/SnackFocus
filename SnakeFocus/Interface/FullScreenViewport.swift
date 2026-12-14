import SwiftUI
import UIKit

struct FullScreenViewport: Equatable {
    let cutout: SnakeScreenCutout
    let isTablet: Bool
    let windowSize: CGSize
    private let orientation: UIInterfaceOrientation

    init(cutout: SnakeScreenCutout = .none, orientation: UIInterfaceOrientation = .portrait,
         isTablet: Bool = false, windowSize: CGSize = .zero) {
        self.cutout = cutout
        self.orientation = orientation
        self.isTablet = isTablet
        self.windowSize = windowSize
    }

    var configuration: SnakeConfiguration {
        SnakeFullScreenLayout(viewport: windowSize, isTablet: isTablet, cutout: cutout).configuration
    }

    // The grid edge that appears on the left of the window at game start.
    func entryEdge(in size: CGSize) -> SnakeEntryEdge {
        if isTablet {
            // An iPad window can be portrait-shaped on a landscape display.
            return SnakeFullScreenLayout.rotatesBoard(in: size) ? .bottom : .left
        }
        switch orientation {
        case .landscapeLeft: return .bottom
        case .landscapeRight: return .top
        case .portraitUpsideDown: return .right
        default: return .left
        }
    }

    func rotation(in size: CGSize) -> Angle {
        switch entryEdge(in: size) {
        case .bottom: return .degrees(90)
        case .top: return .degrees(-90)
        case .right: return .degrees(180)
        case .left: return .zero
        }
    }

    func boardSize(in size: CGSize, configuration: SnakeConfiguration) -> CGSize {
        if isTablet {
            return SnakeFullScreenLayout.boardSize(in: size, configuration: configuration)
        }
        return orientation.isLandscape ? CGSize(width: size.height, height: size.width) : size
    }
}

/// Observe the containing window so a stage change, SwiftUI's own safe-area
/// modifiers, or another open scene cannot alter which display we measure.
struct FullScreenViewportProbe: UIViewRepresentable {
    var onChange: (FullScreenViewport) -> Void

    func makeUIView(context: Context) -> ViewportView {
        let view = ViewportView()
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }

    func updateUIView(_ view: ViewportView, context: Context) {
        view.onChange = onChange
        view.reportChanges()
    }

    final class ViewportView: UIView {
        var onChange: ((FullScreenViewport) -> Void)?
        private var lastViewport: FullScreenViewport?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { lastViewport = nil }
            reportChanges()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            reportChanges()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            reportChanges()
        }

        func reportChanges() {
            guard let window, let orientation = window.windowScene?.effectiveGeometry.interfaceOrientation,
                  orientation != .unknown else { return }
            let cutout = Self.inferCutout(in: window, orientation: orientation)
            let viewport = FullScreenViewport(cutout: cutout, orientation: orientation,
                                              isTablet: window.traitCollection.userInterfaceIdiom == .pad,
                                              windowSize: window.bounds.size)
            guard viewport != lastViewport else { return }
            lastViewport = viewport
            // Defer mutations of SwiftUI state until the current view update has ended.
            Task { @MainActor [weak self] in
                guard let self, self.lastViewport == viewport else { return }
                self.onChange?(viewport)
            }
        }

        private static func inferCutout(in window: UIWindow, orientation: UIInterfaceOrientation) -> SnakeScreenCutout {
            guard window.traitCollection.userInterfaceIdiom == .phone else { return .none }
            let insets = window.safeAreaInsets
            let cameraEdge: CGFloat
            switch orientation {
            case .landscapeLeft: cameraEdge = insets.right
            case .landscapeRight: cameraEdge = insets.left
            case .portraitUpsideDown: cameraEdge = insets.bottom
            default:
                // A home-button phone can have a tall status bar. Require the
                // opposite home-indicator inset when measuring the portrait top.
                guard insets.bottom >= 20 else { return .none }
                cameraEdge = insets.top
            }
            // UIKit has no public sensor-housing frame. These thresholds infer
            // a coarse obstacle from the camera-side inset on current phones.
            if cameraEdge >= 54 { return .island }
            return cameraEdge >= 40 ? .notch : .none
        }
    }
}
