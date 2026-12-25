import AppKit
import Foundation
import ReceiverKit

// Line-buffered so ACTION/EVENT/INVITE lines reach a pipe as they happen.
setvbuf(stdout, nil, _IOLBF, 0)

let options: ReceiverOptions
do {
    options = try ReceiverOptions.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error)\n\(ReceiverOptions.usage)\n".utf8))
    exit(2)
}

MainActor.assumeIsolated {
    if let path = options.snapshot ?? options.snapshotWindow {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        do { try Snapshot.render(to: path, options: options); exit(0) } catch {
            FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8))
            exit(1)
        }
    }

    let store = options.dataDir.map { ReceiverStore(directory: URL(fileURLWithPath: $0, isDirectory: true)) } ?? ReceiverStore()
    let model = AppModel(options: options)
    launchModel = model
    model.start(store: store)

    if options.headless {
        signal(SIGPIPE, SIG_IGN)
        RunLoop.main.run()
    }
}
ReceiverApp.main()
