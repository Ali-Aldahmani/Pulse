import AppKit
import Observation
import SwiftUI

/// State of the open hover card that the card's own view reads:
/// whether the pointer is on it (shows the camera) and the brief "saved" tick.
@MainActor
@Observable
final class HoverCardState {
    let canSnapshot: Bool
    var pointerInside = false
    var saved = false
    @ObservationIgnored private var resetTick: DispatchWorkItem?

    init(canSnapshot: Bool) {
        self.canSnapshot = canSnapshot
    }

    func snapshot(_ card: HoverCard) {
        guard CardSnapshot.saveAndCopy(card) != nil else { NSSound.beep(); return }
        saved = true
        resetTick?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saved = false } }
        resetTick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

/// Draws a hover card as a PNG (no screen capture, so no Screen Recording permission),
/// saves it where macOS saves screenshots and puts it on the clipboard.
@MainActor
enum CardSnapshot {
    static func image(_ card: HoverCard, dark: Bool, scale: CGFloat) -> NSBitmapImageRep? {
        let shape = RoundedRectangle(cornerRadius: HoverGlass<EmptyView>.cornerRadius, style: .continuous)
        let content = card
            .background(dark ? Color(red: 0.16, green: 0.16, blue: 0.17) : Color(red: 0.97, green: 0.97, blue: 0.98), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(dark ? 0.14 : 0.08), lineWidth: 1))
            .shadow(color: .black.opacity(dark ? 0.45 : 0.18), radius: 14, y: 6)
            .padding(28)
            .environment(\.colorScheme, dark ? .dark : .light)
        let r = ImageRenderer(content: content)
        r.scale = scale
        r.isOpaque = false
        return r.cgImage.map(NSBitmapImageRep.init(cgImage:))
    }

    @discardableResult
    static func saveAndCopy(_ card: HoverCard) -> URL? {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let rep = image(card, dark: dark, scale: scale),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }

        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        if let tiff = rep.representation(using: .tiff, properties: [:]) { pb.setData(tiff, forType: .tiff) }

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = folder().appendingPathComponent("Pulse \(card.title) \(f.string(from: Date())).png")
        do { try png.write(to: url) } catch { return nil }
        return url
    }

    /// The folder chosen in the Screenshot app, else the Desktop.
    static func folder() -> URL {
        let fm = FileManager.default
        if let path = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String {
            var isDir: ObjCBool = false
            let expanded = (path as NSString).expandingTildeInPath
            if fm.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return fm.urls(for: .desktopDirectory, in: .userDomainMask).first ?? fm.homeDirectoryForCurrentUser
    }
}
