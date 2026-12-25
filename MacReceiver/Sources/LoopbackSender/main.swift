import CryptoKit
import Foundation
import ReceiverKit
import TrackpadCore

// Plays the phone's part over real UDP: pairs with an invite URL, runs the
// handshake, then sends a scripted P0 gesture sequence made by the same
// GestureRecognizer and InputComposer the iPhone app uses.
setvbuf(stdout, nil, _IOLBF, 0)

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data("loopback-sender: \(msg)\n".utf8))
    exit(1)
}

var inviteURL: String?
var hostOverride: String?
var name = "Loopback Sender"
var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    switch a {
    case "--invite": inviteURL = args.next()
    case "--host": hostOverride = args.next()
    case "--name": name = args.next() ?? name
    default: fail("usage: LoopbackSender --invite <wtrackpad://pair?d=...> [--host H] [--name N]")
    }
}
guard let url = inviteURL, let invite = PairingInvite.parse(url) else { fail("missing or invalid --invite") }
let host = hostOverride ?? invite.host
let socket: PlainUDPSocket
let session: SenderSession
do {
    socket = try PlainUDPSocket(host: host, port: invite.port)
    session = try SenderSession(phoneKey: PrivateKey(), macKey: invite.key)
} catch { fail("\(error)") }

func log(_ s: String) { print("SENDER \(s)") }

// MARK: Pair and handshake

log("pair-request to \(host):\(invite.port) as \"\(name)\" (Mac \"\(invite.name)\")")
try! socket.send(session.pairRequest(invite: invite, phoneName: name))
guard let accept = socket.receive(timeout: 60), session.isPairAccepted(accept, invite: invite) else { fail("pairing not accepted") }
log("pair-accepted")

var welcomed = false
for attempt in 1...3 where !welcomed {
    try! socket.send(try! session.hello())
    if let w = socket.receive(timeout: 1), (try? session.handleWelcome(w)) != nil {
        welcomed = true
        log("welcome session=\(String(format: "%08x", session.sessionId ?? 0)) attempt=\(attempt)")
    }
}
guard welcomed else { fail("no WELCOME") }

// MARK: Gestures

var recognizer = GestureRecognizer(width: 390, height: 760)
var composer = InputComposer()
var t: TimeInterval = 0
var packetIndex = 0
var dropEvery: Int? = nil

func sendReport(_ note: String) {
    packetIndex += 1
    if let n = dropEvery, packetIndex % n == 0 {
        log("  DROP packet \(packetIndex) (\(note)); the next packet's history carries it")
        return
    }
    try! socket.send(try! session.seal(.input(composer.report)))
    usleep(8_000)
}

func describe(_ g: Gesture) -> String {
    switch g {
    case .move(let dx, let dy): return "move dx=\(dx) dy=\(dy)"
    case .scroll(let dx, let dy): return "scroll dx=\(dx) dy=\(dy)"
    case .click(let b, let n): return "click \(b.name) count=\(n)"
    }
}

func feed(_ samples: [TouchSample]) {
    for s in samples {
        for g in recognizer.feed(s) {
            composer.add(g)
            log("gesture \(describe(g))")
            sendReport(describe(g))
        }
    }
}

func touch(_ id: Int, _ x: Double, _ y: Double, _ phase: TouchPhase, advance: TimeInterval = 0.008) -> TouchSample {
    t += advance
    return TouchSample(id: id, x: x, y: y, phase: phase, t: t)
}

log("--- one-finger drag, 8 moves of (+4, +2) pt, every 4th packet dropped")
dropEvery = 4
var x = 150.0, y = 300.0
feed([touch(1, x, y, .began)])
for _ in 0..<8 { x += 4; y += 2; feed([touch(1, x, y, .moved)]) }
feed([touch(1, x, y, .ended)])
dropEvery = nil

log("--- single, double and triple tap")
t += 1
for _ in 0..<3 {
    feed([touch(1, 200, 400, .began, advance: 0.15), touch(1, 200, 400, .ended, advance: 0.06)])
}

log("--- two-finger tap (right click)")
t += 1
feed([touch(1, 150, 400, .began), touch(2, 250, 400, .began, advance: 0.01),
      touch(1, 150, 400, .ended, advance: 0.08), touch(2, 250, 400, .ended, advance: 0.01)])

log("--- two-finger drag down 5 x 6 pt (scroll)")
t += 1
feed([touch(1, 150, 300, .began), touch(2, 250, 300, .began, advance: 0.01)])
for i in 1...5 {
    let dy = Double(i) * 6
    feed([touch(1, 150, 300 + dy, .moved), touch(2, 250, 300 + dy, .moved, advance: 0.001)])
}
feed([touch(1, 150, 330, .ended), touch(2, 250, 330, .ended)])

log("--- hold left button in one packet, then 800 ms of silence (Mac must release)")
composer.buttons = .left
sendReport("buttons=left")
usleep(800_000)
composer.buttons = []

log("--- 20 pings")
var rtts: [Double] = []
for i in 0..<20 {
    let start = DispatchTime.now().uptimeNanoseconds
    try! socket.send(try! session.seal(.ping(start)))
    if let b = socket.receive(timeout: 0.5), case .pong(let echoed)? = try? session.open(b), echoed == start {
        rtts.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
    } else {
        log("ping \(i) lost")
    }
    usleep(20_000)
}
if let s = LatencyStats(rtts) {
    log(String(format: "pong %d/20 rtt ms p50=%.3f p95=%.3f p99=%.3f", s.count, s.p50, s.p95, s.p99))
}

log("--- close")
try! socket.send(try! session.seal(.close))
usleep(200_000)
log("done")
