import Combine
import Network
import SwiftUI
import TrackpadCore
import UIKit

/// Full-screen pad: themed surface, dimmed, awake, edge gestures deferred.
/// Owns the connection's 100 ms tick while shown.
final class PadViewController: UIViewController {
    static let edgeMargin = PadView.edgeMargin
    static let dimBrightness: CGFloat = 0.2

    var onForget: (() -> Void)?

    private let client: ConnectionClient
    private let changesBrightness: Bool
    private let themeModel: PadThemeModel
    private let pad = PadView()
    private let statusLabel = UILabel()
    private let latencyLabel = UILabel()
    private var lastLoggedState: ConnectionClient.State?
    private var lastLoggedCount = 0
    private let retryButton = UIButton(configuration: .filled())
    private let menuButton = UIButton(type: .system)
    private var timer: Timer?
    private var pathMonitor: NWPathMonitor?
    private var sawFirstPath = false
    private var savedBrightness: CGFloat?
    private var cancellables: Set<AnyCancellable> = []
    private var isShown = false

    init(client: ConnectionClient, changesBrightness: Bool, themeModel: PadThemeModel) {
        self.client = client
        self.changesBrightness = changesBrightness
        self.themeModel = themeModel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var prefersStatusBarHidden: Bool { true }

    override func loadView() { view = pad }

    override func viewDidLoad() {
        super.viewDidLoad()
        pad.onGestures = { [weak self] g in self?.client.send(g) }

        // Overlays never take touches, so a finger starting on them still drives the pad.
        for label in [statusLabel, latencyLabel] {
            label.isUserInteractionEnabled = false
            label.textAlignment = .center
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
        }
        statusLabel.accessibilityIdentifier = "status"
        latencyLabel.accessibilityIdentifier = "latency"

        retryButton.configuration?.title = "Retry"
        retryButton.configuration?.baseBackgroundColor = UIColor(white: 1, alpha: 0.15)
        retryButton.configuration?.baseForegroundColor = .white
        retryButton.accessibilityIdentifier = "retry"
        retryButton.addAction(UIAction { [weak self] _ in self?.client.retry() }, for: .primaryActionTriggered)

        menuButton.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        menuButton.accessibilityLabel = "Options"
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.menu = UIMenu(title: client.mac.name, children: [
            UIAction(title: "Customise Pad…", image: UIImage(systemName: "paintpalette")) { [weak self] _ in
                self?.showCustomise()
            },
            UIAction(title: "Forget this Mac", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.onForget?()
            },
        ])

        for v in [statusLabel, latencyLabel, retryButton, menuButton] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let m = Self.edgeMargin
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            latencyLabel.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6),
            latencyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: m + 16),
            latencyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -(m + 16)),
            statusLabel.bottomAnchor.constraint(equalTo: latencyLabel.topAnchor, constant: -2),
            statusLabel.leadingAnchor.constraint(equalTo: latencyLabel.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: latencyLabel.trailingAnchor),

            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            menuButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            menuButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -(m + 12)),
            menuButton.widthAnchor.constraint(equalToConstant: 32),
            menuButton.heightAnchor.constraint(equalToConstant: 32),
        ])

        themeModel.$theme
            .sink { [weak self] theme in self?.apply(theme) }
            .store(in: &cancellables)

        client.$state.combineLatest(client.$latency)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state, latency in self?.render(state, latency) }
            .store(in: &cancellables)

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !isShown else { return }
        isShown = true
        enterPad()
        client.start()
        startTicking()
        startPathMonitor()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        leave()
    }

    /// Sends CLOSE and puts the screen back as it was. Safe to call twice.
    func leave() {
        guard isShown else { return }
        isShown = false
        timer?.invalidate()
        timer = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        client.stop()
        exitPad()
    }

    private func apply(_ theme: PadTheme) {
        pad.apply(theme)
        let label = theme.labelColor.uiColor
        statusLabel.textColor = label.withAlphaComponent(0.5)
        latencyLabel.textColor = label.withAlphaComponent(0.5)
        statusLabel.isHidden = !theme.showsInfo
        latencyLabel.isHidden = !theme.showsInfo
        menuButton.tintColor = label.withAlphaComponent(0.45)
        retryButton.configuration?.baseBackgroundColor = label.withAlphaComponent(0.15)
        retryButton.configuration?.baseForegroundColor = label
    }

    /// The sheet is hard to read on a dimmed screen, so brightness comes back while it is open.
    private func showCustomise() {
        exitPad()
        let host = UIHostingController(rootView: CustomiseView(model: themeModel, macName: client.mac.name) { [weak self] in
            self?.dismiss(animated: true) { self?.customiseDidClose() }
        })
        host.presentationController?.delegate = self
        host.overrideUserInterfaceStyle = .dark
        present(host, animated: true)
    }

    fileprivate func customiseDidClose() {
        guard isShown, UIApplication.shared.applicationState == .active else { return }
        enterPad()
    }

    private func render(_ state: ConnectionClient.State, _ latency: LatencyStats?) {
        let text: String
        switch state {
        case .idle, .connecting: text = "Connecting…"
        case .connected: text = "Connected"
        case .reconnecting: text = "Reconnecting…"
        case .failed: text = "Mac not reachable"
        case .closed: text = "Disconnected"
        }
        statusLabel.text = "\(client.mac.name) · \(text)"
        // Plain stdout lines so a run started with `devicectl ... --console`
        // shows connection state and the phone's latency without the screen.
        if state != lastLoggedState { print("STATE \(state)"); lastLoggedState = state }
        if let l = latency, l.count % 10 == 0, l.count != lastLoggedCount {
            lastLoggedCount = l.count
            print(String(format: "LATENCY n=%d p50=%.2f p95=%.2f p99=%.2f ms", l.count, l.p50, l.p95, l.p99))
        }
        retryButton.isHidden = state != .failed
        if let l = latency {
            latencyLabel.text = String(format: "RTT p50 %.1f ms · p95 %.1f ms · p99 %.1f ms", l.p50, l.p95, l.p99)
        } else {
            latencyLabel.text = "RTT p50 – ms · p95 – ms · p99 – ms"
        }
    }

    // MARK: - Lifecycle

    private func startTicking() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.client.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        sawFirstPath = false
        monitor.pathUpdateHandler = { [weak self] _ in
            guard let self else { return }
            // The first update only reports the current path.
            if self.sawFirstPath { self.client.reconnect() }
            self.sawFirstPath = true
        }
        monitor.start(queue: .main)
        pathMonitor = monitor
    }

    private func enterPad() {
        UIApplication.shared.isIdleTimerDisabled = true
        guard changesBrightness, let screen = view.window?.windowScene?.screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        screen.brightness = Self.dimBrightness
    }

    private func exitPad() {
        UIApplication.shared.isIdleTimerDisabled = false
        guard let saved = savedBrightness else { return }
        savedBrightness = nil
        view.window?.windowScene?.screen.brightness = saved
    }

    @objc private func willResignActive() {
        guard isShown else { return }
        exitPad()
    }

    @objc private func didEnterBackground() {
        guard isShown else { return }
        timer?.invalidate()
        timer = nil
        client.stop()
    }

    @objc private func didBecomeActive() {
        guard isShown else { return }
        // The customise sheet keeps full brightness until it closes.
        if presentedViewController == nil { enterPad() }
        if timer == nil { startTicking() }
        client.reconnect()
    }
}

extension PadViewController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        customiseDidClose()
    }
}
