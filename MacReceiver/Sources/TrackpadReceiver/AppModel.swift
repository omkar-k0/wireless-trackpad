import AppKit
import ApplicationServices
import Foundation
import ReceiverKit
import TrackpadCore

/// UI state for the menu. Lives on the main actor; the server reports on its
/// own queue and every event hops here before touching published state.
@MainActor
final class AppModel: ObservableObject {
    enum Status: Equatable { case starting, listening(UInt16), failed(String) }

    @Published var status: Status = .starting
    @Published var connected: [PairedPhone] = []
    @Published var paired: [PairedPhone] = []
    @Published var requests: [PairingRequest<PeerAddress>] = []
    @Published var invite: PairingInvite?
    @Published var inviteCreated: Date?
    /// True after the shown code timed out; cleared by the next code. The
    /// pairing window shows an expired state instead of an empty box.
    @Published var inviteExpired = false
    /// Name of the phone that paired since the last code was shown.
    @Published var justPaired: String?
    @Published var now = Date()
    @Published var accessibilityTrusted = AXIsProcessTrusted()
    @Published var curve: PointerCurve {
        didSet { if curve != oldValue { settings.curve = curve } }
    }

    let options: ReceiverOptions
    let settings: ReceiverSettings
    let serviceName: String
    private(set) var server: ReceiverServer?
    private var bridge: ServerBridge?
    private var timer: Timer?
    private var printedInvite = false
    private var settingsPort: UInt16 = 0
    private var advertisedName: String?

    init(options: ReceiverOptions, settings: ReceiverSettings = ReceiverSettings(), serviceName: String? = nil) {
        self.options = options
        self.serviceName = serviceName ?? options.name ?? NetworkInfo.computerName
        self.settings = settings
        self.curve = settings.curve
    }

    var countdown: InviteCountdown {
        InviteCountdown(created: inviteCreated, now: now, lifetime: PairingInvite.tokenLifetime)
    }

    var inviteHost: String { options.inviteHost ?? NetworkInfo.primaryIPv4() ?? "127.0.0.1" }

    // MARK: Lifecycle

    func start(store: ReceiverStore, config overrides: (inout ServerConfig) -> Void = { _ in }) {
        log("EVENT accessibility trusted=\(accessibilityTrusted)")
        let injector: PointerInjector
        if options.dryRun {
            injector = RecordingInjector(printLines: true)
        } else if options.logActions {
            injector = LoggingInjector(CGEventInjector(settings: settings))
        } else {
            injector = CGEventInjector(settings: settings)
        }
        settingsPort = settings.port
        var config = ServerConfig(port: options.port ?? settings.port, serviceName: serviceName, autoApprove: options.autoApprove)
        overrides(&config)
        advertisedName = config.serviceName
        do {
            let s = try ReceiverServer(config: config, store: store, injector: injector)
            let b = ServerBridge(model: self)
            s.delegate = b
            bridge = b
            server = s
            paired = s.pairedPhones
            s.start()
        } catch {
            status = .failed("Cannot load keys: \(error)")
            log("EVENT failed \(error)")
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.everySecond() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.defaultsChanged() }
        }
    }

    func stop() {
        timer?.invalidate()
        server?.stop()
    }

    private func everySecond() {
        now = Date()
        let trusted = AXIsProcessTrusted()
        if trusted != accessibilityTrusted { log("EVENT accessibility trusted=\(trusted)") }
        accessibilityTrusted = trusted
        if invite != nil && countdown.isExpired { invite = nil; inviteCreated = nil; inviteExpired = true }
    }

    /// Picks up `defaults write` changes: the curve is read per event anyway;
    /// a new port rebinds the listener unless --port pinned it.
    private func defaultsChanged() {
        let c = settings.curve
        if c != curve { curve = c }
        if options.port == nil, settings.port != settingsPort {
            settingsPort = settings.port
            server?.setPort(settingsPort)
        }
    }

    // MARK: Actions

    func showInvite() {
        guard let server else { return }
        invite = server.makeInvite(host: inviteHost, name: serviceName)
        inviteCreated = Date()
        inviteExpired = false
        justPaired = nil
        now = Date()
    }

    func approve(_ r: PairingRequest<PeerAddress>) {
        server?.approve(r)
        requests.removeAll { $0.phone.key == r.phone.key }
    }

    func deny(_ r: PairingRequest<PeerAddress>) {
        server?.deny(r)
        requests.removeAll { $0.phone.key == r.phone.key }
    }

    func revoke(_ p: PairedPhone) { server?.revoke(key: p.key) }

    func requestAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        accessibilityTrusted = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Server events

    fileprivate func handle(_ e: ReceiverEvent) {
        switch e {
        case .listening(let port):
            status = .listening(port)
            log("EVENT listening port=\(port)" + (advertisedName.map { " bonjour=\(ServerConfig.serviceType) name=\"\($0)\"" } ?? " bonjour=off"))
            if options.printInvite && !printedInvite {
                printedInvite = true
                showInvite()
                if let invite { log("INVITE \(invite.url)") }
            }
        case .failed(let msg):
            status = .failed(msg)
            log("EVENT failed \(msg)")
        case .pairingRequested(let r):
            log("EVENT pairing-request name=\"\(r.phone.name)\" from=\(r.from)")
            // The token is spent once a request arrives; the QR is no longer useful.
            invite = nil; inviteCreated = nil
            if !options.autoApprove {
                requests.removeAll { $0.phone.key == r.phone.key }
                requests.append(r)
                NSApp?.requestUserAttention(.informationalRequest)
            }
        case .paired(let p):
            log("EVENT paired name=\"\(p.name)\"")
            justPaired = p.name
        case .denied(let p):
            log("EVENT denied name=\"\(p.name)\"")
        case .revoked(let p):
            log("EVENT revoked name=\"\(p.name)\"")
        case .connected(let p):
            log("EVENT connected name=\"\(p.name)\"")
        case .disconnected(let p):
            log("EVENT disconnected name=\"\(p.name)\"")
        }
        if let server {
            paired = server.pairedPhones
            connected = server.connectedPhones
        }
    }

    private func log(_ line: String) { print(line) }
}

private final class ServerBridge: ReceiverServerDelegate {
    weak var model: AppModel?
    init(model: AppModel) { self.model = model }

    func receiverServer(_ server: ReceiverServer, didEmit event: ReceiverEvent) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.model?.handle(event) }
        }
    }
}
