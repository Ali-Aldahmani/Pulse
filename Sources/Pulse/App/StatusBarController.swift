import AppKit
import PulseCore
import SwiftUI

/// One menu bar item per reading the user turned on, side by side in Settings order.
/// Items are plain NSStatusItem buttons (no SwiftUI) and only redraw when their text changes.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private struct Entry {
        let setting: ReadingSetting
        let item: NSStatusItem
    }

    private let store: MetricsStore
    private let prefs: Preferences
    private let windows: WindowController
    private var entries: [Entry] = []
    private var fallback: NSStatusItem?
    private var lastText: [Reading: String] = [:]
    private var lastColor: [Reading: NSColor?] = [:]
    private var popover: NSPopover?
    private var hoverPanel: HoverPanel?
    private var hoverHost: HoverHostingView?
    private var hoverButton: NSStatusBarButton?
    private var hoverDelay: DispatchWorkItem?
    private var hoverCloseDelay: DispatchWorkItem?
    private var hoverState: HoverCardState?
    private var hoverShownFor: Reading?
    private var pointerOnItem = false
    private var pointerOnCard = false
    private var builtFrom: [ReadingSetting] = []
    private var builtFahrenheit = false
    private var builtMemoryPercent = true

    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

    init(store: MetricsStore, prefs: Preferences, windows: WindowController) {
        self.store = store
        self.prefs = prefs
        self.windows = windows
    }

    /// Recreates the items when the menu bar choices changed.
    func rebuildIfNeeded() {
        let menuSettings = prefs.readings.filter { $0.menuBar && $0.reading.supportsMenuBar }
        if menuSettings == builtFrom && (fallback != nil || !entries.isEmpty)
            && builtFahrenheit == prefs.fahrenheit && builtMemoryPercent == prefs.memoryAsPercent { return }
        builtFrom = menuSettings
        builtFahrenheit = prefs.fahrenheit
        builtMemoryPercent = prefs.memoryAsPercent

        popover?.performClose(nil)
        closeHover()
        pointerOnItem = false
        for e in entries { NSStatusBar.system.removeStatusItem(e.item) }
        entries.removeAll()
        lastText.removeAll()
        lastColor.removeAll()
        if let f = fallback { NSStatusBar.system.removeStatusItem(f); fallback = nil }

        guard !menuSettings.isEmpty else {
            // Nothing chosen: keep one icon so Pulse stays reachable.
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "gauge.with.needle", accessibilityDescription: "Pulse")
            configureButton(item, tooltip: "Pulse")
            fallback = item
            return
        }

        // A new status item appears to the left of the existing ones, so create the
        // last one first to get Settings order from left to right.
        for setting in menuSettings.reversed() {
            // An explicit width, set only when the text length changes: a variable-length
            // item resizes its window on every text change, which costs far more than drawing.
            let item = NSStatusBar.system.statusItem(withLength: width(for: "00%", style: setting.style))
            configureButton(item, tooltip: setting.reading.title)
            if setting.style == .icon {
                let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                item.button?.image = NSImage(systemSymbolName: setting.reading.symbol,
                                             accessibilityDescription: setting.reading.title)?
                    .withSymbolConfiguration(config)
            }
            item.button?.imagePosition = .imageLeading
            if let b = item.button, hasHoverCard(setting.reading) {
                b.toolTip = nil   // the card replaces the tooltip
                b.addTrackingArea(NSTrackingArea(rect: .zero,
                                                 options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                 owner: self, userInfo: ["reading": setting.reading.rawValue]))
            }
            entries.insert(Entry(setting: setting, item: item), at: 0)
        }
        update(store.snapshot)
    }

    /// Width that fits `text` plus the icon or graph, with a small margin.
    /// Digits are monospaced, so this only changes when the number of characters does.
    private func width(for text: String, style: MenuBarStyle) -> CGFloat {
        var w = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 4
        switch style {
        case .icon: w += 17
        case .graph: w += 29
        default: break
        }
        return w
    }

    private func configureButton(_ item: NSStatusItem, tooltip: String) {
        guard let b = item.button else { return }
        b.toolTip = tooltip
        b.target = self
        b.action = #selector(togglePopover(_:))
        b.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    func update(_ s: Snapshot) {
        let presenter = Presenter(prefs: prefs)
        for e in entries {
            let r = e.setting.reading
            guard let button = e.item.button else { continue }
            if e.setting.style == .graph {
                let (values, range) = presenter.series(r, store.history, count: 24)
                button.image = Self.graphImage(values, range: range ?? .auto(values, fromZero: r != .cpuTemp))
            }
            let text = presenter.menuText(r, s, style: e.setting.style)
            let color = presenter.level(r, s).nsColor
            if lastText[r] == text, lastColor[r] == color { continue }
            lastText[r] = text
            lastColor[r] = color
            var attrs: [NSAttributedString.Key: Any] = [.font: font]
            if let color { attrs[.foregroundColor] = color }
            button.attributedTitle = NSAttributedString(string: text, attributes: attrs)
            let w = width(for: text, style: e.setting.style)
            if abs(e.item.length - w) >= 1 { e.item.length = w }
        }
        refitHover()
    }

    /// Small template image, so it follows the menu bar's light/dark appearance.
    private static func graphImage(_ values: [Double], range: ClosedRange<Double>) -> NSImage {
        let size = NSSize(width: 26, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            guard values.count > 1 else { return true }
            let span = max(range.upperBound - range.lowerBound, 1e-9)
            let path = NSBezierPath()
            let step = rect.width / CGFloat(values.count - 1)
            for (i, v) in values.enumerated() {
                let y = CGFloat((min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / span)
                let p = NSPoint(x: CGFloat(i) * step, y: 1 + y * (rect.height - 2))
                i == 0 ? path.move(to: p) : path.line(to: p)
            }
            let fill = path.copy() as! NSBezierPath
            fill.line(to: NSPoint(x: rect.maxX, y: 0))
            fill.line(to: NSPoint(x: 0, y: 0))
            fill.close()
            NSColor.black.withAlphaComponent(0.3).setFill()
            fill.fill()
            NSColor.black.setStroke()
            path.lineWidth = 1.2
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: Previews

    func savePreviews(then next: @escaping @MainActor () -> Void) {
        for (i, e) in entries.enumerated() {
            if let b = e.item.button {
                print("menu item \(i): \(e.setting.reading.rawValue) x=\(Int(b.window?.frame.minX ?? -1)) '\(b.attributedTitle.string)'")
                Previews.save(b, "menubar-\(i)-\(e.setting.reading.rawValue)")
            }
        }
        guard let first = entries.first?.item.button else { return next() }
        togglePopover(first)
        Previews.after(1.5) {
            if let w = self.popover?.contentViewController?.view.window {
                let screen = w.screen?.visibleFrame ?? .zero
                print("dropdown frame y=\(Int(w.frame.minY))...\(Int(w.frame.maxY)) height=\(Int(w.frame.height)); screen visible y=\(Int(screen.minY))...\(Int(screen.maxY))")
            }
            Previews.render(PopoverView(store: self.store, prefs: self.prefs, openDashboard: {}, openSettings: {}),
                            "dropdown", width: 380, dark: false)
            self.popover?.performClose(nil)
            next()
        }
    }

    // MARK: Hover card

    private func hasHoverCard(_ r: Reading) -> Bool {
        r.supportsMenuBar
    }

    /// Cards you can move the pointer onto (and screenshot).
    private func cardStaysOpen(_ r: Reading) -> Bool { hasHoverCard(r) }

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        let info = event.trackingArea?.userInfo
        if info?["card"] != nil {
            pointerOnCard = true
            hoverCloseDelay?.cancel()
            hoverState?.pointerInside = true
            return
        }
        guard let raw = info?["reading"] as? String,
              let r = Reading(rawValue: raw), hasHoverCard(r),
              let button = entries.first(where: { $0.setting.reading == r })?.item.button,
              popover?.isShown != true else { return }
        pointerOnItem = true
        hoverCloseDelay?.cancel()
        if hoverShownFor == r { return }   // came back from the card to its own item
        hoverDelay?.cancel()
        // A short pause so sweeping the pointer across the menu bar doesn't flash it.
        let work = DispatchWorkItem { [weak self, weak button] in
            MainActor.assumeIsolated {
                guard let self, let button else { return }
                self.showHover(r, on: button)
            }
        }
        hoverDelay = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        if event.trackingArea?.userInfo?["card"] != nil {
            pointerOnCard = false
            hoverState?.pointerInside = false
        } else {
            pointerOnItem = false
            hoverDelay?.cancel()
            hoverDelay = nil
        }
        closeHoverSoon()
    }

    /// Cards you can move onto get a short grace period to cross the gap from the item.
    private func closeHoverSoon() {
        guard let r = hoverShownFor, cardStaysOpen(r) else { return closeHover() }
        hoverCloseDelay?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.pointerOnItem, !self.pointerOnCard else { return }
                self.closeHover()
            }
        }
        hoverCloseDelay = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func showHover(_ r: Reading, on button: NSStatusBarButton) {
        guard popover?.isShown != true else { return }
        // Moving from one item to the next slides the open card instead of reopening it.
        let sliding = hoverPanel?.isVisible == true
        if !sliding { closeHover() }
        hoverButton?.highlight(false)

        let state = HoverCardState(canSnapshot: cardStaysOpen(r))
        let root = AnyView(ReadingHoverView(reading: r, store: store, prefs: prefs, state: state))
        let panel = hoverPanel ?? HoverPanel()
        let host: HoverHostingView
        if let existing = hoverHost {
            existing.rootView = root
            host = existing
        } else {
            host = HoverHostingView(rootView: root)
            panel.contentView = host
            if cardStaysOpen(r) {
                host.addTrackingArea(NSTrackingArea(rect: .zero,
                                                    options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                    owner: self, userInfo: ["card": true]))
            }
        }

        let frame = hoverFrame(size: host.fittingSize, under: button)
        if sliding && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
        if !sliding {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        panel.invalidateShadow()

        button.highlight(true)
        hoverPanel = panel
        hoverHost = host
        hoverButton = button
        hoverState = state
        hoverShownFor = r
        store.hoverReading = r
    }

    /// Centered under the item, a few points below the menu bar, kept on screen.
    private func hoverFrame(size: NSSize, under button: NSStatusBarButton) -> NSRect {
        guard let window = button.window else { return NSRect(origin: .zero, size: size) }
        let item = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? item
        let x = min(max(item.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        let y = item.minY - 6 - size.height
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    /// Follows the card's height when its rows change, keeping its top edge in place.
    private func refitHover() {
        guard let panel = hoverPanel, panel.isVisible, let host = hoverHost, let button = hoverButton else { return }
        let size = host.fittingSize
        guard abs(size.height - panel.frame.height) >= 1 || abs(size.width - panel.frame.width) >= 1 else { return }
        panel.setFrame(hoverFrame(size: size, under: button), display: true)
        panel.invalidateShadow()
    }

    private func closeHover() {
        hoverDelay?.cancel()
        hoverDelay = nil
        hoverCloseDelay?.cancel()
        hoverCloseDelay = nil
        hoverButton?.highlight(false)
        hoverButton = nil
        hoverPanel?.orderOut(nil)
        // Drop the views while hidden.
        hoverPanel?.contentView = nil
        hoverPanel = nil
        hoverHost = nil
        hoverState = nil
        hoverShownFor = nil
        pointerOnCard = false
        store.hoverReading = nil
    }

    // MARK: Dropdown

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        closeHover()
        if let p = popover, p.isShown {
            p.performClose(nil)
            return
        }
        let p = NSPopover()
        p.behavior = .transient
        p.animates = false
        p.delegate = self
        let root = PopoverView(
            store: store, prefs: prefs,
            openDashboard: { [weak self] in self?.popover?.performClose(nil); self?.windows.showDashboard() },
            openSettings: { [weak self] in self?.popover?.performClose(nil); self?.windows.showSettings() },
            // Space between the menu bar and the Dock, less a margin for the arrow and edges.
            maxHeight: ((sender.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800) - 30
        )
        let host = NSHostingController(rootView: root)
        host.sizingOptions = .preferredContentSize
        p.contentViewController = host
        store.dropdownOpen = true
        p.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        p.contentViewController?.view.window?.makeKey()
        popover = p
    }

    func popoverDidClose(_ notification: Notification) {
        // Drop the views entirely while closed.
        popover?.contentViewController = nil
        popover = nil
        store.dropdownOpen = false
    }
}
