import Combine
import Foundation
import TrackpadCore

/// Pairs with the Mac named in a scanned invite: sends the pair request to the
/// invite's address once a second until the person clicks Allow on the Mac or
/// the token's 120 s run out, then stores the Mac. Drive it with `tick()`.
final class PairingFlow: ObservableObject {
    enum State: Equatable {
        case idle
        case waitingForApproval
        case paired(PairedMac)
        case expired
        case failed(String)
    }

    static let resendInterval: TimeInterval = 1

    @Published private(set) var state: State = .idle

    let invite: PairingInvite
    private let session: SenderSession
    private let phoneName: String
    private let transport: DatagramTransport
    private let store: MacStore
    private let clock: () -> TimeInterval
    private var link: DatagramLink?
    private var startedAt: TimeInterval = 0
    private var lastSentAt: TimeInterval = 0

    init(invite: PairingInvite, phoneKey: PrivateKey, phoneName: String,
         transport: DatagramTransport, store: MacStore, clock: @escaping () -> TimeInterval) throws {
        self.invite = invite
        self.session = try SenderSession(phoneKey: phoneKey, macKey: invite.key)
        self.phoneName = phoneName
        self.transport = transport
        self.store = store
        self.clock = clock
    }

    func start() {
        guard state == .idle else { return }
        link = transport.open(.host(invite.host, invite.port)) { [weak self] d in self?.receive(d) }
        startedAt = clock()
        state = .waitingForApproval
        sendRequest(at: startedAt)
    }

    /// The scan time stands in for the token's creation time, which the phone
    /// cannot know; the Mac enforces the real expiry.
    func tick() {
        guard state == .waitingForApproval else { return }
        let now = clock()
        if now - startedAt > PairingInvite.tokenLifetime {
            finish(.expired)
        } else if now - lastSentAt >= Self.resendInterval {
            sendRequest(at: now)
        }
    }

    func cancel() {
        link?.cancel()
        link = nil
        if state == .waitingForApproval { state = .idle }
    }

    private func sendRequest(at now: TimeInterval) {
        lastSentAt = now
        link?.send(session.pairRequest(invite: invite, phoneName: phoneName))
        print("PAIR request sent to \(invite.host):\(invite.port)")
    }

    private func receive(_ d: [UInt8]) {
        guard state == .waitingForApproval, session.isPairAccepted(d, invite: invite) else { return }
        let mac = PairedMac(invite: invite)
        do {
            try store.saveMac(mac)
            finish(.paired(mac))
        } catch {
            finish(.failed("Could not save the Mac on this phone (\(error))."))
        }
    }

    private func finish(_ s: State) {
        print("PAIR \(s)")
        link?.cancel()
        link = nil
        state = s
    }
}
