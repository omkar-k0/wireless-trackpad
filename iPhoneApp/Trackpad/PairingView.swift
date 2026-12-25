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
    @State private var cameraProblem: CameraProblem?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(LinearGradient(colors: [.blue, .blue.opacity(0.65)], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text("Pair with your Mac")
                    .font(.title2.weight(.semibold))
                Text("On your Mac, choose Show QR Code… in the Wireless Trackpad menu, then point the camera at the code.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 20)

            content
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(Color(white: 0.08))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.08)))

            statusLine

            Spacer(minLength: 0)

            Label("Same Wi-Fi as your Mac. The link is encrypted and never leaves your network.", systemImage: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .scanning:
            ZStack {
                QRScannerView(onCode: { model.scanned($0) },
                              onProblem: { p in DispatchQueue.main.async { cameraProblem = p } })
                Viewfinder()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .padding(36)
                    .shadow(color: .black.opacity(0.4), radius: 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if let cameraProblem { problem(cameraProblem) }
            }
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
            message("clock.badge.exclamationmark", "The code expired before the Mac allowed this phone. Show a new code on your Mac and scan again.")
        case .failed(let text):
            message("exclamationmark.triangle", text)
        }
    }

    @ViewBuilder private var statusLine: some View {
        if case .scanning = model.phase, cameraProblem == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Looking for a pairing code…").font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("scanStatus")
        }
    }

    private func problem(_ p: CameraProblem) -> some View {
        VStack(spacing: 12) {
            Image(systemName: p == .denied ? "camera.badge.ellipsis" : "camera.fill")
                .font(.system(size: 30)).foregroundStyle(.secondary)
            Text(p == .denied
                 ? "Camera access is off. Turn it on to scan your Mac's pairing code."
                 : "No camera available. Scan the code with the Camera app or open the pairing link instead.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("cameraMessage")
            if p == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(url) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.08).opacity(0.92))
    }

    private func message(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.orange)
            Text(text)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Scan again") { model.scanAgain() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

/// Four corner brackets marking where to hold the code.
struct Viewfinder: Shape {
    var arm: CGFloat = 0.18

    func path(in rect: CGRect) -> Path {
        let l = min(rect.width, rect.height) * arm
        var p = Path()
        for (corner, dx, dy) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                                 (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0), (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: corner.x, y: corner.y + dy * l))
            p.addLine(to: corner)
            p.addLine(to: CGPoint(x: corner.x + dx * l, y: corner.y))
        }
        return p
    }
}
