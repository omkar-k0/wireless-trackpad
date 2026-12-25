import AppKit
import ReceiverKit
import SwiftUI
import TrackpadCore

/// Owns the one pairing window, so the menu and `--show-pairing` open the same one.
@MainActor
final class PairingWindowController {
    static let shared = PairingWindowController()
    private var window: NSWindow?

    /// Every open shows a fresh code with its full two minutes.
    func show(model: AppModel) {
        model.showInvite()
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Pair a New Phone"
            w.contentView = NSHostingView(rootView: PairingWindowView(model: model))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        print("EVENT pairing-window opened")
    }
}

/// The window for pairing: a large code to scan, how long it lasts, and the
/// Allow prompt right beside it so the whole step happens in one place.
struct PairingWindowView: View {
    @ObservedObject var model: AppModel

    static let qrSize: CGFloat = 264

    var body: some View {
        VStack(spacing: 18) {
            heading
            if let request = model.requests.first {
                requestBanner(request)
            }
            codeCard
            countdownBar
            steps
            footer
        }
        .padding(28)
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Sections

    private var heading: some View {
        VStack(spacing: 6) {
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.7)], startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("Pair your iPhone").font(.title2.weight(.semibold))
            Text("Scan this code with the Wireless Trackpad app.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var codeCard: some View {
        ZStack {
            if let invite = model.invite {
                QRView(text: invite.url)
                    .accessibilityLabel("Pairing code for \(invite.name)")
                    .accessibilityIdentifier("pairingQR")
            } else {
                placeholder
            }
        }
        .frame(width: Self.qrSize + 12, height: Self.qrSize + 12)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
    }

    private var placeholder: some View {
        VStack(spacing: 10) {
            if let name = model.justPaired {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(.green)
                Text("Paired with “\(name)”").font(.headline).multilineTextAlignment(.center)
                Text("The trackpad is ready on your phone.").font(.callout).foregroundStyle(.secondary)
            } else if !model.requests.isEmpty {
                Image(systemName: "hourglass").font(.system(size: 44)).foregroundStyle(.secondary)
                Text("Waiting for your Allow").font(.headline)
            } else {
                Image(systemName: model.inviteExpired ? "clock.badge.exclamationmark" : "qrcode")
                    .font(.system(size: 52)).foregroundStyle(model.inviteExpired ? Color.orange : Color.secondary)
                Text(model.inviteExpired ? "This code expired" : "No code yet").font(.headline)
                Text("Press New Code to make a fresh one.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.secondary.opacity(0.25)))
    }

    private var countdownBar: some View {
        let c = model.countdown
        let tint: Color = c.isExpired ? .secondary : (c.isWarning ? .orange : .accentColor)
        return VStack(spacing: 8) {
            ProgressView(value: model.invite == nil ? 0 : c.fraction)
                .tint(tint)
                .frame(width: Self.qrSize + 12)
            HStack(spacing: 10) {
                Text(model.invite == nil ? "One-time code, valid for 2 minutes" : "Expires in \(c.text)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(c.isWarning ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("countdown")
                Button {
                    model.showInvite()
                } label: {
                    Label("New Code", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(model.server == nil)
                .accessibilityIdentifier("newCode")
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            step(1, "Open Wireless Trackpad on your iPhone.")
            step(2, "Point its camera at the code, or scan it with the Camera app.")
            step(3, "Click Allow here when the phone asks.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(Color.accentColor, in: Circle())
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(spacing: 3) {
            if let invite = model.invite {
                Text("\(invite.name) · \(invite.host):\(String(invite.port))")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Text("Your phone and this Mac must be on the same Wi-Fi.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func requestBanner(_ r: PairingRequest<PeerAddress>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone.radiowaves.left.and.right").font(.title3).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("“\(r.phone.name)” wants to pair").font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("Allow it to control this Mac's pointer?").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Deny") { model.deny(r) }
            Button("Allow") { model.approve(r) }.keyboardShortcut(.defaultAction)
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
