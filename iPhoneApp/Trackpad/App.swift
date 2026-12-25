import SwiftUI
import TrackpadCore
import UIKit

/// Launch arguments: `-invite <url>` pairs with that invite instead of
/// scanning (simulator, UI tests); `-uitest` leaves brightness alone and uses
/// separate Keychain items and theme; `-resetPadTheme` starts from the default theme.
struct LaunchOptions {
    var invite: PairingInvite?
    var uiTest = false
    var resetTheme = false

    init(arguments: [String]) {
        uiTest = arguments.contains("-uitest")
        resetTheme = arguments.contains("-resetPadTheme")
        if let i = arguments.firstIndex(of: "-invite"), i + 1 < arguments.count {
            invite = PairingInvite.parse(arguments[i + 1])
        }
    }
}

/// Monotonic seconds since boot; also the PING timestamp source.
func monotonicNow() -> TimeInterval {
    Double(DispatchTime.now().uptimeNanoseconds) / 1e9
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Line-buffered so diagnostic lines reach a console pipe as they happen.
        setvbuf(stdout, nil, _IOLBF, 0)
        return true
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        var options = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)
        if let url = connectionOptions.urlContexts.first?.url, let invite = PairingInvite.parse(url.absoluteString) {
            options.invite = invite
        }
        window.rootViewController = RootViewController(options: options)
        window.makeKeyAndVisible()
        self.window = window
    }

    /// The Camera app opens the Mac's pairing code as a wtrackpad:// link.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url, let invite = PairingInvite.parse(url.absoluteString),
              let root = window?.rootViewController as? RootViewController else { return }
        root.pair(with: invite)
    }
}

/// Shows either pairing or the pad, and forwards the pad's edge-gesture,
/// home-indicator and status-bar preferences, which iOS asks only of the root.
final class RootViewController: UIViewController {
    private let options: LaunchOptions
    private let store: MacStore
    private let transport = NWDatagramTransport()
    private let themeModel: PadThemeModel
    private var current: UIViewController?

    init(options: LaunchOptions) {
        self.options = options
        self.store = KeychainMacStore(service: options.uiTest ? "dev.wirelesstrackpad.phone.uitest" : "dev.wirelesstrackpad.phone")
        // UI tests keep their theme in a separate suite so a test run never repaints the person's pad.
        let defaults = options.uiTest ? UserDefaults(suiteName: "dev.wirelesstrackpad.phone.uitest") ?? .standard : .standard
        if options.resetTheme { defaults.removeObject(forKey: PadThemeStore.key) }
        self.themeModel = PadThemeModel(store: PadThemeStore(defaults: defaults))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var childForScreenEdgesDeferringSystemGestures: UIViewController? { current }
    override var childForHomeIndicatorAutoHidden: UIViewController? { current }
    override var childForStatusBarHidden: UIViewController? { current }
    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        if let invite = options.invite {
            showPairing(startingWith: invite)
        } else if let mac = store.loadMac() {
            showPad(mac)
        } else {
            showPairing(startingWith: nil)
        }
    }

    /// Pairs again from a scanned code, leaving any open pad first.
    func pair(with invite: PairingInvite) {
        (current as? PadViewController)?.leave()
        showPairing(startingWith: invite)
    }

    private var phoneKey: PrivateKey {
        (try? store.phoneKey()) ?? PrivateKey()
    }

    private func showPairing(startingWith invite: PairingInvite?) {
        let key = phoneKey
        let model = PairingModel { [store, transport] invite in
            try PairingFlow(invite: invite, phoneKey: key, phoneName: UIDevice.current.name,
                            transport: transport, store: store, clock: monotonicNow)
        }
        model.onPaired = { [weak self] mac in self?.showPad(mac) }
        let host = PairingHostingController(rootView: PairingView(model: model), model: model)
        show(child: host)
        if let invite { model.begin(invite) }
    }

    private func showPad(_ mac: PairedMac) {
        guard let client = try? ConnectionClient(mac: mac, phoneKey: phoneKey, transport: transport, clock: monotonicNow) else {
            store.forgetMac()
            showPairing(startingWith: nil)
            return
        }
        let pad = PadViewController(client: client, changesBrightness: !options.uiTest, themeModel: themeModel)
        pad.onForget = { [weak self, weak pad] in
            guard let self else { return }
            pad?.leave()
            self.store.forgetMac()
            self.showPairing(startingWith: nil)
        }
        show(child: pad)
    }

    private func show(child vc: UIViewController) {
        if let old = current {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(vc)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(vc.view)
        vc.didMove(toParent: self)
        current = vc
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsStatusBarAppearanceUpdate()
    }
}

/// Stops the pairing timer when the screen goes away.
final class PairingHostingController: UIHostingController<PairingView> {
    private let model: PairingModel

    init(rootView: PairingView, model: PairingModel) {
        self.model = model
        super.init(rootView: rootView)
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.stop()
    }
}
