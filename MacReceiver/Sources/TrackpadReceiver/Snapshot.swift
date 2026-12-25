import AppKit
import ReceiverKit
import SwiftUI
import TrackpadCore

/// Renders the menu with a live invite from a real (loopback, temporary-key)
/// server plus sample phones, for evidence. Touches no real pairing data.
@MainActor
enum Snapshot {
    static func render(to path: String, options: ReceiverOptions) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wtrackpad-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ReceiverStore(directory: dir)
        let alice = PairedPhone(key: Data(repeating: 1, count: 32), name: "Sample iPhone")
        let bob = PairedPhone(key: Data(repeating: 2, count: 32), name: "Test iPhone")
        try store.savePaired([alice, bob])

        var opts = options
        opts.printInvite = false
        opts.name = "MacBook Air"
        let defaults = UserDefaults(suiteName: "wtrackpad-snapshot-\(UUID().uuidString)")!
        let model = AppModel(options: opts, settings: ReceiverSettings(defaults: defaults))
        model.start(store: store) { $0.port = 0; $0.loopbackOnly = true; $0.serviceName = nil }
        guard let port = model.server?.waitUntilListening(timeout: 5) else { throw ReceiverOptions.ParseError(description: "server did not start") }
        model.status = .listening(port)

        // PairingRequest has no public initializer, so the sample request is a
        // real one: a throwaway phone key pairs with a first invite over loopback.
        let phone = try SenderSession(phoneKey: PrivateKey(), macKey: model.server!.publicKey)
        let socket = try PlainUDPSocket(host: "127.0.0.1", port: port)
        let first = model.server!.makeInvite(host: "127.0.0.1")
        try socket.send(phone.pairRequest(invite: first, phoneName: "Guest iPhone"))
        let deadline = Date().addingTimeInterval(3)
        while model.requests.isEmpty && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

        model.showInvite()
        model.paired = [alice, bob]
        model.connected = [alice]
        model.now = Date().addingTimeInterval(18)

        let png: Data
        if options.snapshotWindow != nil {
            model.requests = []
            model.now = Date().addingTimeInterval(41)
            png = try renderWithHostingView(PairingWindowView(model: model).environment(\.colorScheme, .light))
        } else {
            png = try renderWithHostingView(MenuContentView(model: model)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, .light))
        }
        try png.write(to: URL(fileURLWithPath: path))
        model.stop()
        print("SNAPSHOT \(path)")
    }

    /// ImageRenderer draws AppKit-backed controls (Button, Slider) as
    /// placeholders on macOS, so the evidence image comes from a real hosting
    /// view in an offscreen window instead.
    private static func renderWithHostingView<V: View>(_ view: V) throws -> Data {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .aqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = NSAppearance(named: .aqua)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw ReceiverOptions.ParseError(description: "no bitmap") }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw ReceiverOptions.ParseError(description: "png encode failed") }
        return data
    }
}
