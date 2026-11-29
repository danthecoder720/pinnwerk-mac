# Pinnwerk

A native macOS app in SwiftUI. It runs on this Mac only, with a local
SwiftData database and no server.

## Projektregeln von Daniel (gelten vor allem anderen)

- Pinnwerk ist ein eigenständiges Produkt aus Daniels Anforderungen (`docs/BRIEF.md`, `docs/STORIES.md`, `docs/UX.md`).
- Keine fremde App als Vorlage oder Quelle, auch nicht Milanote: keine Analyse, keine Screenshots, kein Dekompilieren, kein `bama:clone`, keine übernommenen Namen, Texte, Icons, Grafiken oder Layouts.
  Entscheidung vom 2026-11-29: Funktionen, die Milanote auch hat, dürfen vorkommen, sein Design nicht. Neue Funktionen außerhalb der Stories vorher mit Daniel absprechen.
  Neue Entscheidung vom 2026-11-29 (nach Phase 8): Daniel hat verlangt, die Funktionen auf milanote.com und help.milanote.com zu recherchieren (Ergebnis: docs/research/FUNKTIONSABGLEICH.md) und das **Layout nah an Milanote** zu halten: Werkzeugleiste links an der Fläche, aus der man Kartenarten auf die Fläche zieht, Pfadleiste oben links, Board-Titel oben in der Mitte, Fach „Unsortiert“ oben rechts. Weiterhin gilt: keine kopierten Icons, Grafiken, Texte oder Namen; Symbole, Farben und Wörter gestaltet Pinnwerk selbst.
- Mit Daniel Deutsch sprechen, Fachbegriffe kurz erklären. Die App ist auf Deutsch, Begriffe nach `docs/GLOSSARY.md`.
- Fragen, bevor etwas installiert, eine fremde Bibliothek eingebaut, fremde Dateien gelöscht oder etwas hochgeladen oder veröffentlicht wird.
- Offen sagen, was ungetestet ist.
- Die App macht keine Netzwerkzugriffe ohne Daniels ausdrückliche Zustimmung. Zugestimmt (2026-11-29, geändert am selben Tag in Phase 10c): Linkvorschau **automatisch beim Hinzufügen eines Links** und über „Vorschau neu laden“ je Karte, dann genau diese eine Adresse (mit Apples LinkPresentation, auch für Spotify-Links; nur in `Media/LinkPreviewService.swift`, ein Unit-Test prüft das). Kein Abruf beim Öffnen eines Boards. Keine eingebetteten Player: Audiodateien spielt Pinnwerk selbst (AVFoundation), Spotify-Lieder spielt die Spotify-App auf Befehl von Pinnwerk (Apple Events, Erlaubnis fragt macOS).
- Kein Datenverlust: Das Schema ist versioniert (`Sources/PinnwerkKit/Schema.swift`). Ein veröffentlichtes `SchemaVn` wird nie geändert. Jede Änderung bekommt ein neues Schema und eine Migrationsstufe samt Test. Aktuell: Schema 4 (Phase 10b: Striche mit `pen` und `ink`), Tests `migratesV1Store` (OrganizeTests), `migratesV2Store` (CreativeTests) und `migratesV3Store` (DrawingTests). Vor dem ersten Öffnen mit neuem Schema legt `Store.copyBefore(schema:)` eine Kopie unter „Sicherungen“ ab. Neue Felder auch in `CardSnapshot` (mit `decodeIfPresent`) und in der Sicherung nachziehen.
- Unterboards: Das übergeordnete Board ergibt sich aus der Board-Karte, die darauf zeigt (`BoardTree`), nicht aus einem eigenen Feld. Schritte über mehrere Karten (Spalten, In Board legen, Unsortiert) mit `trackAll()` / `registerDiff()` eintragen.
- Tests nur mit eigener Testdatenbank (Arbeitsspeicher oder `/tmp`), nie mit `~/Library/Application Support/Pinnwerk/`.
- Nur für diesen Mac: kein App Store, kein Developer Program, keine Notarisierung. Signatur ad hoc („Sign to Run Locally“), Installation nach `~/Applications`.
- Bundle-ID `com.danielhengst.pinnwerk`. Git-Autor nur lokal: „Daniel Hengst“ <daniel@localhost>.
- Qualität: 500 Karten pro Board bleiben flüssig (gemessen, Werte in `docs/PERFORMANCE.md`). Hell und dunkel, Tastaturbedienung, VoiceOver-Beschriftungen.

### Ablauf je Phase
Eine Phase nach der anderen, danach anhalten, Ergebnis zeigen und auf Daniels OK warten.
In jeder Code-Phase: `bama:swift-swiftui` nutzen, mit `bama:build-and-verify` prüfen, Bildschirmfotos in Hell und Dunkel zeigen, erklären, wie Daniel testet, **erst nach Daniels OK lokal committen** und `docs/STORIES.md` (Status) aktualisieren.
Phasen: 0 Werkzeuge · 1 Brief · 2 Stories · 3 UX · 4 Gerüst · 5 Fläche, Textkarten, Speichern, 500-Karten-Test · 6 Bild- und Linkkarten · 7 Auswahl, Widerrufen, Menüs, Kürzel · 8 Gesamttest und Icon · 9 Ordnen · 10 Kreativ (10a Zettel, Farben, Pfeile; 10b Stifte) · 11 Planen · 12 Schreiben · 13 Medien · 14 Finden · 15 Zeigen.

## Layout

- `Sources/Pinnwerk/` the app. `App.swift` has the window, menus, and the database location.
- `Sources/PinnwerkKit/` the SwiftData schema (versioned), rules and data logic with no SwiftUI. Tests in `Tests/PinnwerkKitTests/` use an in-memory or /tmp store.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/Pinnwerk.app`.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
- `docs/` the brief, the screen index, and the user stories, when they exist.

## Build and check

- Install for daily use: `scripts/install.sh` (quits a running Pinnwerk, builds, installs, restarts).
- Build and install: `./build.sh`. Add `--open` to restart the app with the new build. The build shows warnings; fix them.
- Unit tests: `swift test --scratch-path ~/Library/Developer/Pinnwerk/test-build`.
- Self-test (the app's real functions on a /tmp store): `tools/selftest.sh`. Exit 0 when every check passes. Add a check for every story with logic in `SelfTest.swift`. Keep other apps from taking focus while it runs: the typing checks need the test window to be key.
- Backup timing (slow, about a minute): `PINNWERK_MESSUNG=1 swift test --scratch-path ~/Library/Developer/Pinnwerk/test-build --filter backupTiming`.
- After every UI change, take snapshots with sample data and look at them: `tools/snap.sh`.
  It writes `/tmp/Pinnwerk-shots/<page>-light.png` and `-dark.png` for every `SnapshotPage` in `Snapshot.swift`, then quits. `APP_SNAPSHOT_PAGES=board-karten,board-leer tools/snap.sh` limits the pages.
  For a panel, sheet, or popover, add a `SnapshotPage` case that opens it.
- Snapshots, seed data, and the self-test refuse to run without `APP_STORE` in /tmp.
- Never test against the real database in `~/Library/Application Support/Pinnwerk/`.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/Pinnwerk-shots/*-layout.json`. Both print PASS.
- A change is done when the build has no errors, the grid checks pass, and you looked at the light and dark snapshots.

## Design rules

- Use Apple's controls and system styles. The accent is the system accent (`UI/Theme.swift`, `ThemeStore.defaultID = "system"`). There is no Settings window in version 1.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored text), and `Palette.onAccent` (text on an accent fill). Never hard-code colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus ring or selected text on open), `.fitsContent()` on sheets and Settings tabs (no scroll bar with nothing to scroll). System scroll bars. Both in `UI/WindowBehavior.swift`.
- Window chrome (title bar, toolbar, sidebar, menus, sheets) stays system. Buttons use system styles, like `.borderedProminent`.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed grays or white for text.
- Every action has a menu bar item and a keyboard shortcut.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Liquid Glass belongs to floating controls only, never to content.

## Skills

The bama plugin has a skill for each step: `mac-design` (design rules),
`design-system` (accent and tokens), `layout-grid`, `ux-design`,
`swift-swiftui`, `os-integrations`, `performance`, `build-and-verify`,
`test-mac-app`, `app-icon`, `user-stories`, and `improve-loop`. Use them.

## Git

- Commit only after Daniel's OK for the phase, with a message that says what the user can now do. Never push (there is no remote).

### Pfeile (Phase 10a)
- Ein Pfeil ist eine `Card` mit `kind == .arrow` und `fromCard`/`toCard`. Auf der Fläche liegt er in `arrows`/`arrowLayers`, **nie** in `cards`/`layers`. Kartenzählungen nehmen Pfeile aus (`BoardTree.cardCount`).
- Wer Karten kopiert, dupliziert, verschiebt oder löscht, nimmt Pfeile mit: `withArrows(_:)` beim Kopieren, `arrowsTouching(_:)` beim Löschen. Nach jeder Änderung an einem Kartenrahmen `layoutArrows(touching:)` aufrufen.
- Pfeile ohne Karten bleiben während der Sitzung für ⌘Z liegen (unsichtbar) und werden beim Start von `ArrowGeometry.removeDangling(in:)` gelöscht.
- Farben: Name in `CardColor` (Kit), Farbwerte nur in `CardPalette` (App). Das alte `Palette` in Theme.swift ist die Akzentfarbe.

### Striche (Phase 10b)
- Ein Strich ist eine `Card` mit `kind == .stroke`, `pen` (Pen.rawValue) und `ink` (Punkte bezogen auf das Kartenrechteck, `StrokeGeometry.encode`). Er liegt in `cards`/`layers` wie jede Karte; `CardLayer` zeichnet ihn ohne Fläche.
- Treffer immer über `topmost(at:)` (BoardCanvasView+Drawing.swift), nie direkt über `CardGeometry.topmost`: Striche zählen nur auf ihrer Linie. Für Pfeile `topmost(at:strokes: false)`.
- Striche kommen nicht ins Fach, nicht in Spalten, nicht in Kartenzählungen (`BoardTree.cardCount`).
