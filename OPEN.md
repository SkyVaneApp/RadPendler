# RadPendler — offen (Stand 04.12.2026, 1.30 (71) in TestFlight, Commit c8e412e)

Gesamtstand und Prüfliste: `HANDOVER.md`. Hier nur, was gerade in der Schwebe ist.

## 23.12.2026 — YouTube ausgebaut (1.31, nicht hochgeladen)

Der eingebettete YouTube-Player aus 1.30 ist wieder raus (`RideVideo.swift`, Tests, Einstellung, Videofenster,
Texte, Prüflistenpunkt r11, ⚠-Hinweis in `appstore/metadata.md`). Damit entfällt der Datenschutz-Vorbehalt zu Google;
Datenschutzseite und Fragebogen brauchen dafür nichts mehr. r11 unten ist erledigt, r12 bleibt.

## 1.30 (71) in TestFlight — 04.12.2026, `c8e412e`

Hochgeladen auf Ansage vor dem Gerätetest r11/r12. release-check GO, `./dev rules`/`./dev routes` grün, 458 Tests.
Erster Versuch scheiterte an BRouter-Drosselung („Please, retry later!“) nach zwei Routenläufen in Folge — nach
2 min Pause durch. Release-check-Hinweis: YouTube-Player schickt die Geräte-IP an Google → vor der Store-Einreichung
Datenschutzseite und -Fragebogen prüfen. „Was ist neu (1.30)“ fehlt noch (`/whatsnew`).

- Pendel-Knopf breit (Kapsel 58×36), Übersicht während der Fahrt normal → größer (×1,7) → aus, Reststrecke in der
  Ankunftspille, YouTube bei Fahrtbeginn (`RideVideo.swift`, Einstellungen → Fahrt). `./dev check` grün.
- **Auf dem Gerät prüfen:** `r11` (YouTube: spielt ohne Tippen? kein Fehler 152/153 des eingebetteten Players?
  Abbiegetöne parallel?) und `r12` (größere Übersicht im Querformat — passt sie unter die Knöpfe?). Im Browser
  nicht nachweisbar (headless blieb der Player „unstarted“), im Simulator nicht angesehen.
- Prüfliste neu veröffentlichen: das Artefakt `1cPcVH6bKB63rFqTYmGCLk` ist für die Artefakt-Werkzeuge dieser
  Sitzung nicht auffindbar („not found“) — von ihm prüfen lassen bzw. neu anlegen.
- Bekannte Grenzen: Video nur, solange die App vorne ist (Webplayer schweigt im Hintergrund); „zuletzt gesehen“
  heißt in RadPendler zuletzt gespielt, die YouTube-App gibt ihren Verlauf nicht heraus. Fensterposition gilt
  nur für die laufende Fahrt. `RideOverview.zoomed` wird nur noch von Tests benutzt.
- Wetter auf der großen Fahrtkarte: absichtlich nicht (Radar zu grob bei Kreuzungszoom), er hat zugestimmt.

**Nächster Schritt:** Gerätetest r11/r12 mit Build 71.

## 1.27 (67) in TestFlight (15.11.2026)

Inhalt: Rad nie gegen die Kreisverkehrsrichtung (`RoundaboutRule`, `TripPlanner.rightWayRound`,
Overpass-Kreisverkehre in `RoadData.rings`), „Fahrt beenden?“-Text gekürzt.

Hochgeladen auf Ansage mit `SKIP_ROUTES=1`, weil Overpass überlastet war (27–41 s, 502).
`./dev rules` grün, 429 Tests grün, release-check GO.

**Offen:**
- **`./dev routes` rot seit 1.27 — Ursache gefunden (24.11.2026):** leere bzw. abgebrochene Overpass-Antworten
  im neuen Cache `osm-roads-2` (Pinneberg: 0 Elemente vom 14.11.; Berlin: kürzeste Linie mit 0 m Hauptstraße,
  1 Ampel). Die Planung *hatte* Straßendaten, nur lückenhafte — das „keine Straßendaten“ im Protokoll kommt von
  der späteren Ring-Abfrage. Behoben in `2cbce0e` (`RoadData.validate`, Cache `osm-roads-3`). Danach
  `./dev routes` grün — aber **ohne** Straßendaten (Overpass 41 s bzw. 502). Auch der Lauf vor dem Upload
  war grün ohne Daten. Ein grüner Lauf **mit** Daten fehlt noch: nachholen, sobald Overpass unter 10 s antwortet.
- **1.28 (68) in TestFlight (24.11.2026, `d9f6911`)**, auf Ansage trotz release-check STOP: Weitersagen als erste Menüzeile (Sprechblase mit Herz), Linksabbieger an
  Ampeln kosten eine Wartezeit, Rechtsabbieger sparen die halbe (`BikeCandidate.turnCost`), leere
  Overpass-Antworten verworfen. `./dev check` grün (434 Tests).
- Prüfliste neu veröffentlichen (neuer Punkt `o16`), Gerätetest Rückweg über den Kreisverkehr.
- „Was ist neu (1.27/1.28)“ in `appstore/metadata.md` fehlt (`/whatsnew`), erst zur Einreichung nötig.

## Für das nächste Release bereit (30.11.2026)

- **App-Datenschutz-Fragebogen vor der nächsten Einreichung ändern** (StartPing): Nutzungsdaten →
  Produktinteraktion → Analytik, nicht verknüpft, kein Tracking — siehe `appstore/metadata.md` Punkt 5.
- Kurzanleitung, Funktionstipps, Regen-Hinweis (30.11.2026): Gerätetest `o17`/`o18` in der Prüfliste
  (Prüfliste neu veröffentlichen). Bilder: `AstroScripts/x_Skizzen/radpendler/2026-11-30_kurzanleitung.png`.
  Ungeprüft: „Weiter“ der Fahrt-Tour im Querformat (simweb trifft quer nicht), Regen-Hinweis im Hintergrund.

- VBB-Server je Anfrage aus der Uhr, Rückfall auf Transitous bei totem Server (CHANGELOG „Unveröffentlicht“).
  Committet, nicht hochgeladen. Bis dahin gilt für Build 69: App, die seit vor dem 30.11. im Speicher lag,
  einmal beenden. Offen, klein: Quellenangabe in den Einstellungen nennt noch `fahrinfo.vbb.de`.

## Ideen, nicht angefangen

- OSM-Daten korrigieren (`oneway=yes` am Ringradweg), falls er wirklich nur eine Richtung hat — seine
  Entscheidung, öffentliche Änderung.
- Kreisverkehrsregel auch in der Neuplanung unterwegs prüfen (`Replanner`); heute trägt nur der
  Zwischenpunkt aus dem Plan sie dorthin, und `WaypointRouting.ahead` lässt ihn in 150 m Nähe fallen.
