import SwiftUI

/// Kurzanleitung (Nutzer, 30.11.2026; Vorgaben aus `~/.claude/skills/kurzanleitung`, wie in
/// FlightCoach Android): die Seite wird abgedunkelt, je ein Bedienelement bleibt hell mit weißem
/// Rahmen, daneben eine Sprechblase mit geschwungenem Pfeil. Tippen aufs Dunkle = weiter,
/// „Überspringen“ beendet.
///
/// In Bausteinen, jeder mit eigenem „gesehen“: `home` beim ersten Öffnen, `plan`, sobald zum
/// ersten Mal Verbindungen dastehen (beim ersten Öffnen fehlen meist noch die Adressen), `ride`
/// beim ersten Start einer Fahrt. Fehlt das Element eines Schritts, kommt der nächste vorhandene.
/// Im Menü „Kurzanleitung“ zeigt sie wieder; nie bei Store-Bildern (`-storeShot YES`).
enum CoachStep: String, CaseIterable {
    case header, map, countdown, weather, menu
    case modes, trip
    case ridePanel, rideStop, rideArrival

    static let home: [CoachStep] = [.header, .weather, .countdown, .menu]
    static let plan: [CoachStep] = [.modes, .trip]
    static let ride: [CoachStep] = [.ridePanel, .rideStop, .rideArrival]

    static let homeSeenKey = "coachSeen"
    static let planSeenKey = "coachPlanSeen"
    static let rideSeenKey = "coachRideSeen"

    /// Die Elemente, die in diesem Schritt hell bleiben (Rahmen vereinigt). Nur die Kopfzeile, nicht
    /// mit der Karte zusammen: im Hochformat nehmen beide drei Viertel des Bildschirms, und für die
    /// Blase bliebe kein Platz. Der Text nennt die Karte.
    var parts: [CoachStep] { [self] }

    var title: String {
        switch self {
        case .header, .map: L("Start und Ziel")
        case .weather: L("Regen im Blick")
        case .countdown: L("Wann du los musst")
        case .menu: L("Fahrten und Einstellungen")
        case .modes: L("Rad, Bahn oder Auto?")
        case .trip: L("Losfahren")
        case .ridePanel: L("Unterwegs")
        case .rideStop: L("Pause und Ende")
        case .rideArrival: L("Ankunft")
        }
    }

    var text: String {
        switch self {
        case .header, .map:
            L("Oben Start und Ziel antippen, die Karte zeigt die Wege. Das Haus setzt mit einem Tipp deine Pendelstrecke ein.")
        case .weather: L("Oben links das Wetter auf deiner Strecke: wie warm, und ob und ab wann es regnet.")
        case .countdown:
            L("Zählt bis zum Losgehen und warnt 10, 5 und 1 Minute vorher – auch bei gesperrtem Bildschirm. Ein Tipp schaltet ihn ab.")
        case .menu: L("Im Menü deine Fahrten mit Heatmap und Ampelauswertung, die Einstellungen und diese Kurzanleitung.")
        case .modes:
            L("Jeder Kasten ist eine Art zu fahren, mit Ankunftszeit. Die beste ist markiert – ein Tipp zeigt die anderen.")
        case .trip:
            L("„Fahrt“ zeichnet auf: Abbiegungen werden angesagt, Halte gezählt und deine Ampeln gelernt.")
        case .ridePanel:
            L("Tempo, Halte und Ankunft; ein Tipp auf die Zahlen schaltet weiter. Vor jeder Abbiegung erscheint oben ein Pfeil mit Ton.")
        case .rideStop: L("„Fahrt beenden“ speichert die Fahrt mit Auswertung: Halte gegen Plan, Wartezeit, Strecke.")
        case .rideArrival: L("Oben rechts: wann du ankommst, laufend nachgerechnet.")
        }
    }
}

/// Wo die markierten Elemente gerade stehen, in Bildschirmkoordinaten. Kein `anchorPreference`:
/// Countdown und Menü liegen in der Navigationsleiste, und deren Vorlieben erreichen den Inhalt
/// darunter nicht.
@Observable final class CoachFrames {
    static let shared = CoachFrames()
    var rects: [CoachStep: CGRect] = [:]
    /// Wer den Rahmen zuletzt gemeldet hat — ein verschwindendes Element löscht nur seinen eigenen.
    fileprivate var owners: [CoachStep: UUID] = [:]
}

private struct CoachMark: ViewModifier {
    let step: CoachStep
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                CoachFrames.shared.rects[step] = rect
                CoachFrames.shared.owners[step] = token
            }
            .onDisappear {
                guard CoachFrames.shared.owners[step] == token else { return }
                CoachFrames.shared.rects[step] = nil
                CoachFrames.shared.owners[step] = nil
            }
    }
}

extension View {
    /// Meldet den Rahmen dieses Elements für einen Schritt der Kurzanleitung.
    func coachMark(_ step: CoachStep) -> some View { modifier(CoachMark(step: step)) }

    /// Die Kurzanleitung über dieser Seite; `step` nil heißt keine.
    func coachOverlay(step: Binding<CoachStep?>, tour: [CoachStep]) -> some View {
        overlay { CoachHost(step: step, tour: tour) }
    }
}

private struct CoachHost: View {
    @Binding var step: CoachStep?
    let tour: [CoachStep]
    private let frames = CoachFrames.shared

    var body: some View {
        GeometryReader { g in
            let origin = g.frame(in: .global).origin
            let local = frames.rects.mapValues { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
            // Fehlt das Element des Schritts, der nächste vorhandene.
            if let s = step.flatMap({ s in tour.drop { $0 != s }.first { local[$0] != nil } }) {
                let rects = s.parts.compactMap { local[$0] }
                if let first = rects.first {
                    CoachLayer(step: s, spot: rects.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -6, dy: -6),
                               size: g.size, steps: tour.filter { local[$0] != nil }) { next in
                        withAnimation(.easeInOut(duration: 0.25)) { step = next }
                    }
                }
            }
        }
        .allowsHitTesting(step != nil)
        // Kein Element mehr übrig (Seite gewechselt): fertig, damit „gesehen“ gesetzt wird.
        // Nur, wenn ein Element da war und verschwunden ist — nicht, wenn es beim Start noch fehlt.
        .onChange(of: step.map { s in tour.drop { $0 != s }.contains { frames.rects[$0] != nil } }) { before, any in
            if before == true, any == false { step = nil }
        }
    }
}

private struct CoachLayer: View {
    let step: CoachStep
    let spot: CGRect
    let size: CGSize
    /// Nur die Schritte, deren Element gerade zu sehen ist.
    let steps: [CoachStep]
    let move: (CoachStep?) -> Void

    /// Platz zwischen Element und Blase für den Pfeil.
    private let gap = 62.0

    private var index: Int { steps.firstIndex(of: step) ?? 0 }
    private var isLast: Bool { index == steps.count - 1 }
    /// Blase unter dem Element, wenn es in der oberen Hälfte steht, sonst darüber.
    private var below: Bool { spot.midY < size.height * 0.45 }
    /// Neben dem Element, wenn darüber und darunter kein Platz ist (Fahrt quer: die Tafel ist so hoch
    /// wie der Bildschirm).
    private var beside: Bool {
        max(spot.minY, size.height - spot.maxY) - gap < 200 && max(spot.minX, size.width - spot.maxX) - gap > 240
    }
    private var toRight: Bool { size.width - spot.maxX > spot.minX }
    private var sideWidth: Double { min(340, (toRight ? size.width - spot.maxX : spot.minX) - gap - 16) }
    private var sideCenterY: Double { min(max(spot.midY, 130), size.height - 130) }

    var body: some View {
        // Weit über den Rand hinaus, damit auch Statusleiste und Home-Balken dunkel sind.
        let outer = CGRect(x: -300, y: -300, width: size.width + 600, height: size.height + 600)
        ZStack(alignment: .topLeading) {
            Path { p in
                p.addRect(outer)
                p.addRoundedRect(in: spot, cornerSize: CGSize(width: 16, height: 16))
            }
            .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
            .contentShape(Rectangle())
            .onTapGesture { next() }
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white, lineWidth: 2.5)
                .frame(width: spot.width, height: spot.height)
                .offset(x: spot.minX, y: spot.minY)
                .allowsHitTesting(false)
            if beside {
                card
                    .frame(width: sideWidth)
                    .position(x: toRight ? spot.maxX + gap + sideWidth / 2 : spot.minX - gap - sideWidth / 2, y: sideCenterY)
            } else {
                bubble
            }
            // Über der Blase und in ihrer Farbe: der Pfeil wächst ohne Kante aus ihr heraus.
            SwoopArrow(from: arrowStart, to: arrowEnd, horizontal: beside)
                .fill(Color(.systemBackground))
                .allowsHitTesting(false)
        }
        .accessibilityAddTraits(.isModal)
    }

    /// Ziel über der Mitte des Elements (am Rand eingerückt), Anfang seitlich versetzt zur Bildmitte —
    /// so schwingt der Pfeil.
    private var arrowEnd: CGPoint {
        if beside {
            let y = min(max(sideCenterY, spot.minY + 30), spot.maxY - 30)
            return CGPoint(x: toRight ? spot.maxX + 6 : spot.minX - 6, y: y)
        }
        let x = min(max(spot.midX, 56), size.width - 56)
        return CGPoint(x: x, y: below ? spot.maxY + 6 : spot.minY - 6)
    }

    private var arrowStart: CGPoint {
        if beside {
            return CGPoint(x: toRight ? spot.maxX + gap + 14 : spot.minX - gap - 14, y: arrowEnd.y + 36)
        }
        let side: Double = arrowEnd.x > size.width / 2 ? -1 : 1
        let x = arrowEnd.x + side * min(70, size.width * 0.18)
        // 14 pt innen in der Blase, im leeren Rand über bzw. unter dem Text.
        return CGPoint(x: x, y: below ? spot.maxY + gap + 14 : spot.minY - gap - 14)
    }

    private var bubble: some View {
        VStack(spacing: 0) {
            if below { Color.clear.frame(height: max(0, spot.maxY + gap)) } else { Spacer(minLength: 0) }
            card
                .frame(maxWidth: 460, alignment: .leading)
                .padding(.horizontal, 20)
            if below { Spacer(minLength: 0) } else { Color.clear.frame(height: max(0, size.height - spot.minY + gap)) }
        }
        .frame(width: size.width, height: size.height)
    }

    private var card: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(step.title).font(.headline)
                Text(step.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                if step == .menu { RidesPreview() }
                HStack {
                    HStack(spacing: 5) {
                        ForEach(steps.indices, id: \.self) { i in
                            Circle().fill(i == index ? Theme.accent : Color.secondary.opacity(0.35)).frame(width: 7, height: 7)
                        }
                    }
                    Spacer()
                    if !isLast {
                        Button(L("Überspringen")) { move(nil) }.font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button(isLast ? L("Los geht’s") : L("Weiter")) { next() }
                        .buttonStyle(.borderedProminent).tint(Theme.accent).font(.subheadline.bold())
                }
                .padding(.top, 2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4))
    }

    private func next() { move(isLast ? nil : steps[index + 1]) }
}

/// Geschwungener Pfeil, der aus der Blase herauswächst: beginnt innen in der Blase in ihrer
/// Farbe — so gibt es keine Kante —, verlässt sie senkrecht, schwingt zum Element und läuft von
/// 22 pt auf 2 pt aus, dazu eine Pfeilspitze.
struct SwoopArrow: Shape {
    let from: CGPoint
    let to: CGPoint
    /// Waagrecht aus der Blase, wenn sie neben dem Element steht.
    var horizontal = false
    var startWidth = 22.0
    var endWidth = 2.0

    func path(in _: CGRect) -> Path {
        // Kubische Kurve: senkrecht (bzw. waagrecht) aus der Blase und ebenso ins Element.
        let c1: CGPoint, c2: CGPoint
        if horizontal {
            let k = abs(to.x - from.x) * 0.55
            let dir: Double = to.x < from.x ? -1 : 1
            c1 = CGPoint(x: from.x + dir * k, y: from.y)
            c2 = CGPoint(x: to.x - dir * k, y: to.y)
        } else {
            let k = abs(to.y - from.y) * 0.55
            let dir: Double = to.y < from.y ? -1 : 1
            c1 = CGPoint(x: from.x, y: from.y + dir * k)
            c2 = CGPoint(x: to.x, y: to.y - dir * k)
        }
        let head = 13.0
        func point(_ t: Double) -> CGPoint {
            let u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            return CGPoint(x: a * from.x + b * c1.x + c * c2.x + d * to.x,
                           y: a * from.y + b * c1.y + c * c2.y + d * to.y)
        }
        func tangent(_ t: Double) -> CGVector {
            let u = 1 - t
            let dx = 3 * u * u * (c1.x - from.x) + 6 * u * t * (c2.x - c1.x) + 3 * t * t * (to.x - c2.x)
            let dy = 3 * u * u * (c1.y - from.y) + 6 * u * t * (c2.y - c1.y) + 3 * t * t * (to.y - c2.y)
            let l = max(0.001, hypot(dx, dy))
            return CGVector(dx: dx / l, dy: dy / l)
        }
        // Der Schaft endet, wo die Spitze beginnt.
        let total = hypot(to.x - from.x, to.y - from.y) * 1.2
        let tEnd = max(0.5, 1 - head / max(total, head * 2))
        let n = 32
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...n {
            let t = tEnd * Double(i) / Double(n)
            let p = point(t), d = tangent(t)
            // Erst rasch schmaler (wie ein Tropfen aus der Blase), dann gleichmäßig zur Spitze.
            let f = t / tEnd
            let w = (endWidth + (startWidth - endWidth) * pow(1 - f, 2.2)) / 2
            left.append(CGPoint(x: p.x - d.dy * w, y: p.y + d.dx * w))
            right.append(CGPoint(x: p.x + d.dy * w, y: p.y - d.dx * w))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        path.closeSubpath()
        let d = tangent(1), base = point(tEnd)
        path.move(to: to)
        path.addLine(to: CGPoint(x: base.x - d.dy * 7.5, y: base.y + d.dx * 7.5))
        path.addLine(to: CGPoint(x: base.x + d.dy * 7.5, y: base.y - d.dx * 7.5))
        path.closeSubpath()
        return path
    }
}

/// Vorschau im Schritt „Fahrten“: erfundene Heatmap und Halte, damit man vor der ersten Fahrt
/// sieht, was dort entsteht. Gezeichnet, keine echten Daten.
private struct RidesPreview: View {
    var body: some View {
        HStack(spacing: 10) {
            Canvas { ctx, size in
                // Ein Dutzend leicht verschiedene Pendelwege: wo sie sich decken, wird es heiß.
                for i in 0..<12 {
                    let f = Double(i)
                    var p = Path()
                    for k in 0...30 {
                        let t = Double(k) / 30
                        let x = 8 + t * (size.width - 16)
                        let y = size.height * (0.75 - 0.5 * t) + 7 * sin(t * 6 + f * 0.7) * (f.truncatingRemainder(dividingBy: 3) == 0 ? 1.6 : 0.4)
                        k == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                    }
                    ctx.stroke(p, with: .color(Color.orange.opacity(0.3)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
            .frame(width: 110, height: 70)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach([0.6, 0.9, 0.5, 1.0, 0.7], id: \.self) { h in
                        RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 12, height: 30 * h)
                    }
                }
                .frame(height: 30, alignment: .bottom)
                Text(L("Halte 7 / Plan 9")).font(.caption.bold())
                Text(L("Ø 21 km/h · 14 Ampeln gelernt")).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Beispiel für Heatmap und Ampelauswertung"))
    }
}

/// Startschalter für Bilder und Tests: `-coach <n>` startet die Tour beim n-ten Schritt
/// (`home` + `plan`), `-coachRide YES` lässt die Fahrt-Tour bei jeder Fahrt kommen,
/// `-storeShot YES` schaltet Kurzanleitung und Hinweise ab.
enum CoachLaunch {
    static var storeShot: Bool { UserDefaults.standard.bool(forKey: "storeShot") }
    static var forcedStep: Int? {
        #if DEBUG
        // Startargumente kommen als Text an, nicht als Zahl.
        UserDefaults.standard.string(forKey: "coach").flatMap { Int($0) }
        #else
        nil
        #endif
    }
    static var forcedRide: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "coachRide")
        #else
        false
        #endif
    }
}
