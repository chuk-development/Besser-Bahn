# Besser-Bahn

Premium Deutsche-Bahn companion app. Flutter app in `flutter-app/`, self-hosted
delay-prediction API in `prediction-service/`, API probes in `api-tests/`.

## Workflow — ALWAYS commit & push after changes

After every change that leaves the working tree in a good state (code compiles /
`flutter analyze` clean), **commit and push immediately**:

```
git add -A && git commit -m "<conventional message>" && git push
```

- Use Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`…).
- Don't wait to batch unrelated work — commit each logical change as it lands.
- **Never commit secrets**: Android signing keys / upload key
  (`android/*.jks`, `*.keystore`, `encrypted_upload_key.zip`,
  `upload_certificate.pem`, `pepk.jar`), `key.properties`. These are gitignored —
  keep them that way.

Kein CodeRabbit in diesem Repo (Regel 2026-11-17): kein pre-push-Hook, kein
`cr review`. Die App hat keine sicherheitskritische Server-Seite, die das lohnt.

## Network / endpoints — health-check discipline

`api-tests/healthcheck/` (Dart, runs on `dart:io` — the app's own TLS stack)
probes every upstream endpoint the app depends on and asserts the response still
has the shape we parse. One file per group in `lib/checks/`, shared HTTP/pacing
in `lib/src/core.dart`. Daily GitHub Action: `.github/workflows/api-health.yml`
(opens an issue on failure). There is no Python in the repo any more.

- **At the start of every session that touches network/data code, run it first**
  (`cd api-tests/healthcheck && dart run bin/healthcheck.dart`, filter with
  `--only <text>` / `--group <file>`). If a hard check fails, an upstream
  endpoint changed — investigate and switch/fix the endpoint *before* doing other
  work, don't build on a broken API.
- **Whenever you add or change networking** (a new endpoint, media type, request
  shape, or response parsing), **add or extend a check in `api-tests/healthcheck/lib/checks/`** to
  cover it, and run the script to confirm it passes.
- **Full run takes ~12 min** (pacing + 429 backoff). Run it in the background
  or with `--only`/`--group`; a 5-min tool timeout kills it with exit 137.
  A single 429 or "all Overpass mirrors unavailable" after many runs is
  transient: rerun that check alone before you investigate.
- Soft checks (`soft=True`) warn instead of fail — use for known-flaky sources
  (e.g. the public HAFAS mirror).

## Repo hygiene

Only Flutter app code, the prediction service, api-tests, and docs belong in the
repo. Do **not** commit dev artifacts: screenshots (`screenshot-*.png`), tool
caches (`.playwright-mcp/`), signing keys. They're gitignored — keep them out.

## Architecture notes

- Data layer prefers the **DB Vendo backend** (`app.services-bahn.de/mob`, the
  DB Navigator app's API) over the bahn.de website (Akamai-blocked) and the
  public HAFAS mirror (`v6.db.transport.rest`, unreliable/down).
- Route map geometry comes from `GET /mob/zuglauf/{id}` (`zuglauf.v2+json`) —
  the exact track polyline DB draws on its own map. Cached per physical route in
  `lib/core/polyline_cache.dart`.
- New app structure lives under `flutter-app/lib/screens/`,
  `providers/` (Riverpod), `router/` (GoRouter), `services/`.
- **DB orders carry no price.** `GET /mob/auftrag/.../kundenwunsch/...` has no
  price field (checked in the DB Navigator APK: `StandardInfosModel`,
  `ReiseInfosModel`, `KatalogInfosModel`). The only source is the printed
  ticket HTML → `DbTicket.priceFromTicketHtml` (best effort, null when the
  ticket prints none). Local saved trips only have the search price.
- **„Ticket hinzufügen“ ist nicht im Konto.** DB Navigator lädt ein fremdes
  Ticket mit `POST /mob/auftrag/{nr}/manuellLaden` (Body `{"nachname": …}`,
  ohne Login, Media `auftraege.v11`) und speichert es NUR auf dem Gerät
  (Tabelle `manuellGeladeneAuftragsinfos`). Darum taucht es weder in
  `reisenuebersicht` noch auf einem zweiten Gerät auf. Die Antwort enthält
  jedes Ticket komplett (`auftragsbezogeneReisen[]`, gleiche Form wie
  `GET …/kundenwunsch`). Der mitgelieferte `anonymerZugriff.accessToken`
  bringt bei `GET …/kundenwunsch` nur `403 TOKEN`; wir laden zum
  Aktualisieren einfach neu per Nachname (`ManualOrdersController`,
  Speicher: Secure Storage `db_manual_orders_v1`, bleibt nach Logout).
  Fehler stehen in `details.typ` (`AUFTRAG_NICHT_GEFUNDEN`,
  `AUFTRAG_LOGIN_REQUIRED`, …). Mit curl kommt `452 OPS_BLOCKED`
  (Akamai sperrt den TLS-Fingerabdruck), mit `dart:io` geht es.
- **Akamai prüft den TLS-Fingerabdruck, nicht die Header.** Seit 2026-11-13
  sperrt es auf `/mob` (bahnhofstafel, angebote/*) Chrome-artige Clients
  (`curl_cffi` chrome, curl) mit `452 OPS_BLOCKED`; `dart:io` kommt durch.
  Darum ist der Healthcheck in Dart. Probe-Requests von Hand: auch mit Dart
  machen, sonst sieht man eine Sperre, die die App nicht hat.
- **`dart:io` folgt bei POST keiner Weiterleitung.** BVG, NAH.SH und VBB sind
  2026-11 auf `*.hafas.cloud` umgezogen (307); die App blieb am 307 hängen,
  Python folgte und meldete grün. Neue Gates: `bvg.hafas.cloud/apps/gate`,
  `vbb.hafas.cloud/gate` (VBB seit 2026-11-30),
  `nahsh.hafas.cloud/gate`.
- **BahnBonus-Nummer** kommt im normalen Login mit: `bbStatus.loyaltyNumber`.
  Dafür ist kein zweiter BahnBonus-Login nötig (der gilt nur für CO₂).
- **BahnBonus-Bereich (#112)** (`screens/profile/bahnbonus_screen.dart`,
  `providers/bahnbonus_provider.dart`, `models/bahnbonus.dart`): gleiche
  Dienste wie die BahnBonus-App (APK `com.deutschebahn.bahnbonus` 3.8.1,
  nur bei APKPure), gleicher `fe_bb_app`-Token und App-Keys wie CO₂.
  Basis `apis.deutschebahn.com/db/apis/bahnbonus/`: `loyalty-service`
  (`v3/customer/loyalty`, `v3/customer/transactions?type=bonus|status&after=`,
  `v2/program-infos`), `benefits-service` (`v1/digital-vouchers`,
  `v1/status-benefits?partner=Deutsche Bahn`, `v1/swap-offers`, `POST
  v1/swap-offers/{id}/redemptions`). Die digitale Karte ist ein Aztec-Code
  `BB0001661749;<pvNumber ?? accountNumber>`, 5 Layer, 33 % (#134). Die
  Original-App setzt davor noch eine UTF-8-Kennung (ECI), das kann unser
  Encoder nicht: gescannter Text gleich, Muster nicht Punkt für Punkt.
  Prämienwelt angemeldet öffnen: `POST accounts.bahn.de/auth/realms/db/
  self-impersonation/create-session-link` mit `{"redirectUri": …}` →
  `sessionLink`. Der Shop selbst (`rewards-service/v1`: `category-tree`,
  `cart/*`, `order/place` mit Lieferadresse) ist NICHT nachgebaut, dafür
  der Browser-Link. Antworten sind nur aus den Kotlin-Modellen bekannt,
  noch nie live mit Token gesehen: bei Parse-Fehlern zuerst dort prüfen.
- **Lokales Flutter ist neuer als der Pin** (`flutter: 3.47.0` in
  `pubspec.yaml`, für IzzyOnDroid). `flutter analyze/test` lokal mit
  `--no-pub`. Neues Paket: Pin kurz anheben, `flutter pub add`, Pin
  zurück, `pubspec.lock` zurücksetzen und nur die neuen Einträge von Hand
  übernehmen (sonst steht `flutter: 3.50.0` im Lock und SDK-Pakete springen).
- **Release bauen (seit 2.10.0):** Flutter 3.47.0 liegt als Worktree in
  `~/development/flutter-3.47.0`, JDK 21 in `/usr/lib/jvm/java-21-openjdk-amd64`.
  Aus einem sauberen `git worktree` am Release-Commit bauen (fremde
  uncommittete Änderungen sonst in der APK), `key.properties` +
  `upload-keystore.jks` hineinkopieren, dann Schritte aus `BUILDING.md`.
  Zertifikat prüfen: `apksigner verify --print-certs` → `6b5c49…`.
  GitHub-Release: Tag = Version, Assets `BesserBahn-<v>-<abi>.apk`.
- **Karten-Performance messen:** `flutter-app/tool/map_scenario.dart` (fährt
  Strecken- und Bahnhofskarte selbst ab, misst UI-Zeit, Hänger, RAM, fehlende
  Kacheln; Ablauf und Zahlen in `tool/map_bench/README.md`). Auf dem
  pve-Emulator nur UI-Zeiten vergleichen, die GPU ist dort Software.
- **Karte seit 2026-12-23 ohne `vector_map_tiles`:** `core/basemap_tiles.dart`
  macht aus `.pbf` selbst Bilder (Worker-Isolates, 1 Schritt pro Frame, PNG
  auf Platte, `ImageCache`). Regeln, die nicht wieder verloren gehen dürfen:
  Karte startet schon im ersten Bild an der richtigen Stelle (`AppMap._fitted`;
  `initialCameraFit` von flutter_map zeigt erst Zoom 17 in Deutschlands Mitte
  und fror damit bei langen ICE-Strecken minutenlang ein), kein Ticker für den
  Live-Zug (Timer nach Tempo), Quelldaten eine Zoomstufe höher (4 Kacheln pro
  Download, sonst ~8 MB pro ICE-Karte). Etagenkarte nie unter Zoom 14 laden
  (`_IndoorLayer`).
- **OpenFreeMap-Kachel-URL enthält das Build-Datum** (`planet/20261220_…/`),
  alte Builds werden gelöscht. Der Stil kommt zuerst von Platte, darum holt
  `refreshSources()` bei 404 oder nach einem Tag die neue Adresse.
- **flutter_map lässt Kacheln leer:** Sein Aufräum-Timer rechnet mit der
  Kamera des zuletzt gezeichneten Bildes und wirft bei langsamen Frames gerade
  geladene Kacheln weg; danach lädt sie niemand. Darum braucht jede
  `TileLayer` `settledTileUpdates()` (`tile_cache.dart`), Nachweis in
  `test/settled_tiles_test.dart`. 8.3.0 lud außerdem beim
  Doppeltipp-Ziehen-Zoom nichts, darum mindestens 8.3.2.
- **Störungen unterwegs (2026-11-13):** Der Live-Tracker
  (`live_trip_provider.dart`) sucht bei „Halt entfällt“ oder verpasstem
  Anschluss selbst den Ersatz (`_offerReplacement`, `pickReplacement`) und
  pusht „Nimm RE2 21:04 Gl. 6 → an 21:24“. Fortschritt immer über
  `withLiveTimes()` (gespeicherte Zeiten sind veraltet). Fahrgastrechte-Regeln
  je Ticket in `core/disruption_rights.dart` (Quellen im Kopf der Datei),
  Karte `widgets/rights_now_card.dart`. Ersatzbus/„Zug beginnt hier“:
  `legHints()` in `connection_detail_screen.dart`.
- **`flutter test` flakes:** a few files fail with `Unable to connect to
  flutter_tester process: WebSocketException` on a full parallel run. That is
  the runner, not the test — rerun those files alone before you debug.
- **Träwelling symbol on each train in the connection view** (`_LegSection` →
  `TrainDetailView.headerAction`, tooltip „In Träwelling einchecken“). Commit
  `fcfeb9c` dropped it together with the redundant „Weitere Abfahrten“ button.
  Auto-check-in on save only runs when that setting is on. The symbol is the
  documented per-leg check-in (#108). Do not remove it when cleaning header
  buttons. The Zugnummer screen has its own copy in the search row.
- **Träwelling-Check-in an geteilten Bahnhöfen (#109):** Ein Name kann bei
  Träwelling mehrere Halte haben (München Hbf vs. „München Hbf Gl.27-36“ für
  Gleis 27–36). Der Zug steht nur auf der Tafel seines echten Halts.
  `checkinFromTrip` probiert darum bis zu 4 Kandidaten (EVA, gleicher Name,
  gleicher Namensanfang). Das Logo-SVG ist ein weißer Pfad und wird immer
  eingefärbt (`TraewellingLogo`). Der Login-Zustand wird asynchron geladen:
  vor „angemeldet?“ immer `traewellingAuthProvider.notifier.ready` abwarten.
- **Umstiegs-Weg als Text (2026-11-15):** `core/indoor_nav/indoor_route.dart`
  plant Gleis → Gleis Ebene für Ebene aus den bahnhof.de-POIs (Gleise,
  Treppen, Rolltreppen, Aufzüge haben `level`) und gibt kurze Schritte aus
  („nach vorne (Zugspitze) zur Treppe, runter auf Ebene −2“); angezeigt in
  der Umstiegs-Zeile (`transferWayProvider`). Eine 2,5D-Ansicht aus
  gestapelten Etagenplänen und Schrittzähler-Navigation wurden gebaut und
  wieder entfernt (9e11250): unlesbar, half niemandem. Recherche: es gibt
  KEINE offenen 3D-Modelle von DB-Bahnhöfen (BIM nur intern, LoD2 nur
  Hüllen), kein Indoor-Routing bei DB (`calculateroute` ist Outdoor,
  bahnhof.de/DB Navigator 26.12 haben keins), AR ohne ARCore/Beacons nicht
  machbar. Beste offene Quelle für genaueres Routing: OSM-Indoor
  (`level`, `indoor`, `highway=elevator`; Hamburg Hbf teilweise erfasst).
- **Split-Ticketing und Rate-Limit (gemessen 2026-12-01):** Split fragt
  `angebote/fahrplan` einmal pro Halt-Paar (n·(n−1)/2, 12 Halte = 66).
  Probe `api-tests/healthcheck/tool/split_ratelimit_probe.dart [pauseMs]
  [halte] [parallel]`: 66 Suchen mit 400 ms Pause, ohne Pause, 8 parallel
  und 32 parallel (66 in 4 s) gingen alle ohne 429 durch, zusammen ~260
  Anfragen in wenigen Minuten. Die alte Notiz „429 nach ~10 in 6 s" gilt für
  diesen Endpunkt nicht mehr. Ein 429 ist trotzdem möglich, also den
  Retry-Pfad behalten.
- **Wiederholende Reisen (#123):** `core/recurring_trips.dart` (reine Logik),
  `providers/recurring_trips_provider.dart`. Es gibt KEINEN Hintergrund-Job
  (kein workmanager): die tägliche Suche (1×/Tag, ≤ 3 h vor Abfahrt) läuft nur,
  wenn die App läuft (`RecurringTripRunner`, Start/Resume/5-min-Timer). Gefundene
  Fahrt = normale gespeicherte Reise. Pings gehen als `extra` in
  `TripReminderScheduler.sync` (gleicher ID-Bereich, sonst löscht `cancelReminders`
  sie); ohne Suche kommt der Modus „immer“ aus dem Fahrplan.
- **Bestpreis-Kalender (#122, gemessen 2026-12-09):** ein
  `angebote/tagesbestpreis` pro Tag. 35 Tage am Stück (300 ms Pause) gingen
  ohne 429, jeder Aufruf 2–10 s. Darum Standard 4 Wochen, streng
  nacheinander, Stopp beim ersten 429 (`BestPriceCalendarLoader`). Probe:
  `api-tests/healthcheck/tool/bestpreis_ratelimit_probe.dart [tage] [pauseMs]`.
  Tagesminimum selbst aus den Preisen rechnen: DB setzt `istBestpreis` auch
  auf Teilpreise.
- **Knappe Umstiege:** `minUmstiegsdauer` kann die Bahnhofs-Mindestzeit nur
  erhöhen, nie senken. „Schneller ankommen“ (`utils/tight_chain.dart`) baut
  die Kette darum selbst, Hop für Hop mit 3 min.
- **Ticket-Reiseplan:** Ein Ticket baut den gebuchten Plan bei jedem Öffnen
  neu; getauschte Züge kommen aus der gespeicherten Reise (gleicher Key).
- **bahnhof.de heißt jetzt auch db.info (2026-11-17):** `sitemap.xml` und
  `robots.txt` nennen `https://db.info/...` als kanonische Adresse. Gleiche
  Seiten, gleiche Slugs; `www.bahnhof.de/<slug>/karte` liefert noch
  byte-gleich. Fällt bahnhof.de irgendwann weg: Host in der App auf `db.info`
  umstellen.
- **Rad in der Reisegruppe (#68):** Jede Verbindung trägt
  `angebote.fahrradmitnahmeMoeglich` (`MOEGLICH` / `NICHT_MOEGLICH` /
  `NICHT_BEWERTBAR`). `NICHT_MOEGLICH` kommt ohne Preis und mit Abschnitts-Notiz
  `MDA-REMO-MSG-3006` „Stellplätze nicht reservierbar“ (gleicher ICE, andere
  Stunde: ausgebucht). Filter „Nur mit Rad“ blendet nur `NICHT_MOEGLICH` aus.
- **Aufzug kaputt am Umstieg (#73):** Vendo-Suche hat KEINEN Parameter zum
  Meiden eines Bahnhofs (kein `ausschluss`/`avoid` im DB-Navigator-26.12-APK).
  „Anderen Umsteigebahnhof suchen“ = normale Suche + Client-Filter
  `changesAt()` (`core/lift_outage_transfer.dart`), blättert bis 2× „Später“.
  „Mehr Umstiegszeit“ = Profil-Minimum + 10 min als `minUmstiegsdauer`.
- **Ticket-Import ohne Konto (#61):** PDF / Text / geteilter Text enden alle
  in „Ticket hinzufügen“ (`manuellLaden`) mit vorbefüllten Feldern zum
  Prüfen; ein „Reise teilen“-Link (`GET /mob/angebote/verbindung/{vbid}` →
  `recon`) wird als lokale Reise ohne Ticket gespeichert. PDF-Text liest
  `core/ticket_import/pdf_text.dart` (reines Dart, kein PDFium: pdfrx lädt
  Binaries beim Build, schlecht für IzzyOnDroid). Android-Share-Intent über
  Kanal `dev.chuk.betterbahn/share_import` in `MainActivity`. Falle: eine
  Regex `\d+\s+\d+\s+obj` braucht auf Binär-PDFs Sekunden; InDesign schreibt
  für einfache Fonts eine 2-Byte-Codespace-CMap (gilt trotzdem 1 Byte). Aztec
  fehlt: der einzige fertige Scanner (`mobile_scanner`) braucht ML Kit (GMS).
- **Screenreader (#74):** Karten und Zeilen der Hauptabläufe sind je EIN
  Semantics-Knoten mit einem Satz aus `core/a11y_labels.dart` (Wortlaut an
  einem Ort, auch für die Übersetzung). `test/a11y_flows_test.dart` prüft
  Sätze und die Guidelines (48 dp, Labels, Kontrast). Falle: die
  Tap-Target-Guideline überspringt Knoten, die über den Bildschirmrand ragen
  (Chips in horizontal scrollenden Leisten) — dafür breites Test-Fenster.
- **Homescreen-Widget (#65):** lokales Plugin `packages/trip_widget`
  (AppWidgetProvider + RemoteViews). Dart (`TripWidgetSnapshot`,
  `tripWidgetSyncProvider`) schreibt bei jeder Library-Änderung und jedem
  Live-Poll einen Snapshot mit Phasen und absoluten Zeiten; das Widget zählt
  die Minuten selbst (Nicht-Wakeup-Alarm, minütlich nur unter 2 h). Tipp
  nutzt das Extra `LIVE_TRIP_KEY` von `live_update` → öffnet die Reise wie
  der Live-Update-Chip. Der headless GPS-Isolate hat keine Live-Daten und
  schreibt nichts.
- **Overpass:** overpass-api.de antwortet auf Browser-UA mit 406; für
  Handproben einen Spiegel nehmen, keinen eigenen UA setzen.
- **Live-Update läuft ohne Dart weiter (#138):** Android friert die App kurz
  nach dem Verlassen ein. `LiveUpdateService._steps` rechnet darum alle
  späteren Schritte der Reise voraus, `LiveUpdateSchedule.kt` zeigt sie per
  Alarm. Neue Texte im Chip also immer in `_content(journey, trip, at)` bauen,
  nie nur für „jetzt“. Weggewischt gilt pro Reise auch nach App-Neustart.
- **Native Ressourcen nie nur per Name aus Dart ansprechen (#139):** der
  Release-Build wirft Drawables weg, die kein Kotlin-Code über `R.drawable`
  nennt. In 2.10.0 fehlten so die Zug-Icons, Ersatz war die Chat-Blase.
- **Gespeicherte Reisen bleiben 1 Jahr / 150 Stück** unter „Vergangene Reisen“
  (#135, vorher 7 Tage); Regel in `keepRecentJourneys`.
- **Native Tests:** `cd flutter-app/android && ./gradlew
  :live_update:testDebugUnitTest` braucht JDK 21 (Robolectric, SDK 36/37).
- **Bauen auf pve (CT 122 `bau`):** Toolchain nicht in dessen `/tmp` legen, das
  ist RAM. Am 2026-12-23 brachten 18 GB dort plus Gradle den ganzen Host auf
  Load 660.
