import TrackpadCore
import XCTest
@testable import Trackpad

final class ConnectionClientTests: XCTestCase {
    private var clock: TestClock!
    private var engine: ReceiverEngine<String>!
    private var transport: EngineTransport!
    private var phoneKey: PrivateKey!
    private var mac: PairedMac!
    private var client: ConnectionClient!

    override func setUpWithError() throws {
        clock = TestClock()
        phoneKey = PrivateKey()
        engine = ReceiverEngine(staticKey: PrivateKey(),
                                paired: [PairedPhone(key: phoneKey.publicKey.rawRepresentation, name: "Test iPhone")])
        transport = EngineTransport(engine: engine, clock: clock)
        mac = PairedMac(name: "Studio Mac", host: "10.0.0.2", port: 47832, key: engine.publicKey)
        client = try ConnectionClient(mac: mac, phoneKey: phoneKey, transport: transport, clock: { [clock] in clock!.now })
    }

    /// Advances time in 100 ms ticks, as the pad's timer does.
    private func run(seconds: Double, every step: Double = 0.1) {
        for _ in 0..<Int((seconds / step).rounded()) {
            clock.advance(seconds: step)
            client.tick()
            transport.flush()
        }
    }

    private func connect() {
        client.start()
        transport.flush()
        XCTAssertEqual(client.state, .connected)
    }

    func testHandshakeCompletesOverQRAddressWhenBonjourIsNotVisible() {
        client.start()
        XCTAssertEqual(client.state, .connecting)
        transport.flush()

        XCTAssertEqual(client.state, .connected)
        XCTAssertEqual(transport.connectedPhones.map(\.name), ["Test iPhone"])
        XCTAssertEqual(transport.opened.map(\.endpoint), [.host("10.0.0.2", 47832)])
    }

    func testBonjourIsTriedFirstWhenVisible() {
        transport.bonjourVisible = true
        connect()
        XCTAssertEqual(transport.opened.map(\.endpoint), [.bonjour(name: "Studio Mac")])
    }

    func testFallsBackToQRAddressWhenBonjourPathIsDead() {
        transport.bonjourVisible = true
        transport.deadEndpoints = [.bonjour(name: "Studio Mac")]
        client.start()
        transport.flush()
        XCTAssertEqual(client.state, .connecting)

        run(seconds: ConnectionClient.fallbackDelay)

        XCTAssertEqual(client.state, .connected)
        XCTAssertEqual(transport.opened.map(\.endpoint), [.bonjour(name: "Studio Mac"), .host("10.0.0.2", 47832)])
        XCTAssertEqual(transport.opened[1].at - transport.opened[0].at, ConnectionClient.fallbackDelay, accuracy: 0.001)
    }

    func testScriptedDragBecomesMoveActionsOnTheMac() {
        connect()
        var pipeline = PadTouchPipeline(size: CGSize(width: 390, height: 844))
        let finger = "finger-1"
        var t = 10.0
        client.send(pipeline.handle(.began, [TouchTrack(finger: finger, points: [.init(x: 100, y: 300, t: t)])]))
        // Two callbacks of four coalesced samples each, 10 pt right and 5 pt down per sample.
        var x = 100.0, y = 300.0
        for _ in 0..<2 {
            var points: [TouchTrack.Point] = []
            for _ in 0..<4 { x += 10; y += 5; t += 0.004; points.append(.init(x: x, y: y, t: t)) }
            client.send(pipeline.handle(.moved, [TouchTrack(finger: finger, points: points)]))
            transport.flush()
        }
        client.send(pipeline.handle(.ended, [TouchTrack(finger: finger, points: [.init(x: x, y: y, t: t + 0.004)])]))
        transport.flush()

        XCTAssertEqual(transport.actions.count, 8, "callbacks of 4 samples exceed one report's 3-sample history; none may be lost")
        var sx = 0.0, sy = 0.0
        for a in transport.actions {
            guard case let .move(dx, dy) = a else { return XCTFail("unexpected \(a)") }
            sx += dx; sy += dy
        }
        XCTAssertEqual(sx, 80, accuracy: 0.001)
        XCTAssertEqual(sy, 40, accuracy: 0.001)
    }

    func testTapAndRightClickReachTheMacAsClicks() {
        connect()
        var pipeline = PadTouchPipeline(size: CGSize(width: 390, height: 844))
        client.send(pipeline.handle(.began, [TouchTrack(finger: 1, points: [.init(x: 200, y: 400, t: 1)])]))
        client.send(pipeline.handle(.ended, [TouchTrack(finger: 1, points: [.init(x: 200, y: 400, t: 1.08)])]))
        client.send(pipeline.handle(.began, [TouchTrack(finger: 2, points: [.init(x: 150, y: 500, t: 3)]),
                                             TouchTrack(finger: 3, points: [.init(x: 250, y: 500, t: 3)])]))
        client.send(pipeline.handle(.ended, [TouchTrack(finger: 2, points: [.init(x: 150, y: 500, t: 3.1)]),
                                             TouchTrack(finger: 3, points: [.init(x: 250, y: 500, t: 3.1)])]))
        transport.flush()
        XCTAssertEqual(transport.actions, [.click(.left, count: 1), .click(.right, count: 1)])
    }

    func testPongUpdatesLatencyStats() {
        connect()
        transport.flush()
        XCTAssertEqual(client.latencySamples.count, 1, "a ping goes out as soon as the session is up")

        clock.advance(seconds: ConnectionClient.pingInterval)
        client.tick()             // sends PING; the Mac answers at once
        clock.advance(seconds: 0.012)
        transport.flush()         // PONG arrives 12 ms after the PING left

        XCTAssertEqual(client.latencySamples.count, 2)
        XCTAssertEqual(client.latencySamples.last!, 12, accuracy: 0.01)
        let stats = try! XCTUnwrap(client.latency)
        XCTAssertEqual(stats.count, 2)
        XCTAssertEqual(stats.p99, 12, accuracy: 0.01)
    }

    func testKeepsOnlyTheLast300RoundTrips() {
        connect()
        run(seconds: 320, every: 1)
        XCTAssertEqual(client.state, .connected)
        XCTAssertEqual(client.latencySamples.count, ConnectionClient.maxLatencySamples)
        XCTAssertEqual(client.latency?.count, 300)
    }

    func testSilenceTriggersReconnectEverySecondThenGivesUpAfterFiveSeconds() {
        connect()
        let connectedAt = clock.now
        transport.unreachable = true

        run(seconds: 2.4)
        XCTAssertEqual(client.state, .connected)
        run(seconds: 0.1)
        XCTAssertEqual(client.state, .reconnecting)
        run(seconds: 6)

        let attempts = transport.opened.dropFirst().map(\.at)
        XCTAssertEqual(attempts.count, 6, "attempts at 0, 1, 2, 3, 4 and 5 s")
        XCTAssertEqual(attempts.first! - connectedAt, ReconnectPolicy.silenceTimeout, accuracy: 0.001)
        for (a, b) in zip(attempts, attempts.dropFirst()) {
            XCTAssertEqual(b - a, ReconnectPolicy.interval, accuracy: 0.001)
        }
        XCTAssertEqual(attempts.last! - attempts.first!, ReconnectPolicy.window, accuracy: 0.001)
        XCTAssertEqual(client.state, .failed)

        run(seconds: 5)
        XCTAssertEqual(transport.opened.count, 7, "no attempts after giving up")

        transport.unreachable = false
        client.retry()
        transport.flush()
        XCTAssertEqual(client.state, .connected)
    }

    func testReconnectsWhenTheMacWakesWithinTheWindow() {
        connect()
        transport.unreachable = true
        run(seconds: 4)
        XCTAssertEqual(client.state, .reconnecting)
        transport.unreachable = false
        run(seconds: 1)
        XCTAssertEqual(client.state, .connected)
        XCTAssertEqual(transport.connectedPhones.count, 2)
    }

    func testAppBecomingActiveStartsAFreshHandshake() {
        connect()
        client.reconnect()
        XCTAssertEqual(client.state, .reconnecting)
        transport.flush()
        XCTAssertEqual(client.state, .connected)
        XCTAssertEqual(transport.opened.count, 2)
    }

    func testLeavingThePadSendsClose() {
        connect()
        client.stop()
        XCTAssertEqual(client.state, .closed)
        XCTAssertEqual(transport.disconnectedPhones.map(\.name), ["Test iPhone"])
    }
}
