import CoreLocation
import Foundation
import UserNotifications

/// Mitteilungen, die einen zurück in die App holen, ohne Server (Nutzer, 30.11.2026):
/// alles wird auf dem Gerät aus den eigenen Fahrten ausgerechnet, nichts geht hinaus
/// außer der Regenfrage an Open-Meteo, die die App ohnehin stellt.
///
/// Grenzen (geprüft in `NudgeRulesTests`):
/// - höchstens eine Pendel-Mitteilung am Tag, nur Montag bis Freitag,
/// - nur, wenn es an dem Tag etwas zu sagen gibt (Regen auf dem Weg),
/// - die Erinnerung ans Einrichten genau einmal,
/// - abschaltbar in den Einstellungen (`AppSettings.commuteNudges`).
enum CommuteNudge {
    /// Aus so vielen Wochen zurück werden die Gewohnheiten gelernt.
    static let window: TimeInterval = 42 * 86_400
    /// So viele Fahrten braucht eine Uhrzeit, um als Gewohnheit zu gelten.
    static let minRides = 3
    /// Gewarnt wird in diesem Fenster vor der gewohnten Abfahrt.
    static let earliest: TimeInterval = 120 * 60
    static let latest: TimeInterval = 20 * 60
    /// So lange dauert der Weg ungefähr — für die Regenfrage.
    static let ride: TimeInterval = 45 * 60

    /// Die gewohnten Abfahrten als Minute des Tages: je eine für vormittags und
    /// nachmittags, der Median der Werktagsfahrten der letzten sechs Wochen.
    static func habits(starts: [Date], now: Date, calendar: Calendar = .current) -> [Int] {
        let recent = starts.filter { now.timeIntervalSince($0) <= window && $0 <= now && isWeekday($0, calendar) }
        let minutes = recent.map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) }
        return [minutes.filter { $0 < 12 * 60 }, minutes.filter { $0 >= 12 * 60 }].compactMap { group in
            guard group.count >= minRides else { return nil }
            let sorted = group.sorted()
            return sorted[sorted.count / 2]
        }
    }

    /// Die Abfahrt, vor der jetzt gewarnt werden dürfte — oder nil.
    static func due(habits: [Int], now: Date, lastNudge: Date?, calendar: Calendar = .current) -> Date? {
        guard isWeekday(now, calendar) else { return nil }
        if let lastNudge, calendar.isDate(lastNudge, inSameDayAs: now) { return nil }
        let day = calendar.startOfDay(for: now)
        return habits.lazy
            .compactMap { calendar.date(byAdding: .minute, value: $0, to: day) }
            .first { dep in
                let ahead = dep.timeIntervalSince(now)
                return ahead <= earliest && ahead >= latest
            }
    }

    /// Ob der Regen eine Mitteilung wert ist: ab leichtem Regen, nicht bei
    /// „Schauer möglich“ — das stünde sonst jeden zweiten Tag da.
    static func worthIt(_ rain: RainAssessment) -> Bool {
        rain.hasData && rain.level >= .light
    }

    static func message(_ rain: RainAssessment, departure: Date) -> (title: String, body: String) {
        let when = Fmt.time(rain.firstWet ?? departure)
        return (L("Regen auf deinem Weg"),
                L("%@ ab %@. Sieh nach, ob Rad + Bahn heute besser passt.", rain.level.label, when))
    }

    private static func isWeekday(_ date: Date, _ calendar: Calendar) -> Bool {
        let w = calendar.component(.weekday, from: date)
        return w != 1 && w != 7
    }

    // MARK: Gespeichert, nur auf diesem Gerät

    static let habitsKey = "commuteHabits"
    static let lastKey = "commuteNudgeLast"

    /// Ob es etwas gibt, wofür die App im Hintergrund geweckt werden sollte.
    static var armed: Bool {
        UserDefaults.standard.object(forKey: "commuteNudges") as? Bool ?? true
            && !(UserDefaults.standard.array(forKey: habitsKey) as? [Int] ?? []).isEmpty
    }

    /// Beim Öffnen: die Gewohnheiten aus den Fahrten neu lernen.
    static func learn(from starts: [Date], now: Date = .now) {
        UserDefaults.standard.set(habits(starts: starts, now: now), forKey: habitsKey)
    }

    /// Im Hintergrund: steht eine gewohnte Fahrt an und regnet es dann, eine Mitteilung.
    @MainActor static func check(settings: AppSettings, now: Date = .now) async {
        let defaults = UserDefaults.standard
        guard settings.commuteNudges,
              let home = settings.homePlace?.coordinate, let work = settings.workPlace?.coordinate,
              let departure = due(habits: defaults.array(forKey: habitsKey) as? [Int] ?? [], now: now,
                                  lastNudge: defaults.object(forKey: lastKey) as? Date),
              await Nudges.mayPost() else { return }
        let samples = RainSampler.samples(along: [home, work], departure: departure,
                                          arrival: departure.addingTimeInterval(ride))
        guard let readings = await Log.attemptAsync("Regen fürs Pendeln", { try await RainService().readings(for: samples) })
        else { return }
        let rain = RainAssessment(readings: readings)
        guard worthIt(rain) else { return }
        let text = message(rain, departure: departure)
        defaults.set(now, forKey: lastKey)
        await Nudges.post(id: "radpendler.nudge.rain", title: text.title, body: text.body, after: nil)
    }
}

/// Wer am ersten Tag Zuhause oder Arbeit nicht eingetragen hat, bekommt am
/// nächsten Abend eine einzige Erinnerung — ohne die beiden kann die App nichts.
enum SetupNudge {
    static let id = "radpendler.nudge.setup"
    static let key = "setupNudgeScheduled"

    /// Am nächsten Tag um 18 Uhr.
    static func fireDate(from now: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            .flatMap { calendar.date(bySettingHour: 18, minute: 0, second: 0, of: $0) }
    }

    /// Ob jetzt eine gestellt werden soll: nur, solange etwas fehlt, und nur einmal je Gerät.
    static func shouldSchedule(missing: Bool, alreadyScheduled: Bool) -> Bool {
        missing && !alreadyScheduled
    }

    /// Beim Verlassen der App.
    static func update(missing: Bool, now: Date = .now) async {
        let defaults = UserDefaults.standard
        guard missing else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
            return
        }
        guard shouldSchedule(missing: missing, alreadyScheduled: defaults.bool(forKey: key)),
              let fire = fireDate(from: now), await Nudges.mayPost() else { return }
        defaults.set(true, forKey: key)
        await Nudges.post(id: id, title: L("Noch ein Schritt"),
                          body: L("Trag Zuhause und Arbeit ein – dann plant RadPendler deinen Weg mit einem Tipp."),
                          after: fire.timeIntervalSince(now))
    }
}

enum Nudges {
    /// Ohne zu fragen: ist noch nichts entschieden, bittet die App um die
    /// stille, vorläufige Erlaubnis (Mitteilungen landen leise in der
    /// Mitteilungszentrale, ohne Dialog). Die volle Erlaubnis für die
    /// Countdown-Warnungen fragt `Alarm` weiter selbst.
    static func mayPost() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        case .notDetermined:
            return await Log.attemptAsync("Leise Mitteilungen erlauben") {
                try await center.requestAuthorization(options: [.alert, .sound, .provisional])
            } ?? false
        @unknown default: return false
        }
    }

    static func post(id: String, title: String, body: String, after seconds: TimeInterval?) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = seconds.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0), repeats: false) }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        await Log.attemptAsync("Hinweis stellen") { try await UNUserNotificationCenter.current().add(request) }
    }
}
