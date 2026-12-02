import SwiftUI

/// Rechteck um die Tasten (ohne Rand und Fingernamen), unskaliert, oben links als Ursprung.
@MainActor enum Grip { static var rect: CGRect = .zero }

/// Mittelpunkte der Tasten je Keycode (bei ↩ die Mitte des oberen Teils).
private struct KeyCenters: PreferenceKey {
    static let defaultValue: [UInt16: Anchor<CGPoint>] = [:]
    static func reduce(value: inout [UInt16: Anchor<CGPoint>], nextValue: () -> [UInt16: Anchor<CGPoint>]) {
        value.merge(nextValue()) { a, _ in a }
    }
}

struct KeyboardView: View {
    @ObservedObject var monitor: KeyMonitor
    private let unit: CGFloat = 21
    private let gap: CGFloat = 2.5
    @AppStorage(Settings.splitKey) private var splitOn = true
    @AppStorage(Settings.solidKey) private var solid = false
    /// Ansicht „Grundreihe“: nur A S D F / J K L Ö; jede andere Taste erscheint beim
    /// Anschlag an ihrem Platz, auf Wunsch mit der Linie von ihrer Grundstellungstaste aus.
    @AppStorage(Settings.homeOnlyKey) private var homeOnly = false
    @AppStorage(Settings.lineKey) private var showLine = true
    @AppStorage(Settings.nameKey) private var showName = true
    private static let homeRow: Set<UInt16> = [0, 1, 2, 3, 38, 40, 37, 41]
    // Nur zum Neuzeichnen beim Umschalten; die Farbe selbst liest Finger.color.
    @AppStorage(Settings.vividKey) private var vivid = false
    /// Zusätzliche Breite zwischen den Händen.
    private var extra: CGFloat { splitOn ? 14 : 0 }

    @AppStorage(Settings.scaleKey) private var storedScale = 1.0
    private var scale: Double { Settings.clampedScale(storedScale) }
    @State private var natural: CGSize = .zero
    @State private var nameFaded = false

    var body: some View {
        VStack(spacing: 0) {
            if showName { fingerName }
            keyboard
        }
        .fixedSize()
        .coordinateSpace(name: "root")
        // Hier nicht über PreferenceKey: dessen onPreferenceChange kam in diesem Aufbau nie an.
        .background(GeometryReader { g in
            Color.clear
                .onAppear { natural = g.size }
                .onChange(of: g.size) { _, new in natural = new }
        })
        // Größe über die Ecken: die ganze Tastatur maßstäblich.
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: natural == .zero ? nil : natural.width * scale,
               height: natural == .zero ? nil : natural.height * scale, alignment: .topLeading)
    }

    /// Zuständiger Finger der letzten Taste, an der Seite seiner Hand.
    private var fingerName: some View {
        let code = monitor.last
        let f = code.flatMap(Home.finger(for:))
        let right = code.map(Home.isRight) ?? false
        // Nur die Leertaste gehört keiner Hand; ⌘ hat einen linken und einen rechten Daumen.
        let space = code == 49
        let text: String = switch f {
        case nil: ""
        case .thumb? where space: "Daumen"
        case let f?: (right ? "rechter " : "linker ") + f.name
        }
        let align: Alignment = space ? .center : (right ? .trailing : .leading)
        return Text(text)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(f?.color.lifted ?? .clear)
            .padding(.horizontal, 5)
            // Dieselbe Abdunklung wie unter den Tasten: lesbar auf jedem Grund.
            .background {
                if !text.isEmpty { Capsule().fill(.black.opacity(Look.dim)) }
            }
            // Wie die Linie: nach 10 s Ruhe ausblenden, der Platz bleibt.
            .opacity(nameFaded ? 0 : 1)
            .task(id: monitor.hits) {
                nameFaded = false
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.6)) { nameFaded = true } }
            }
            .frame(maxWidth: .infinity, minHeight: 16, alignment: align)
            .padding(.horizontal, 5)
    }

    /// Drei Lagen: Tastenflächen, darüber die Linie, darüber die Beschriftung.
    private var keyboard: some View {
        GlassGroup { keys(.face) }
            .overlayPreferenceValue(KeyCenters.self) { anchors in
                GeometryReader { g in vector(anchors.mapValues { g[$0] }) }
                    .allowsHitTesting(false)
            }
            .overlay { keys(.label).allowsHitTesting(false).accessibilityHidden(true) }
            // Greiffläche: genau das Rechteck um die Tasten, fast unsichtbar, aber klickbar.
            .background(Color.black.opacity(0.01))
            .background(GeometryReader { g in
                let r = g.frame(in: .named("root"))
                Color.clear
                    .onAppear { Grip.rect = r }
                    .onChange(of: r) { _, new in Grip.rect = new }
            })
            .padding(5)
    }

    /// Linie von der Grundstellung zur zuletzt angeschlagenen Taste: der Weg des Fingers.
    @ViewBuilder
    private func vector(_ centers: [UInt16: CGPoint]) -> some View {
        if showLine, let code = monitor.last, let home = Home.key(for: code), home != code,
           let from = centers[home], let to = centers[code] {
            // Weiß mit dunkler Kontur: hebt sich von jeder Fingerfarbe und jedem Untergrund ab.
            FingerLine(from: from, to: to).id(monitor.hits)
        }
    }

    private enum Lage { case face, label }

    private func keys(_ lage: Lage) -> some View {
        VStack(spacing: gap) {
            if !monitor.trusted {
                accessBanner.opacity(lage == .face ? 1 : 0)
            }
            ForEach(Layout.rows.indices, id: \.self) { r in
                // Die Hände auseinandergeschoben: Lücke dort, wo die Zeile die Hand wechselt.
                HStack(spacing: gap) {
                    ForEach(Array(Layout.rows[r].enumerated()), id: \.element.id) { i, key in
                        if splitOn, i > 0, key.right, !Layout.rows[r][i - 1].right, key.finger != .thumb {
                            Color.clear.frame(width: extra - gap)
                        }
                        keyView(key, lage)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func keyView(_ key: Key, _ lage: Lage) -> some View {
        let down = monitor.pressed.contains(key.code)
        // Die Leertaste überspannt die Lücke zwischen den Händen.
        let w = key.width * unit + (key.width - 1) * gap + (key.code == 49 ? extra : 0)
        // Glas: ruhend nur Umriss, angeschlagen vollflächig; beim Loslassen klingt die Fläche aus.
        // Voll: immer in Fingerfarbe, angeschlagen mit weißem Rand, der ebenso ausklingt.
        // In der Grundreihe leuchten auch die übersprungenen Tasten als Umriss auf.
        let passed = homeOnly && FingerPath.crossed(to: monitor.last).contains(key.code) && !down
        let hint = monitor.shiftHint == key.code
        let shakes = monitor.wrongShift == key.code
        let isShift = key.code == 56 || key.code == 60
        let visible = !homeOnly || Self.homeRow.contains(key.code) || down || key.code == monitor.last || passed || hint || shakes
        let tint = key.color.lifted
        let ink: Color = down || (solid && !passed) ? .black.opacity(0.75) : tint
        // ↩ ist wie beim MacBook ein L über zwei Reihen; das Unterteil ragt in die Reihe darunter.
        let lower: CGFloat = key.code == 36 ? unit + gap : 0
        let shape = key.code == 36
            ? KeyShape(topHeight: unit, lowerWidth: 0.75 * unit - 0.25 * gap, lowerHeight: lower)
            : KeyShape()
        Group {
            if key.code == Key.blank {
                Color.clear
            } else if lage == .face {
                ZStack(alignment: .top) {
                    // Glas nur in der Taste, die Lücken bleiben klar. Der Rahmen umfasst bei ↩
                    // auch das Unterteil, damit das Glas dort nicht abgeschnitten wird.
                    ZStack {
                        // Unsichtbare Tasten (Grundreihe) ohne Glas: kostet sonst GPU ohne Nutzen.
                        if !solid && visible { KeyGlass(shape: shape) }
                        shape
                            .fill(tint.opacity(down || (solid && !passed) ? 1 : 0))
                        shape
                            .strokeBorder(solid && !passed ? .white : tint,
                                          lineWidth: solid && !passed ? (down ? 2 : 0) : 1.5)
                        // Falsche Shift-Seite: die richtige zeigt sich mit hellem Umriss.
                        shape
                            .strokeBorder(.white, lineWidth: 2.5)
                            .opacity(hint ? 1 : 0)
                            .animation(.easeOut(duration: hint ? 0.1 : 0.5), value: hint)
                    }
                    .frame(height: unit + lower)
                    Color.clear.frame(height: unit)
                        .anchorPreference(key: KeyCenters.self, value: .center) { [key.code: $0] }
                }
                .frame(height: unit, alignment: .top)
            } else {
                ZStack(alignment: .bottom) {
                    Text(key.label)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                        .frame(maxHeight: .infinity).offset(y: -1)
                    if key.dots > 0 {
                        HStack(spacing: 1.5) {
                            ForEach(0..<key.dots, id: \.self) { _ in Circle().fill(ink).frame(width: 3, height: 3) }
                        }
                        .padding(.bottom, 1.5)
                    }
                    if key.homing {
                        Capsule().fill(ink).frame(width: 6, height: 2).padding(.bottom, 3)
                    }
                }
            }
        }
        .frame(width: w, height: unit)
        .opacity(visible ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: visible)
        // Anschlag sofort. Ausklingen: Voll 1,5 s; Glas kurz, weil auf halbem Weg
        // farbige Schrift auf halb farbiger Fläche steht und kaum lesbar ist.
        .animation(down ? .easeOut(duration: 0.05) : .easeOut(duration: solid ? 1.5 : 0.3), value: down)
        // Das Einsinken federt dagegen schnell zurück.
        .scaleEffect(down ? 0.92 : 1)
        .animation(.easeOut(duration: 0.08), value: down)
        // Falsche Shift-Seite schüttelt sich wie ein abgelehntes Passwortfeld.
        .keyframeAnimator(initialValue: 0.0, trigger: isShift ? monitor.wrongShifts : 0) { view, x in
            view.offset(x: shakes ? x : 0)
        } keyframes: { _ in
            KeyframeTrack {
                for x in [-5.0, 5, -4, 4, -2, 0] { LinearKeyframe(x, duration: 0.05) }
            }
        }
    }

    private var accessBanner: some View {
        Button { monitor.requestAccess() } label: {
            Label("Bedienungshilfen freigeben", systemImage: "lock.fill")
                .font(.system(size: 9, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.mini)
        .tint(.orange)
    }
}

/// Linie, die von der Grundstellung zur angeschlagenen Taste hinausschießt.
private struct FingerLine: View {
    let from: CGPoint
    let to: CGPoint
    @State private var progress: CGFloat = 0
    @State private var faded = false

    var body: some View {
        // Enden kurz vor den Tastenmitten, damit die Buchstaben frei bleiben.
        let dx = to.x - from.x, dy = to.y - from.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let inset = min(10, len / 3)
        let a = CGPoint(x: from.x + dx / len * inset, y: from.y + dy / len * inset)
        let b = CGPoint(x: to.x - dx / len * inset, y: to.y - dy / len * inset)
        let line = Path { p in p.move(to: a); p.addLine(to: b) }.trim(from: 0, to: progress)
        ZStack {
            line.stroke(.black.opacity(0.5), style: .init(lineWidth: 4.5, lineCap: .round))
            line.stroke(.white, style: .init(lineWidth: 2.5, lineCap: .round))
            Circle().fill(.white).overlay(Circle().stroke(.black.opacity(0.5), lineWidth: 1))
                .frame(width: 6, height: 6)
                .position(x: a.x + (b.x - a.x) * progress, y: a.y + (b.y - a.y) * progress)
        }
        .opacity(faded ? 0 : 1)
        .onAppear { withAnimation(.easeOut(duration: 0.12)) { progress = 1 } }
        // Nach 10 s Ruhe ausblenden; ein neuer Anschlag baut die Linie neu (id) und startet neu.
        .task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.6)) { faded = true } }
        }
    }
}

/// Liquid Glass ab macOS 26, sonst Milchglas, jeweils mit fester Abdunklung darunter.
private struct KeyGlass: View {
    let shape: KeyShape
    var body: some View {
        if #available(macOS 26, *) {
            // Klares Glas (HIG: über wechselndem Grund) mit Abdunklung dahinter
            // (HIG: „dimming layer“), damit die farbige Schrift überall lesbar bleibt.
            ZStack {
                shape.fill(.black.opacity(Look.dim))
                Color.clear.glassEffect(.clear, in: shape)
            }
        } else {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(.black.opacity(Look.dim))
            }
        }
    }
}

/// Bündelt die Glasflächen, damit sie gemeinsam gerendert werden (spacing 0: nichts verschmilzt).
private struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}

/// Kontrast über beliebigem Untergrund, gemessen in Kontrast-Labor (siehe Commit):
/// Abdunklung hinter jeder Taste und aufgehellte Fingerfarben.
enum Look {
    static let dim = 0.75
    static let lift = 0.35
}

extension Color {
    /// Fingerfarbe zu Weiß hin aufgehellt, damit sie sich von der Abdunklung abhebt.
    /// Nur für feste Farben: dynamische Farben würden ihre Erscheinung hier einfrieren.
    var lifted: Color { Color(nsColor: NSColor(self).blended(withFraction: Look.lift, of: .white) ?? NSColor(self)) }
}

/// Tastenform mit gerundeten Ecken. Mit Unterteil wird daraus die Enter-Taste als L:
/// oben volle Breite, darunter schmaler und rechtsbündig, über den Rahmen hinaus in die
/// nächste Reihe ragend.
struct KeyShape: InsettableShape {
    /// Höhe des oberen Teils; ohne Unterteil die ganze Rahmenhöhe.
    var topHeight: CGFloat = 0
    var lowerWidth: CGFloat = 0
    var lowerHeight: CGFloat = 0
    var inset: CGFloat = 0
    let radius: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        guard lowerWidth > 0 else { return Path(roundedRect: r, cornerRadius: max(radius - inset, 0)) }
        let topBottom = rect.minY + topHeight - inset
        let bottom = rect.minY + topHeight + lowerHeight - inset
        let notchX = rect.maxX - lowerWidth + inset
        let pts = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                   CGPoint(x: r.maxX, y: bottom), CGPoint(x: notchX, y: bottom),
                   CGPoint(x: notchX, y: topBottom), CGPoint(x: r.minX, y: topBottom)]
        var p = Path()
        // Ecken gerundet: von Kantenmitte zu Kantenmitte mit Bogen über jede Ecke.
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(pts[5], pts[0]))
        // Radius je Ecke höchstens halb so groß wie die kürzere angrenzende Kante (die Kerbe ist kurz).
        func len(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        let n = pts.count
        for i in 0..<n {
            let prev = pts[(i + n - 1) % n], cur = pts[i], next = pts[(i + 1) % n]
            let r = min(max(radius - inset, 0), len(prev, cur) / 2, len(cur, next) / 2)
            p.addArc(tangent1End: cur, tangent2End: next, radius: r)
        }
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> KeyShape {
        var s = self; s.inset += amount; return s
    }
}
