import AppKit
import SwiftUI

/// Developer tool: `Pulse --previews <folder>` runs the app normally for a few seconds,
/// then saves PNGs of the menu bar items, the dropdown, every dashboard page and
/// Settings, and quits. Used for checking layout and for README screenshots.
@MainActor
enum Previews {
    static var folder: URL? = {
        guard let i = CommandLine.arguments.firstIndex(of: "--previews"),
              i + 1 < CommandLine.arguments.count else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)
    }()

    static func save(_ view: NSView, _ name: String) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// SwiftUI-only rendering (text, shapes, charts). AppKit-backed controls such as
    /// segmented pickers and lists draw as placeholders.
    static func render<V: View>(_ view: V, _ name: String, width: CGFloat, dark: Bool) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let content = view
            .frame(width: width)
            .padding(16)
            .background(dark ? Color(white: 0.12) : Color(white: 0.97))
            .environment(\.colorScheme, dark ? .dark : .light)
        let r = ImageRenderer(content: content)
        r.scale = 2
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    static func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(body) }
    }
}
