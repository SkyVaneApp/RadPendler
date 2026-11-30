import Foundation

/// Ab und zu ein Hinweis auf eine Funktion, die man leicht übersieht (Nutzer, 30.11.2026):
/// nur beleuchtete Wege, Leihroller zur Haltestelle, Heatmap, Ampelauswertung,
/// Abbiegehinweise. Viele hören nach wenigen Tagen auf, die App zu benutzen, und
/// kennen dann die Hälfte davon nicht.
///
/// Ab und zu heißt: frühestens am dritten Tag nach dem ersten Öffnen, danach
/// höchstens alle drei Tage einer. Jeder steht einen Tag lang da, oder bis man ihn
/// wegtippt oder benutzt, und kommt nie wieder. Einer, der nicht passt (Schalter
/// schon an, noch keine Fahrten für die Heatmap), wird übersprungen, nicht
/// verbraucht. Die Regeln sind rein und stehen in `FeatureHintRulesTests`.
enum FeatureHint: String, CaseIterable, Codable, Identifiable {
    case turns, heatmap, signals, litWalks, rentals

    var id: String { rawValue }

    var title: String {
        switch self {
        case .turns: L("Abbiegehinweise")
        case .heatmap: L("Heatmap deiner Fahrten")
        case .signals: L("Ampeln ausgewertet")
        case .litWalks: L("Nur beleuchtete Wege")
        case .rentals: L("Mit dem E-Roller zur Bahn")
        }
    }

    var text: String {
        switch self {
        case .turns: L("Tippe auf „Fahrt“: vor jeder Abbiegung erscheint ein Pfeil mit Ton, auch bei gesperrtem Bildschirm.")
        case .heatmap: L("Unter „Fahrten“ zeigt die Flamme alle deine Wege auf einer Karte – je öfter, desto heißer.")
        case .signals: L("Jede Fahrt zählt ihre Halte gegen den Plan. Die App lernt deine Ampeln und plant ihre echte Wartezeit ein.")
        case .litWalks: L("Zu Fuß zur Haltestelle nur über beleuchtete Wege – gut für den dunklen Heimweg.")
        case .rentals: L("Bus und Bahn auch mit Leihroller oder -rad bis zur Haltestelle.")
        }
    }

    var symbol: String {
        switch self {
        case .turns: "arrow.turn.up.right"
        case .heatmap: "flame.fill"
        case .signals: "light.beacon.max"
        case .litWalks: "lightbulb"
        case .rentals: "scooter"
        }
    }

    /// Was der Knopf im Hinweis tut — nil heißt: nur wegtippen.
    var action: String? {
        switch self {
        case .turns: nil
        case .heatmap, .signals: L("Ansehen")
        case .litWalks, .rentals: L("Einschalten")
        }
    }
}

/// Was sich die Hinweise merken. Nur auf diesem Gerät.
struct FeatureHintState: Codable, Equatable {
    /// Das erste Öffnen mit dieser Funktion — für die Schonfrist.
    var firstSeen: Date?
    /// Wann zuletzt einer erschienen ist — für den Abstand.
    var lastShown: Date?
    /// Der, der gerade steht, und seit wann.
    var current: String?
    var since: Date?
    /// Gezeigt, weggetippt oder benutzt: kommt nie wieder. Als Text, damit ein
    /// Hinweis, den eine ältere Fassung nicht kennt, das Lesen nicht bricht.
    var done: [String] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstSeen = try c.decodeIfPresent(Date.self, forKey: .firstSeen)
        lastShown = try c.decodeIfPresent(Date.self, forKey: .lastShown)
        current = try c.decodeIfPresent(String.self, forKey: .current)
        since = try c.decodeIfPresent(Date.self, forKey: .since)
        done = try c.decodeIfPresent([String].self, forKey: .done) ?? []
    }
}

enum FeatureHints {
    /// Erst ab dem dritten Tag: die ersten Tage gehören der Kurzanleitung.
    static let grace: TimeInterval = 2 * 86_400
    /// Höchstens alle drei Tage einer.
    static let gap: TimeInterval = 3 * 86_400
    /// So lange bleibt einer stehen, wenn niemand ihn wegtippt.
    static let lifetime: TimeInterval = 86_400

    /// Welche Hinweise gerade passen.
    static func eligible(onlyLitWalks: Bool, rentalWalks: Bool, rides: Int, heatmapOpened: Bool) -> Set<FeatureHint> {
        var set: Set<FeatureHint> = []
        if rides < 2 { set.insert(.turns) }
        if rides >= 2, !heatmapOpened { set.insert(.heatmap) }
        if rides >= 1 { set.insert(.signals) }
        if !onlyLitWalks { set.insert(.litWalks) }
        if !rentalWalks { set.insert(.rentals) }
        return set
    }

    /// Der nächste Stand: der stehende Hinweis, ein neuer oder keiner.
    static func step(_ state: FeatureHintState, eligible: Set<FeatureHint>, now: Date) -> FeatureHintState {
        var s = state
        if s.firstSeen == nil { s.firstSeen = now }
        if let current = s.current {
            let hint = FeatureHint(rawValue: current)
            let fresh = s.since.map { now.timeIntervalSince($0) < lifetime } ?? false
            if let hint, fresh, eligible.contains(hint) { return s }
            // Abgelaufen oder passt nicht mehr: verbraucht.
            s.done.append(current)
            s.current = nil
            s.since = nil
        }
        guard let first = s.firstSeen, now.timeIntervalSince(first) >= grace else { return s }
        if let last = s.lastShown, now.timeIntervalSince(last) < gap { return s }
        guard let next = FeatureHint.allCases.first(where: { eligible.contains($0) && !s.done.contains($0.rawValue) })
        else { return s }
        s.current = next.rawValue
        s.since = now
        s.lastShown = now
        return s
    }

    /// Weggetippt oder benutzt.
    static func close(_ state: FeatureHintState) -> FeatureHintState {
        var s = state
        if let current = s.current, !s.done.contains(current) { s.done.append(current) }
        s.current = nil
        s.since = nil
        return s
    }

    // MARK: Speicher

    static let key = "featureHints"
    /// Gesetzt, sobald die Heatmap einmal offen war — dann braucht sie keinen Hinweis.
    static let heatmapKey = "heatmapOpened"

    static var stored: FeatureHintState {
        get {
            UserDefaults.standard.data(forKey: key)
                .flatMap { d in Log.attempt("Hinweise lesen") { try JSONDecoder().decode(FeatureHintState.self, from: d) } }
                ?? FeatureHintState()
        }
        set {
            if let data = Log.attempt("Hinweise speichern", { try JSONEncoder().encode(newValue) }) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }
}
