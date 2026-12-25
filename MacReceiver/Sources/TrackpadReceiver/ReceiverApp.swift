import AppKit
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
        guard options.showPairing else { return }
        MainActor.assumeIsolated {
            guard let model = launchModel else { return }
            PairingWindowController.shared.show(model: model)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { launchModel?.stop() }
    }
}
