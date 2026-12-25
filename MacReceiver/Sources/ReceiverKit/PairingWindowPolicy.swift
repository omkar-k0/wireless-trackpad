import Foundation

/// When the receiver opens its pairing window without being asked from the menu.
public enum PairingWindowPolicy {
    /// A bundle opened from Finder or Launchpad would otherwise show only a
    /// menu-bar icon, so it opens to the pairing window. The bare binary, which
    /// tests and scripts run, opens it only with `--show-pairing`. With
    /// `--print-invite` the window stays shut: opening it makes a new code, and
    /// only the newest code pairs, so the printed one would stop working.
    public static func opensAtLaunch(_ options: ReceiverOptions, launchedAsAppBundle: Bool) -> Bool {
        if options.headless { return false }
        if options.showPairing { return true }
        return launchedAsAppBundle && !options.printInvite
    }

    /// Opening the app again while it runs brings the pairing window back.
    public static func opensOnReopen(_ options: ReceiverOptions) -> Bool {
        !options.headless
    }
}
