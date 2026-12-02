import AppKit
import SwiftUI

enum Settings {
    static let splitKey = "handsSplit"
    static let opacityKey = "opacity"
    static let solidKey = "solidKeys"
    static let scaleKey = "scale"
    static let homeOnlyKey = "homeOnly"
    static let lineKey = "showLine"
    static let nameKey = "showFingerName"
    static let scaleRange = 0.6...2.5
    /// Gespeicherter Maßstab, begrenzt auf den erlaubten Bereich.
    static func clampedScale(_ v: Double) -> Double { min(max(v, scaleRange.lowerBound), scaleRange.upperBound) }
    static var scale: Double { clampedScale(UserDefaults.standard.object(forKey: scaleKey) as? Double ?? 1) }
    static let vividKey = "vividColors"
    static let defaultOpacity = 0.85
}

/// Liegt die Maus über der Tastatur? Dann ist das Fenster voll deckend.
@MainActor
final class Hover: ObservableObject {
    @Published var inside = false
}

struct SettingsView: View {
    @AppStorage(Settings.splitKey) private var split = true
    @AppStorage(Settings.solidKey) private var solid = false
    @AppStorage(Settings.homeOnlyKey) private var homeOnly = false
    @AppStorage(Settings.vividKey) private var vivid = false
    @AppStorage(Settings.lineKey) private var showLine = true
    @AppStorage(Settings.nameKey) private var showName = true
    @AppStorage(Settings.opacityKey) private var opacity = Settings.defaultOpacity

    var body: some View {
        Form {
            Picker("Ansicht", selection: $homeOnly) {
                Text("Tastatur").tag(false)
                Text("Grundreihe").tag(true)
            }
            .pickerStyle(.segmented)
            Picker("Tasten", selection: $solid) {
                Text("Glas").tag(false)
                Text("Voll").tag(true)
            }
            .pickerStyle(.segmented)
            Picker("Farben", selection: $vivid) {
                Text("keybr").tag(false)
                Text("Bunt").tag(true)
            }
            .pickerStyle(.segmented)
            Toggle("Hände trennen", isOn: $split)
            Toggle("Linie von der Grundreihe", isOn: $showLine)
            Toggle("Fingername oben", isOn: $showName)
            Slider(value: $opacity, in: 0.2...1) { Text("Deckkraft") }
        }
        .formStyle(.grouped)
        .frame(width: 320)
        .fixedSize()
    }
}

/// Eigenes Fenster, weil die App ohne SwiftUI-`App` und ohne Dock läuft.
@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Finger – Einstellungen"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
