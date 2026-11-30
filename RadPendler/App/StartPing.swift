// StartPing.swift — Startzähler für das SkyVane-Cockpit (Vorlage: SkyVaneApp/cockpit, ios/StartPing.swift).
// Meldet je App-Start einmal {app, zufällige Kennung, Fassung, Kanal} an https://stats.skyvane.app/ping.
// Kein Standort, keine Inhalte, keine IDFA/IDFV; abschaltbar über StartPing.enabledKey (Einstellungen).
// Kanal: "testflight" | "appstore" (aus AppTransaction); Debug-Builds und Simulator melden nichts.
// Datenschutz: App Privacy „Usage Data → Product Interaction“, Zweck Analytics, nicht verknüpft, kein Tracking;
// PrivacyInfo.xcprivacy: NSPrivacyCollectedDataTypeProductInteraction (Linked false, Tracking false, Purpose Analytics).

import Foundation
import StoreKit

enum StartPing {
    /// UserDefaults-Schlüssel des Schalters „Anonyme Nutzungsstatistik“ (Vorgabe: an).
    static let enabledKey = "startPingEnabled"
    private static let idKey = "startPingID"
    private static var sent = false

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Einmal je Prozess aufrufen, z. B. in `.task {}` der Hauptansicht oder im App-`init`.
    /// - Parameter app: Kennung im Cockpit, z. B. "flightcoach-ios".
    static func send(app: String) {
        #if DEBUG || targetEnvironment(simulator)
        return
        #else
        guard isEnabled, !sent else { return }
        sent = true
        Task.detached(priority: .utility) {
            guard let channel = await channel() else { return }
            let info = Bundle.main.infoDictionary ?? [:]
            let version = "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
            let body: [String: String] = ["app": app, "id": installID, "v": version, "ch": channel]
            var req = URLRequest(url: URL(string: "https://stats.skyvane.app/ping")!, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = try? await URLSession.shared.data(for: req)
        }
        #endif
    }

    /// Zufällige Kennung je Installation (nicht IDFV, überlebt kein Löschen der App).
    private static var installID: String {
        if let id = UserDefaults.standard.string(forKey: idKey) { return id }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: idKey)
        return id
    }

    /// "testflight" oder "appstore"; nil bei Xcode-Builds (die melden nichts).
    private static func channel() async -> String? {
        if #available(iOS 16.0, macOS 13.0, watchOS 9.0, *) {
            if let result = try? await AppTransaction.shared {
                switch result {
                case .verified(let t), .unverified(let t, _): return env(t.environment)
                }
            }
        }
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "appstore"
    }

    @available(iOS 16.0, macOS 13.0, watchOS 9.0, *)
    private static func env(_ e: AppStore.Environment) -> String? {
        switch e {
        case .production: return "appstore"
        case .sandbox: return "testflight"
        default: return nil
        }
    }
}
