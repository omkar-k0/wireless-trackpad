import TrackpadCore
import UIKit

/// The touch surface. Every coalesced touch goes through the pipeline;
/// predicted touches are never read. The drawn surface sits exactly inside the
/// gesture recognizer's edge margin, so what looks touchable is what responds.
final class PadView: UIView {
    static let edgeMargin = CGFloat(GestureSettings().edgeMargin)
    static let touchDiameter: CGFloat = 56

    var onGestures: (([Gesture]) -> Void)?
    private var pipeline = PadTouchPipeline(size: .zero)
    private(set) var theme = PadTheme.graphite
    /// Drawn only; touches land on the pad view itself.
    let surface = UIView()
    private var circles: [ObjectIdentifier: CALayer] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        accessibilityIdentifier = "pad"
        surface.isUserInteractionEnabled = false
        surface.layer.cornerCurve = .continuous
        surface.accessibilityIdentifier = "padSurface"
        addSubview(surface)
        apply(theme)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func apply(_ theme: PadTheme) {
        self.theme = theme
        backgroundColor = theme.backdrop.uiColor
        surface.backgroundColor = theme.surface.uiColor
        surface.layer.borderColor = theme.border.uiColor.cgColor
        surface.layer.borderWidth = theme.borderWidth
        surface.layer.cornerRadius = theme.cornerRadius
        if !theme.showsTouches { clearCircles() }
        for layer in circles.values { style(layer) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        surface.frame = bounds.insetBy(dx: Self.edgeMargin, dy: Self.edgeMargin)
        pipeline.resize(bounds.size)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { feed(.began, touches, event) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { feed(.moved, touches, event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { feed(.ended, touches, event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { feed(.cancelled, touches, event) }

    private func feed(_ phase: TouchPhase, _ touches: Set<UITouch>, _ event: UIEvent?) {
        let tracks = touches.map { touch -> TouchTrack in
            let samples = event?.coalescedTouches(for: touch) ?? [touch]
            return TouchTrack(finger: ObjectIdentifier(touch), points: samples.map {
                let p = $0.location(in: self)
                return TouchTrack.Point(x: Double(p.x), y: Double(p.y), t: $0.timestamp)
            })
        }
        let gestures = pipeline.handle(phase, tracks)
        onGestures?(gestures)
        if theme.showsTouches { showCircles(phase, touches) }
    }

    // MARK: Touch circles

    private func showCircles(_ phase: TouchPhase, _ touches: Set<UITouch>) {
        // Positions follow the finger with no implicit 0.25 s animation lag.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for touch in touches {
            let id = ObjectIdentifier(touch)
            switch phase {
            case .began, .moved:
                let p = touch.location(in: self)
                // Same rule as the recognizer: a touch starting in the margin does nothing, so it gets no circle.
                if circles[id] == nil {
                    guard phase == .began, surface.frame.contains(p) else { continue }
                    let layer = CALayer()
                    layer.bounds = CGRect(x: 0, y: 0, width: Self.touchDiameter, height: Self.touchDiameter)
                    layer.cornerRadius = Self.touchDiameter / 2
                    style(layer)
                    self.layer.addSublayer(layer)
                    circles[id] = layer
                }
                circles[id]?.position = p
            case .ended, .cancelled:
                circles.removeValue(forKey: id)?.removeFromSuperlayer()
            }
        }
        CATransaction.commit()
    }

    private func style(_ layer: CALayer) {
        layer.backgroundColor = theme.accent.uiColor.withAlphaComponent(0.22).cgColor
        layer.borderColor = theme.accent.uiColor.withAlphaComponent(0.7).cgColor
        layer.borderWidth = 1.5
    }

    private func clearCircles() {
        circles.values.forEach { $0.removeFromSuperlayer() }
        circles.removeAll()
    }
}
