import SwiftUI
import WebKit

/// YouTube während der Fahrt: ein kleines Fenster über der Fahrtkarte, das
/// beim Start der Fahrt von selbst anfängt — mit dem, was zuletzt lief, an der
/// Stelle, an der es aufgehört hat (Nutzer, 03.12.2026).
///
/// Was zuletzt lief, weiß nur diese App: was jemand in der YouTube-App
/// gesehen hat, gibt iOS keiner anderen App heraus. Deshalb ein Link in den
/// Einstellungen (Video, Playlist oder Livestream); springt die Playlist zum
/// nächsten Video, merkt sich die App dieses. Die Stelle wird alle paar
/// Sekunden gespeichert, nur auf diesem Gerät.
///
/// Spielt nur, solange die App vorne ist: ein Webplayer schweigt im
/// Hintergrund, und YouTube erlaubt eingebetteten Playern nichts anderes.
enum RideVideo {
    static let onKey = "rideVideo.on"
    static let linkKey = "rideVideo.link"
    static let positionKey = "rideVideo.position"

    /// Was abgespielt wird.
    struct Source: Equatable {
        var video: String?
        var playlist: String?
        /// Sekunden ab Anfang, aus `t=` bzw. `start=` im Link.
        var start = 0

        /// Derselbe Inhalt als Link, so wie er gespeichert wird.
        var link: String {
            var items: [URLQueryItem] = []
            if let video { items.append(URLQueryItem(name: "v", value: video)) }
            if let playlist { items.append(URLQueryItem(name: "list", value: playlist)) }
            var c = URLComponents()
            c.scheme = "https"
            c.host = "www.youtube.com"
            c.path = "/watch"
            c.queryItems = items
            return c.string ?? ""
        }
    }

    /// Ein YouTube-Link in jeder üblichen Form — `youtu.be/…`, `watch?v=…`,
    /// `/live/…`, `/shorts/…`, `/embed/…`, `playlist?list=…` — oder die
    /// nackte Kennung eines Videos. Alles andere: nil.
    static func parse(_ text: String) -> Source? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if isVideoID(raw) { return Source(video: raw) }
        let withScheme = raw.contains("://") ? raw : "https://" + raw
        guard let c = URLComponents(string: withScheme), let host = c.host?.lowercased() else { return nil }
        let query = Dictionary((c.queryItems ?? []).compactMap { i in i.value.map { (i.name, $0) } },
                               uniquingKeysWith: { first, _ in first })
        let parts = c.path.split(separator: "/").map(String.init)
        var video: String?
        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            video = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com")
                    || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            if let v = query["v"] {
                video = v
            } else if parts.count >= 2, ["live", "shorts", "embed", "v"].contains(parts[0]) {
                video = parts[1]
            }
        } else {
            return nil
        }
        let playlist = query["list"].flatMap { isListID($0) ? $0 : nil }
        if let v = video, !isVideoID(v) { video = nil }
        guard video != nil || playlist != nil else { return nil }
        return Source(video: video, playlist: playlist, start: seconds(query["t"] ?? query["start"]))
    }

    static func isVideoID(_ s: String) -> Bool {
        s.count == 11 && s.allSatisfy(Self.idCharacter)
    }

    static func isListID(_ s: String) -> Bool {
        (2...64).contains(s.count) && s.allSatisfy(Self.idCharacter)
    }

    private static func idCharacter(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_")
    }

    /// `90`, `90s`, `1m30s`, `1h2m3s` → Sekunden.
    static func seconds(_ t: String?) -> Int {
        guard let t, !t.isEmpty else { return 0 }
        if let n = Int(t) { return max(0, n) }
        var total = 0, number = 0, sawUnit = false
        for ch in t.lowercased() {
            if let d = ch.wholeNumberValue {
                number = number * 10 + d
            } else {
                switch ch {
                case "h": total += number * 3600
                case "m": total += number * 60
                case "s": total += number
                default: return 0
                }
                number = 0
                sawUnit = true
            }
        }
        return sawUnit ? total : 0
    }

    /// Die Seite, die den Player hält. Die Werte gehen als JSON hinein, nie
    /// als zusammengesetzter Text.
    static func page(_ source: Source, start: Int) -> String {
        var vars: [String: Any] = ["playsinline": 1, "autoplay": 1, "rel": 0, "modestbranding": 1,
                                   "origin": origin.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))]
        if start > 0 { vars["start"] = start }
        if let list = source.playlist {
            vars["list"] = list
            vars["listType"] = "playlist"
        }
        var config: [String: Any] = ["width": "100%", "height": "100%", "playerVars": vars]
        if let video = source.video { config["videoId"] = video }
        let json = Log.attempt("Videoseite") { try JSONSerialization.data(withJSONObject: config) }
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{width:100%;height:100%}</style>
        </head><body><div id="p"></div>
        <script>
        var player;
        function report(){
          if(!player||!player.getCurrentTime){return}
          var d=player.getVideoData?player.getVideoData():null;
          window.webkit.messageHandlers.rideVideo.postMessage({t:player.getCurrentTime()||0,v:d?d.video_id:null});
        }
        function onYouTubeIframeAPIReady(){
          var c=\(json);
          c.events={onReady:function(e){e.target.playVideo()},onStateChange:function(e){if(e.data===2||e.data===0){report()}}};
          player=new YT.Player('p',c);
        }
        setInterval(report,5000);
        </script>
        <script src="https://www.youtube.com/iframe_api"></script>
        </body></html>
        """
    }

    /// Wofür sich die Seite ausgibt: ein eingebetteter Player will wissen,
    /// auf welcher Seite er steckt, und verweigert sich ohne Angabe.
    static let origin = URL(string: "https://skyvane.app/")! // swiftlint:disable:this force_unwrapping
}

/// Der Player selbst: ein `WKWebView` mit der IFrame-Schnittstelle von YouTube.
struct RideVideoPlayer: UIViewRepresentable {
    var source: RideVideo.Source
    var start: Int
    /// Alle paar Sekunden: wo der Player steht und welches Video läuft.
    var onProgress: (_ seconds: Double, _ video: String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(WeakHandler(context.coordinator), name: "rideVideo")
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.navigationDelegate = context.coordinator
        context.coordinator.onProgress = onProgress
        load(web, context: context)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.onProgress = onProgress
        // Neu laden nur, wenn wirklich etwas anderes laufen soll — nicht,
        // weil die gespeicherte Stelle weitergerückt ist.
        if context.coordinator.loaded != source { load(web, context: context) }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "rideVideo")
        web.loadHTMLString("", baseURL: nil)
    }

    private func load(_ web: WKWebView, context: Context) {
        context.coordinator.loaded = source
        web.loadHTMLString(RideVideo.page(source, start: start), baseURL: RideVideo.origin)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var loaded: RideVideo.Source?
        var onProgress: ((Double, String?) -> Void)?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            let seconds = (body["t"] as? NSNumber)?.doubleValue ?? 0
            let video = (body["v"] as? String).flatMap { RideVideo.isVideoID($0) ? $0 : nil }
            // Springt eine Playlist weiter, ist das ab jetzt das Programm —
            // vorher eintragen, damit `updateUIView` darin keinen neuen Link
            // sieht und neu lädt.
            if let video, var now = loaded, now.video != video {
                now.video = video
                now.start = 0
                loaded = now
            }
            onProgress?(seconds, video)
        }

        /// Im Fenster bleibt der Player. Wer auf das YouTube-Zeichen tippt,
        /// landet in YouTube selbst, nicht in einer Webseite im Kärtchen.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            // Der Player im iframe darf alles; oben bleibt nur die eigene Seite.
            let inPlayer = action.targetFrame.map { !$0.isMainFrame } ?? false
            if inPlayer || url == nil || url == RideVideo.origin || url?.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if let url { UIApplication.shared.open(url) }
        }
    }

    /// `WKUserContentController` hält seine Empfänger fest; ohne diesen
    /// Umweg lebte der Coordinator nach dem Schließen weiter.
    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(_ target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            target?.userContentController(c, didReceive: m)
        }
    }
}

/// Das schwebende Fenster auf dem Fahrtbildschirm: Griff zum Verschieben,
/// Kreuz zum Schließen (nur für diese Fahrt), darunter der Player.
struct RideVideoCard: View {
    @AppStorage(RideVideo.linkKey) private var link = ""
    @AppStorage(RideVideo.positionKey) private var position = 0.0
    var onClose: () -> Void
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero
    /// Die Stelle beim Öffnen: danach rückt `position` weiter, der Player
    /// aber soll deswegen nicht von vorn anfangen.
    @State private var start: Int?

    static let size = CGSize(width: 224, height: 126)

    var body: some View {
        if let source = RideVideo.parse(link) {
            VStack(spacing: 0) {
                HStack {
                    Capsule().fill(.white.opacity(0.6)).frame(width: 28, height: 4)
                        .frame(maxWidth: .infinity)
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 22)
                    }
                    .accessibilityLabel(L("Video schließen"))
                }
                .frame(height: 22)
                .padding(.leading, 28)
                .background(.black.opacity(0.75))
                .contentShape(Rectangle())
                .gesture(DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        offset.width += value.translation.width
                        offset.height += value.translation.height
                    })
                RideVideoPlayer(source: source, start: start ?? resumeAt(source)) { seconds, video in
                    if let video, video != source.video {
                        var next = source
                        next.video = video
                        next.start = 0
                        link = next.link
                    }
                    position = seconds
                }
                .frame(width: Self.size.width, height: Self.size.height)
            }
            .frame(width: Self.size.width)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(.white.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
            .offset(x: offset.width + drag.width, y: offset.height + drag.height)
            .onAppear { if start == nil { start = resumeAt(source) } }
        }
    }

    /// Wo es weitergeht: die gespeicherte Stelle, sonst was der Link sagt.
    private func resumeAt(_ source: RideVideo.Source) -> Int {
        position > 1 ? Int(position) : source.start
    }
}
