# Pinnwerk

Native Mac-App, in der ich Notizen, Bilder und Links auf freien, zoombaren
Boards sammle und ordne. Nur für mich, nur auf diesem Mac, ohne Konto und Cloud.

## Ersetzt
Lose Notizen, Ordner mit Bildern und Lesezeichen. Board-Apps mit Konto und
Cloud-Zwang. Funktionen solcher Apps dürfen vorkommen, ihr Design nicht.

## Hauptaufgaben
1. Ein Board öffnen und frei verschieben und zoomen. Der Ausschnitt bleibt gespeichert.
2. Karten anlegen und ordnen: Text, Bild (per Drag-and-drop oder Einfügen), Link.
3. Mehrere Karten auswählen, kopieren, einfügen, duplizieren und Schritte rückgängig machen.

## Daten (SwiftData, versioniertes Schema ab Version 1)
- **Board**: id, name, sortIndex, createdAt, viewportX, viewportY, zoom
- **Card**: id, board, kind (text | image | link, später board, shortcut, column, arrow, stroke,
  audio, tasks, swatch), x, y, width, height, zIndex, text, linkURL, linkTitle, imageFile,
  createdAt, modifiedAt; seit Schema 6 (Phase 11) auch `items` (Aufgaben als JSON mit Häkchen,
  Fälligkeit, Erinnern), `swatch` (#RRGGBB) und `swatchFormat`
- **Bilddateien**: als Kopie in `~/Library/Application Support/Pinnwerk/Images/`,
  die Datenbank speichert nur den Dateinamen
- **Sicherung**: eine Datei `.pinnwerk-backup` (Apple Archive mit `boards.json` +
  `Images/`). Export und Import gehen über das Menü „Ablage“. Beim Import kann
  ich „Ersetzen“ oder „Hinzufügen“ wählen, es gibt eine Rückfrage.

## Form
Ein Fenster mit Seitenleiste (Boards) und freier Fläche. macOS 26 oder neuer.
Daten lokal, funktioniert offline, kein Konto. Einziger Netzwerkzugriff: die
**Linkvorschau** (Titel und Bild der einen Adresse, die man gerade hinzufügt, über
LinkPresentation von Apple; nie beim Öffnen eines Boards). Links öffnen sich im Standardbrowser.
Audiodateien spielt Pinnwerk selbst ab; Spotify-Karten steuern die Spotify-App über Apple Events.
Erinnerungen an fällige Aufgaben kommen als Mitteilung von macOS (lokal geplant, kein Netzwerk).
Läuft nur auf diesem Mac: „Sign to Run Locally“, Installation nach `~/Applications`.
Bundle-ID `com.danielhengst.pinnwerk`.

## Systemanbindung
Vollständige Menüleiste mit den üblichen Mac-Tastenkürzeln (⌘N, ⌘C/⌘V, ⌘D, ⌘Z/⇧⌘Z,
⌘+/⌘−/⌘0, ⌫). Drag-and-drop von Bildern und Links aus Finder und Browser.
Kein globales Kürzel, keine Menüleisten-App (vom Agenten entschieden).

## Vorbild
Keins. Pinnwerk entsteht aus den Anforderungen in diesem Dokument.

## Aussehen
Eigenes, schlichtes Design nach bama:mac-design: wirkt wie eine echte Mac-App,
heller und dunkler Modus, Akzentfarbe des Systems. Karten sind ruhig und gut
lesbar, die Fläche hat dezente Punkte zur Orientierung (vom Agenten entschieden).
VoiceOver-Beschriftungen und volle Tastaturbedienung.

## Qualität
500 Karten pro Board bleiben flüssig, gemessen und mit Werten belegt. Kein
Datenverlust nach Neustart oder Schemaänderung. Unit-Tests laufen nur mit einer
eigenen Testdatenbank im Arbeitsspeicher.

## Nicht in Version 1
- Unterboards, Aufgabenlisten, Spalten, Verbindungslinien, Suche, Export als PDF oder Bild (später)
- Netzwerkabrufe außer der Linkvorschau beim Hinzufügen (Phase 10c, Entscheidung vom 29.11.2026)
- Konten, Synchronisation, iPhone-App, Bezahlfunktionen, Veröffentlichung
