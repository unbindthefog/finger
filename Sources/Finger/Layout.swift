import SwiftUI

/// Finger, der für eine Taste zuständig ist.
enum Finger {
    case pinky, ring, middle, index, thumb

    /// Die ersten Farben der App: Rot, Orange, Grün, Blau, Violett.
    private var vivid: Color {
        switch self {
        case .pinky:  Color(red: 0.93, green: 0.42, blue: 0.47) // rot
        case .ring:   Color(red: 0.98, green: 0.72, blue: 0.30) // orange
        case .middle: Color(red: 0.55, green: 0.80, blue: 0.40) // grün
        case .index:  Color(red: 0.36, green: 0.62, blue: 0.95) // blau
        case .thumb:  Color(red: 0.70, green: 0.62, blue: 0.90) // violett
        }
    }

    var name: String {
        switch self {
        case .pinky: "kleiner Finger"
        case .ring: "Ringfinger"
        case .middle: "Mittelfinger"
        case .index: "Zeigefinger"
        case .thumb: "Daumen"
        }
    }

    /// Farben angelehnt an keybr, oder „Bunt“ (Einstellung). Die Zeigefinger teilen sich eine Farbe;
    /// welche Hand zuständig ist, zeigen Lücke, Linie und Fingername.
    var color: Color {
        if UserDefaults.standard.bool(forKey: Settings.vividKey) { return vivid }
        return switch self {
        case .pinky:  Color(red: 0.52, green: 0.70, blue: 0.42) // grün
        case .ring:   Color(red: 0.70, green: 0.70, blue: 0.28) // oliv
        case .middle: Color(red: 0.90, green: 0.68, blue: 0.30) // orange
        case .index:  Color(red: 0.45, green: 0.62, blue: 0.85) // blau, beide Hände gleich
        case .thumb:  Color(red: 0.75, green: 0.38, blue: 0.30) // rotbraun
        }
    }
}

/// Eine Taste. Zugeordnet über den Keycode (Position), nicht über das Zeichen.
struct Key: Identifiable {
    let id = UUID()
    let label: String
    let code: UInt16
    let finger: Finger
    var width: CGFloat = 1
    var homing = false
    /// Platzhalter ohne Taste (Platz von fn und den Pfeiltasten, Unterteil von ↩).
    static let blank: UInt16 = 0xFFFF
    var right: Bool { Home.isRight(code) }
    var color: Color { finger.color }
    /// Punkte auf den Grundtasten ohne Strich: kleiner Finger 1, Ringfinger 2, Mittelfinger 3.
    var dots: Int {
        guard [0, 1, 2, 40, 37, 41].contains(code) else { return 0 }
        return switch finger { case .pinky: 1; case .ring: 2; case .middle: 3; default: 0 }
    }
}

/// Grundstellungstaste des Fingers, der `code` anschlägt (nil für den Daumen).
enum Home {
    private static let rightHand: Set<UInt16> = [
        22, 26, 28, 25, 29, 27, 24, 51,       // 6 7 8 9 0 ß ´ ⌫
        16, 32, 34, 31, 35, 33, 30, 36,       // Z U I O P Ü + ↩
        4, 38, 40, 37, 41, 39, 42,            // H J K L Ö Ä #
        45, 46, 43, 47, 44, 60,               // N M , . - ⇧
        54, 61,                               // ⌘ ⌥ rechts
    ]
    private static let left: [Finger: UInt16] = [.pinky: 0, .ring: 1, .middle: 2, .index: 3]
    private static let right: [Finger: UInt16] = [.pinky: 41, .ring: 37, .middle: 40, .index: 38]
    private static let finger: [UInt16: Finger] = Dictionary(
        Layout.allKeys.map { ($0.code, $0.finger) }, uniquingKeysWith: { a, _ in a })

    static func finger(for code: UInt16) -> Finger? { finger[code] }
    static func isRight(_ code: UInt16) -> Bool { rightHand.contains(code) }

    static func key(for code: UInt16) -> UInt16? {
        guard let f = finger[code] else { return nil }
        return (rightHand.contains(code) ? right : left)[f]
    }
}

/// Deutsche QWERTZ-Tastatur (ISO). Keycodes nach Carbon kVK_*.
enum Layout {
    private static func k(_ l: String, _ c: UInt16, _ f: Finger, _ w: CGFloat = 1, homing: Bool = false) -> Key {
        Key(label: l, code: c, finger: f, width: w, homing: homing)
    }

    static let allKeys: [Key] = rows.flatMap { $0 }

    /// Anordnung wie MacBook Pro 14" (ISO, deutsch). Breiten in Tastenteilung, jede Zeile 14,4.
    static let rows: [[Key]] = [
        [k("^", 10, .pinky), k("1", 18, .pinky), k("2", 19, .ring), k("3", 20, .middle),
         k("4", 21, .index), k("5", 23, .index), k("6", 22, .index), k("7", 26, .index),
         k("8", 28, .middle), k("9", 25, .ring), k("0", 29, .pinky), k("ß", 27, .pinky),
         k("´", 24, .pinky), k("⌫", 51, .pinky, 1.4)],
        [k("⇥", 48, .pinky, 1.4), k("Q", 12, .pinky), k("W", 13, .ring), k("E", 14, .middle),
         k("R", 15, .index), k("T", 17, .index), k("Z", 16, .index), k("U", 32, .index),
         k("I", 34, .middle), k("O", 31, .ring), k("P", 35, .pinky), k("Ü", 33, .pinky),
         k("+", 30, .pinky), k("↩", 36, .pinky, 1)],
        [k("⇪", 57, .pinky, 1.65), k("A", 0, .pinky), k("S", 1, .ring), k("D", 2, .middle),
         k("F", 3, .index, homing: true), k("G", 5, .index), k("H", 4, .index),
         k("J", 38, .index, homing: true), k("K", 40, .middle), k("L", 37, .ring),
         k("Ö", 41, .pinky), k("Ä", 39, .pinky), k("#", 42, .pinky),
         Key(label: "", code: Key.blank, finger: .pinky, width: 0.75)], // Unterteil von ↩, gezeichnet mit ↩
        [k("⇧", 56, .pinky, 1.15), k("<", 50, .pinky), k("Y", 6, .pinky), k("X", 7, .ring),
         k("C", 8, .middle), k("V", 9, .index), k("B", 11, .index), k("N", 45, .index),
         k("M", 46, .index), k(",", 43, .middle), k(".", 47, .ring), k("-", 44, .pinky),
         k("⇧", 60, .pinky, 2.25)],
        // ⌘ mit dem Daumen, ⌃ ⌥ mit dem kleinen Finger. Links der Platz von fn, rechts der Pfeiltasten.
        [Key(label: "", code: Key.blank, finger: .pinky, width: 1), k("⌃", 59, .pinky), k("⌥", 58, .pinky), k("⌘", 55, .thumb, 1.25),
         k("", 49, .thumb, 4.9),
         k("⌘", 54, .thumb, 1.25), k("⌥", 61, .pinky),
         Key(label: "", code: Key.blank, finger: .pinky, width: 3)],
    ]
}

/// Tasten, über die ein Finger auf dem Weg von seiner Grundstellung zur Zieltaste hinweg muss.
enum FingerPath {
    /// Tastenmitten in Tastenteilungen (x) und Reihen (y), ohne Handlücke.
    private static let centers: [UInt16: CGPoint] = {
        var c: [UInt16: CGPoint] = [:]
        for (r, row) in Layout.rows.enumerated() {
            var x: CGFloat = 0
            for key in row {
                if key.code != Key.blank, c[key.code] == nil { c[key.code] = CGPoint(x: x + key.width / 2, y: CGFloat(r)) }
                x += key.width
            }
        }
        return c
    }()

    /// Für jede Taste die überquerten Tasten: Mitte näher als eine halbe Teilung an der
    /// Strecke Grundstellung–Ziel, ohne die beiden Enden.
    private static let crossed: [UInt16: Set<UInt16>] = {
        var out: [UInt16: Set<UInt16>] = [:]
        for (code, to) in centers {
            guard let home = Home.key(for: code), home != code, let from = centers[home] else { continue }
            let d = CGPoint(x: to.x - from.x, y: to.y - from.y)
            let len2 = d.x * d.x + d.y * d.y
            var set: Set<UInt16> = []
            for (other, p) in centers where other != code && other != home {
                let t = ((p.x - from.x) * d.x + (p.y - from.y) * d.y) / len2
                guard t > 0, t < 1 else { continue }
                let q = CGPoint(x: from.x + t * d.x, y: from.y + t * d.y)
                if hypot(p.x - q.x, p.y - q.y) < 0.5 { set.insert(other) }
            }
            out[code] = set
        }
        return out
    }()

    static func crossed(to code: UInt16?) -> Set<UInt16> { code.flatMap { crossed[$0] } ?? [] }
}
