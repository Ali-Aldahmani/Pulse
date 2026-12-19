import AppKit

if let i = CommandLine.arguments.firstIndex(of: "--benchmark") {
    let seconds = CommandLine.arguments.dropFirst(i + 1).first.flatMap(Int.init) ?? 10
    Benchmark.run(seconds: seconds)
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
