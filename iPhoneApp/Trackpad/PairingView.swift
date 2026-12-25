import Combine
import SwiftUI
import TrackpadCore

/// Screen state for pairing: scanning, then waiting for Allow on the Mac.
final class PairingModel: ObservableObject {
    enum Phase: Equatable {
        case scanning
        case waiting(macName: String)
        case expired
        case failed(String)
    }

    @Published private(set) var phase: Phase = .scanning
    var onPaired: ((PairedMac) -> Void)?

    private let makeFlow: (PairingInvite) throws -> PairingFlow
    private var flow: PairingFlow?
    private var timer: Timer?
    private var cancellable: AnyCancellable?

    init(makeFlow: @escaping (PairingInvite) throws -> PairingFlow) {
        self.makeFlow = makeFlow
    }

    /// Accepts only codes that parse as a pairing invite.
    func scanned(_ text: String) -> Bool {
        guard case .scanning = phase, let invite = PairingInvite.parse(text) else { return false }
        begin(invite)
        return true
    }

    func begin(_ invite: PairingInvite) {
        stop()
        let flow: PairingFlow
        do { flow = try makeFlow(invite) } catch {
            phase = .failed("This code does not hold a valid Mac key.")
            return
        }
        self.flow = flow
        cancellable = flow.$state.receive(on: DispatchQueue.main).sink { [weak self] s in self?.update(s) }
        flow.start()
        phase = .waiting(macName: invite.name)
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak flow] _ in flow?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func scanAgain() {
        stop()
        phase = .scanning
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cancellable = nil
        flow?.cancel()
        flow = nil
    }

    private func update(_ s: PairingFlow.State) {
        switch s {
        case .idle: break
        case .waitingForApproval: phase = .waiting(macName: flow?.invite.name ?? "your Mac")
        case .paired(let mac):
            stop()
            onPaired?(mac)
        case .expired:
            stop()
            phase = .expired
        case .failed(let message):
            stop()
            phase = .failed(message)
        }
    }
}

struct PairingView: View {
    @ObservedObject var model: PairingModel

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text("Pair with your Mac")
                    .font(.title2.weight(.semibold))
                Text("On your Mac, open the Wireless Trackpad menu. Point the camera at the code under Pair a new phone.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)

            content
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(Color(white: 0.08))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Text("Your phone and Mac need to be on the same Wi-Fi. The link between them is encrypted; nothing leaves your network.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .scanning:
            QRScannerView { model.scanned($0) }
        case .waiting(let name):
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Click Allow on your Mac")
                    .font(.headline)
                    .accessibilityIdentifier("clickAllow")
                Text("Waiting for \(name)…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Cancel") { model.scanAgain() }
                    .padding(.top, 6)
            }
            .padding()
        case .expired:
            message("The code expired before the Mac allowed this phone. Show a new code on your Mac and scan again.")
        case .failed(let text):
            message(text)
        }
    }

    private func message(_ text: String) -> some View {
        VStack(spacing: 14) {
            Text(text)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Scan again") { model.scanAgain() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
