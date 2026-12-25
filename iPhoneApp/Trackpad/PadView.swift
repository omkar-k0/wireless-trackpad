import TrackpadCore
import UIKit

/// The black touch surface. Every coalesced touch goes through the pipeline;
/// predicted touches are never read.
final class PadView: UIView {
    var onGestures: (([Gesture]) -> Void)?
    private var pipeline = PadTouchPipeline(size: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = true
        accessibilityIdentifier = "pad"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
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
    }
}
