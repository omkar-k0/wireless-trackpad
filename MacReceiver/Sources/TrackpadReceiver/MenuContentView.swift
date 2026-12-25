import ReceiverKit
import SwiftUI
import TrackpadCore

struct MenuContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()
            accessibility
            if !model.requests.isEmpty {
                Divider()
                ForEach(model.requests, id: \.phone.key) { requestRow($0) }
            }
            Divider()
            pairing
            Divider()
            pairedList
            Divider()
            sliders
            Divider()
            HStack {
                Spacer()
                Button("Quit Wireless Trackpad") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text("Wireless Trackpad").font(.headline)
                if model.options.dryRun {
                    Text("DRY RUN").font(.caption2.bold()).padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Color.orange.opacity(0.25), in: RoundedRectangle(cornerRadius: 3))
                }
            }
            Text(statusLine).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(connectedLine).font(.caption).foregroundStyle(model.connected.isEmpty ? .secondary : .primary)
        }
    }

    private var accessibility: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: model.accessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(model.accessibilityTrusted ? .green : .orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.accessibilityTrusted ? "Accessibility access granted" : "Accessibility not granted")
                    .font(.subheadline.weight(.medium))
                if !model.accessibilityTrusted {
                    Text("The phone cannot move the cursor until you allow this app in Privacy & Security.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Grant Access…") { model.requestAccessibility() }.controlSize(.small)
                }
            }
        }
    }

    private func requestRow(_ r: PairingRequest<PeerAddress>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Pairing request", systemImage: "iphone.radiowaves.left.and.right").font(.subheadline.weight(.medium))
            Text("“\(r.phone.name)” wants to control this Mac’s pointer.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Deny") { model.deny(r) }
                Button("Allow") { model.approve(r) }.keyboardShortcut(.defaultAction)
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Pair a new phone").font(.subheadline.weight(.medium))
                Spacer()
                Button(model.invite == nil ? "Show QR Code" : "Refresh") { model.showInvite() }
                    .controlSize(.small)
                    .disabled(model.server == nil)
            }
            if let invite = model.invite {
                HStack(alignment: .center, spacing: 12) {
                    QRView(text: invite.url).frame(width: 148, height: 148)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Scan with the Wireless Trackpad app on your iPhone.")
                            .font(.caption).fixedSize(horizontal: false, vertical: true)
                        Text("\(invite.host):\(String(invite.port))").font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text("Expires in \(countdown)").font(.caption.monospacedDigit())
                            .foregroundStyle(model.inviteRemaining < 20 ? .orange : .secondary)
                    }
                }
            } else {
                Text("Shows a one-time QR code, valid for 2 minutes.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var pairedList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Paired phones").font(.subheadline.weight(.medium))
            if model.paired.isEmpty {
                Text("None yet.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.paired, id: \.key) { p in
                HStack(spacing: 6) {
                    Image(systemName: "iphone").foregroundStyle(.secondary)
                    Text(p.name).font(.callout).lineLimit(1).truncationMode(.middle)
                    if model.connected.contains(where: { $0.key == p.key }) {
                        Text("connected").font(.caption2).foregroundStyle(.green)
                    }
                    Spacer()
                    Button("Revoke", role: .destructive) { model.revoke(p) }.controlSize(.small)
                }
            }
        }
    }

    private var sliders: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            sliderRow("Sensitivity", value: $model.curve.sensitivity, in: PointerCurve.sensitivityRange, format: "%.2f×")
            sliderRow("Acceleration", value: $model.curve.acceleration, in: PointerCurve.accelerationRange, format: "%.2f")
            sliderRow("Scroll speed", value: $model.curve.scrollSpeed, in: PointerCurve.scrollRange, format: "%.2f×")
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, format: String) -> some View {
        GridRow {
            Text(title).font(.caption).frame(width: 78, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small)
            Text(String(format: format, value.wrappedValue)).font(.caption.monospacedDigit())
                .frame(width: 42, alignment: .trailing)
        }
    }

    // MARK: Text

    private var statusColor: Color {
        switch model.status {
        case .listening: return model.connected.isEmpty ? .yellow : .green
        case .starting: return .gray
        case .failed: return .red
        }
    }

    private var statusLine: String {
        switch model.status {
        case .starting: return "Starting…"
        case .listening(let p): return "Listening on UDP \(String(p)) as “\(model.serviceName)”"
        case .failed(let msg): return msg
        }
    }

    private var connectedLine: String {
        model.connected.isEmpty ? "No phone connected" : "Connected: " + model.connected.map(\.name).joined(separator: ", ")
    }

    private var countdown: String {
        let s = Int(model.inviteRemaining.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct QRView: View {
    let text: String

    var body: some View {
        if let cg = QRCode.image(for: text, moduleSize: 8) {
            Image(decorative: cg, scale: 1)
                .interpolation(.none)
                .resizable()
                .aspectRatio(1, contentMode: .fit)
                .padding(6)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
        } else {
            Color.gray.opacity(0.2)
        }
    }
}
