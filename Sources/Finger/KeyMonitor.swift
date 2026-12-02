import AppKit
import ApplicationServices

/// Liest Tastendrücke systemweit mit. Hält nur, was gerade gedrückt ist — nichts wird gespeichert.
@MainActor
final class KeyMonitor: ObservableObject {
    @Published private(set) var pressed: Set<UInt16> = []
    /// Zuletzt angeschlagene Taste, für die Linie von der Grundstellung aus.
    @Published private(set) var last: UInt16?
    /// Zählt Anschläge, damit die Linie auch bei derselben Taste neu losläuft.
    @Published private(set) var hits = 0
    @Published private(set) var trusted = AXIsProcessTrusted()
    /// Shift auf der Seite der Taste gedrückt: diese Shift-Taste schüttelt sich,
    /// die richtige (andere Hand) leuchtet kurz als Umriss auf.
    @Published private(set) var wrongShift: UInt16?
    @Published private(set) var shiftHint: UInt16?
    @Published private(set) var wrongShifts = 0

    private var monitors: [Any] = []
    private var globalMonitor: Any?
    private var pollTimer: Timer?
    private var flashItem: DispatchWorkItem?
    private var hintItem: DispatchWorkItem?
    /// Ohne Shift-Regel: Daumen, ⇥ ↩ ⌫ (Shift+⇥ ist ein Kürzel, kein Zeichen).
    private static let shiftFree: Set<UInt16> = [48, 36, 51, 49]
    private static let knownCodes = Set(Layout.allKeys.map(\.code))

    private static let modifierFlags: [UInt16: NSEvent.ModifierFlags] = [
        56: .shift, 60: .shift, 57: .capsLock,
        55: .command, 54: .command, 58: .option, 61: .option, 59: .control,
    ]

    /// Ausgeblendet liest die App nicht mit: Monitore weg, Zustand leer.
    func stop() {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        globalMonitor = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        pollTimer?.invalidate()
        pollTimer = nil
        pressed = []
        last = nil
        hintItem?.cancel()
        shiftHint = nil
        wrongShift = nil
    }

    func start() {
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
        installGlobal()
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
            return e
        }) { monitors.append(l) }

        // Die Freigabe kann jederzeit in den Systemeinstellungen kommen oder gehen.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = AXIsProcessTrusted()
                if now != self.trusted {
                    self.trusted = now
                    self.pressed = []
                    if now { self.installGlobal() }
                }
                self.dropStaleKeys()
            }
        }
    }

    /// Neu anlegen, damit der Monitor auch nach nachträglicher Freigabe sicher liefert.
    private func installGlobal() {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
        }
    }

    /// Verlorene keyUps (Passwortfeld, Sperrbildschirm) nicht ewig leuchten lassen.
    private func dropStaleKeys() {
        guard !pressed.isEmpty else { return }
        let stale = pressed.filter {
            switch $0 {
            case 57: false                          // Caps Lock blitzt nur kurz
            default: !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0))
            }
        }
        if !stale.isEmpty { pressed.subtract(stale) }
    }

    /// Fragt einmal per Systemdialog nach der Freigabe und öffnet die Einstellung.
    func requestAccess() {
        let opt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opt)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func handle(_ e: NSEvent) {
        let code = e.keyCode
        guard Self.knownCodes.contains(code) else { return }
        switch e.type {
        case .keyDown:
            pressed.insert(code)
            if !e.isARepeat {
                last = code; hits &+= 1
                checkShift(code, e.modifierFlags)
            }
        case .keyUp: pressed.remove(code)
        case .flagsChanged:
            guard let flag = Self.modifierFlags[code] else { return }
            if code == 57 {
                // Caps Lock meldet Zustand, nicht Druck: kurz aufleuchten lassen.
                flash(code)
            } else if e.modifierFlags.contains(flag) && !pressed.contains(code) {
                pressed.insert(code)
                last = code; hits &+= 1
            } else {
                pressed.remove(code)
                // Bei ⌘ + Taste fehlt oft das keyUp: beim Loslassen des Modifiers gleich abgleichen.
                dropStaleKeys()
            }
        default: break
        }
    }

    /// Zehnfingerregel: Shift drückt der kleine Finger der anderen Hand.
    /// Bewertet nur Zeichen; mit ⌘ oder ⌃ ist es ein Kürzel und bleibt frei.
    private func checkShift(_ code: UInt16, _ flags: NSEvent.ModifierFlags) {
        guard flags.contains(.shift), flags.isDisjoint(with: [.command, .control]),
              Self.modifierFlags[code] == nil, !Self.shiftFree.contains(code) else { return }
        let left = pressed.contains(56), right = pressed.contains(60)
        guard left != right else { return }            // beide oder keine erkannt: nicht raten
        let used: UInt16 = left ? 56 : 60
        guard Home.isRight(code) == right else { return }
        wrongShift = used
        wrongShifts &+= 1
        hintItem?.cancel()
        shiftHint = left ? 60 : 56
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.shiftHint = nil; self?.wrongShift = nil }
        }
        hintItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: item)
    }

    private func flash(_ code: UInt16) {
        flashItem?.cancel()
        pressed.insert(code)
        last = code; hits &+= 1
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { _ = self?.pressed.remove(code) }
        }
        flashItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }
}
