import Foundation

/// Command-line flags shared with the iPhone builder's tests and evidence runs.
public struct ReceiverOptions: Equatable, Sendable {
    public var port: UInt16?
    public var dryRun = false
    public var autoApprove = false
    public var printInvite = false
    public var inviteHost: String?
    public var snapshot: String?
    /// Name shown in the pairing code and advertised on the network instead of the computer's name.
    public var name: String?
    /// Like `snapshot`, but renders the pairing window instead of the menu.
    public var snapshotWindow: String?
    /// No menu bar UI; log events to stdout and run until killed.
    public var headless = false
    /// Folder for the key and paired phones instead of Application Support.
    public var dataDir: String?
    /// Print "ACTION <...>" for every action while still posting real events.
    public var logActions = false
    /// Open a normal window with the menu's content and a fresh pairing code at launch.
    public var showPairing = false

    public init() {}

    public struct ParseError: Error, CustomStringConvertible {
        public let description: String
        public init(description: String) { self.description = description }
    }

    public static let usage = """
    usage: TrackpadReceiver [--port N] [--dry-run] [--auto-approve] [--print-invite]
                            [--invite-host H] [--name NAME] [--snapshot PNG] [--snapshot-window PNG] [--headless] [--data-dir DIR] [--log-actions] [--show-pairing]
    """

    public static func parse(_ args: [String]) throws -> ReceiverOptions {
        var o = ReceiverOptions()
        var it = args.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let v = it.next() else { throw ParseError(description: "\(flag) needs a value") }
            return v
        }
        while let a = it.next() {
            switch a {
            case "--port":
                let v = try value(a)
                guard let p = UInt16(v) else { throw ParseError(description: "bad port \(v)") }
                o.port = p
            case "--dry-run": o.dryRun = true
            case "--auto-approve": o.autoApprove = true
            case "--print-invite": o.printInvite = true
            case "--invite-host": o.inviteHost = try value(a)
            case "--name": o.name = try value(a)
            case "--snapshot": o.snapshot = try value(a)
            case "--snapshot-window": o.snapshotWindow = try value(a)
            case "--headless": o.headless = true
            case "--data-dir": o.dataDir = try value(a)
            case "--log-actions": o.logActions = true
            case "--show-pairing": o.showPairing = true
            // Xcode and LaunchServices add these when launching an app bundle.
            case let s where s.hasPrefix("-psn_") || s == "-NSDocumentRevisionsDebugMode":
                _ = s.hasPrefix("-psn_") ? nil : it.next()
            default:
                throw ParseError(description: "unknown argument \(a)")
            }
        }
        return o
    }
}
