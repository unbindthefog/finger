import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = KeyMonitor()
    private let hover = Hover()
    private var defaultsObserver: Any?
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private let settings = SettingsWindow()
    private var pendingPlace = false

    func applicationDidFinishLaunching(_ n: Notification) {
        monitor.start()
        let host = DragHostingView(rootView: KeyboardView(monitor: monitor))
        host.canDrag = { [weak monitor] in monitor?.trusted ?? false }
        // Ändert sich der Inhalt (Banner, Lücke zwischen den Händen), passt sich das Fenster an.
        host.onResize = { [weak self] in self?.refit() }
        host.onDoubleClick = { [weak self] in self?.hidePanel() }
        // Die Fenstergröße bestimmt allein refit(); sonst zieht NSHostingView das Fenster selbst nach,
        // immer mit fester oberer linker Ecke, und das Größenziehen links oder unten liefe verkehrt.
        host.sizingOptions = [.intrinsicContentSize]
        host.setFrameSize(host.fittingSize)

        panel = NSPanel(contentRect: host.frame,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.contentView = host
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        host.onHover = { [weak self] inside in
            self?.hover.inside = inside
            self?.applyOpacity(animated: true)
        }
        applyOpacity()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyOpacity() } }
        place()
        panel.orderFrontRegardless()
        setupStatusItem()
    }

    /// Unter der Maus voll deckend, sonst wie eingestellt.
    private func applyOpacity(animated: Bool = false) {
        let set = UserDefaults.standard.object(forKey: Settings.opacityKey) as? Double ?? Settings.defaultOpacity
        let target = hover.inside ? 1 : set
        guard panel.alphaValue != target else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = target
            }
        } else {
            panel.alphaValue = target
        }
    }

    private func refit() {
        guard let host = panel.contentView as? DragHostingView<KeyboardView> else { return }
        let size = host.fittingSize
        var f = panel.frame
        guard f.size != size else {
            if pendingPlace { pendingPlace = false; place() }
            return
        }
        if let c = host.resizeCorner {
            // Beim Größenändern bleibt die gegenüberliegende Ecke stehen.
            if !c.right { f.origin.x = f.maxX - size.width }
            if !c.top { f.origin.y = f.maxY - size.height }
        } else {
            f.origin.x += ((f.width - size.width) / 2).rounded() // breiter oder schmaler um die Mitte
        }
        f.size = size
        panel.setFrame(f, display: true)
        if pendingPlace { pendingPlace = false; place() }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Finger")
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "Tastatur zeigen", action: #selector(togglePanel(_:)), keyEquivalent: "")
        toggle.target = self
        toggle.state = .on
        toggleItem = toggle
        menu.addItem(toggle)
        let reset = NSMenuItem(title: "Zurück an den unteren Rand, Originalgröße", action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)
        let prefs = NSMenuItem(title: "Einstellungen …", action: #selector(showSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Finger beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private weak var toggleItem: NSMenuItem?

    @objc private func togglePanel(_ item: NSMenuItem) {
        if panel.isVisible { hidePanel() }
        else { monitor.start(); panel.orderFrontRegardless(); toggleItem?.state = .on }
    }

    /// Ausblenden per Menü oder Doppelklick; zurück kommt sie über das Menüleistensymbol.
    private func hidePanel() {
        panel.orderOut(nil)
        monitor.stop()
        toggleItem?.state = .off
    }

    @objc private func resetPosition() {
        // Hat sich die Größe geändert, setzt refit() die Lage, sobald die neue Größe da ist.
        if Settings.scale != 1 {
            pendingPlace = true
            UserDefaults.standard.set(1.0, forKey: Settings.scaleKey)
        } else {
            place()
        }
    }

    @objc private func showSettings() { settings.show() }

    private func place() {
        guard let screen = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let s = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: screen.midX - s.width / 2, y: screen.minY + 20))
    }
}

/// Tasten lassen sich greifen und ziehen. Solange der Freigabe-Knopf zu sehen ist,
/// bekommt SwiftUI die Klicks, damit er sicher auslöst.
final class DragHostingView<Content: View>: NSHostingView<Content> {
    var canDrag: () -> Bool = { true }
    var onResize: () -> Void = {}
    var onHover: (Bool) -> Void = { _ in }
    var onDoubleClick: () -> Void = {}

    // Eigene Tracking-Area: wirkt auch, solange das Panel nicht aktiv ist.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: ["hover": true]))
    }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); onHover(true) }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event); onHover(false)
        if resizeCorner == nil { NSCursor.arrow.set() }
    }
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in self?.onResize() }
    }
    // Größe an den Ecken: Ziehen ändert den Maßstab, die gegenüberliegende Ecke bleibt stehen.
    private let cornerSize: CGFloat = 10
    private(set) var resizeCorner: (right: Bool, top: Bool)?
    private var resizeStart: (mouse: NSPoint, size: CGSize, scale: Double)?
    private var cursorIsResize = false

    /// Rechteck um die Tasten in Fensterkoordinaten (Ursprung unten links).
    private func gripRect() -> NSRect {
        guard let window else { return .zero }
        let r = Grip.rect, s = Settings.scale
        return NSRect(x: r.minX * s, y: window.frame.height - r.maxY * s, width: r.width * s, height: r.height * s)
    }

    private func corner(at event: NSEvent) -> (right: Bool, top: Bool)? {
        let p = event.locationInWindow, g = gripRect()
        guard g.insetBy(dx: -1, dy: -1).contains(p) else { return nil }
        let left = p.x < g.minX + cornerSize, right = p.x > g.maxX - cornerSize
        let bottom = p.y < g.minY + cornerSize, top = p.y > g.maxY - cornerSize
        guard (left || right) && (top || bottom) else { return nil }
        return (right, top)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard canDrag(), let c = corner(at: event) else {
            if cursorIsResize { NSCursor.arrow.set(); cursorIsResize = false }
            return
        }
        cursorIsResize = true
        if #available(macOS 15, *) {
            let pos: NSCursor.FrameResizePosition = c.top ? (c.right ? .topRight : .topLeft)
                                                          : (c.right ? .bottomRight : .bottomLeft)
            NSCursor.frameResize(position: pos, directions: .all).set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let c = resizeCorner, let start = resizeStart else { return super.mouseDragged(with: event) }
        // Waagrecht oder senkrecht, je nachdem, was weiter gezogen wurde.
        let dx = (NSEvent.mouseLocation.x - start.mouse.x) * (c.right ? 1 : -1)
        let dy = (NSEvent.mouseLocation.y - start.mouse.y) * (c.top ? 1 : -1)
        let byWidth = (start.size.width + dx) / start.size.width
        let byHeight = (start.size.height + dy) / start.size.height
        let factor = abs(byWidth - 1) >= abs(byHeight - 1) ? byWidth : byHeight
        let scale = Settings.clampedScale(start.scale * factor)
        UserDefaults.standard.set(scale, forKey: Settings.scaleKey)
    }

    override func mouseUp(with event: NSEvent) {
        guard resizeCorner != nil else { return super.mouseUp(with: event) }
        resizeStart = nil
        // Das letzte Anpassen läuft verzögert: die Ecke erst danach freigeben, sonst springt das Fenster.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            if self?.resizeStart == nil { self?.resizeCorner = nil } // nicht, wenn schon neu gezogen wird
        }
        if let window { onHover(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))) }
    }

    override func mouseDown(with event: NSEvent) {
        if canDrag(), let c = corner(at: event), let window {
            resizeCorner = c
            resizeStart = (NSEvent.mouseLocation, window.frame.size,
                           Settings.scale)
            return
        }
        guard canDrag(), let window else { return super.mouseDown(with: event) }
        // Gegriffen wird nur innerhalb des Rechtecks um die Tasten.
        guard gripRect().contains(event.locationInWindow) else { return }
        if event.clickCount == 2 {
            onHover(false)
            onDoubleClick()
            return
        }
        window.performDrag(with: event)
        // Während des Ziehens kann mouseExited ausbleiben: Lage danach neu bestimmen.
        onHover(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
