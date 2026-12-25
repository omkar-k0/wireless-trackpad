import CoreGraphics
import Foundation
import TrackpadCore

/// One finger's samples from a single UIKit touch callback: the coalesced
/// touches in order (never predicted ones), in pad points.
struct TouchTrack {
    struct Point: Equatable { var x: Double; var y: Double; var t: TimeInterval }
    var finger: AnyHashable
    var points: [Point]
}

/// Turns UIKit touch callbacks into gestures. Kept free of UITouch so recorded
/// traces can be replayed in tests exactly as the pad view feeds them.
struct PadTouchPipeline {
    private var recognizer: GestureRecognizer
    private var ids: [AnyHashable: Int] = [:]
    private var nextId = 1

    init(size: CGSize) {
        recognizer = GestureRecognizer(width: Double(size.width), height: Double(size.height))
    }

    mutating func resize(_ size: CGSize) {
        recognizer.bounds = (Double(size.width), Double(size.height))
    }

    /// `phase` is the callback's phase. Coalesced samples before the last one
    /// are intermediate positions, so only the first sample of a `began`
    /// callback begins and only the last sample of an `ended` / `cancelled`
    /// callback lifts; everything in between is a move.
    mutating func handle(_ phase: TouchPhase, _ tracks: [TouchTrack]) -> [Gesture] {
        var out: [Gesture] = []
        for track in tracks {
            for (i, p) in track.points.enumerated() {
                let isFirst = i == 0, isLast = i == track.points.count - 1
                let samplePhase: TouchPhase
                switch phase {
                case .began: samplePhase = isFirst ? .began : .moved
                case .moved: samplePhase = .moved
                case .ended, .cancelled: samplePhase = isLast ? phase : .moved
                }
                if samplePhase == .began {
                    ids[track.finger] = nextId
                    nextId += 1
                }
                guard let id = ids[track.finger] else { continue }
                // The recognizer reads no movement from a lift sample, but UIKit's
                // final position can differ from the last move; feed it as a move
                // first so that distance reaches the Mac and counts against tap slop.
                if samplePhase == .ended || samplePhase == .cancelled {
                    out += recognizer.feed(TouchSample(id: id, x: p.x, y: p.y, phase: .moved, t: p.t))
                }
                out += recognizer.feed(TouchSample(id: id, x: p.x, y: p.y, phase: samplePhase, t: p.t))
                if samplePhase == .ended || samplePhase == .cancelled { ids[track.finger] = nil }
            }
        }
        return out
    }
}
