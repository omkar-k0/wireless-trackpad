import AppKit
import ReceiverKit
import SwiftUI

/// Set by main.swift before `ReceiverApp.main()`; SwiftUI's App cannot take arguments.
@MainActor var launchModel: AppModel!

struct ReceiverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = launchModel

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(model: model)
        } label: {
            Image(systemName: model.connected.isEmpty ? "hand.point.up.left" : "hand.point.up.left.fill")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Matches LSUIElement in the bundle, and also applies when run as a bare binary.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isBundle = Bundle.main.bundleURL.pathExtension == "app"
        guard PairingWindowPolicy.opensAtLaunch(options, launchedAsAppBundle: isBundle) else { return }
        showPairingWindow()
    }

    /// Opening the app from Finder while it already runs arrives here, not as a launch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if PairingWindowPolicy.opensOnReopen(options) { showPairingWindow() }
        return false
    }

    private func showPairingWindow() {
        MainActor.assumeIsolated {
            guard let model = launchModel else { return }
            PairingWindowController.shared.show(model: model)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { launchModel?.stop() }
    }
}
