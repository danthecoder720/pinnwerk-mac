# Pinnwerk – Bedienkonzept

Ohne Code. Die Begriffe stehen in `docs/GLOSSARY.md`, die Details je Aufgabe
im `UX:`-Block der jeweiligen Story in `docs/STORIES.md`.

## 1. Das Fenster

```text
┌───────────────┬──────────────────────────────────────────────────────────┐
│ ● ● ●     [◧] │  Reiseideen                 [≡+] [🔗+] [🖼+]   [100 % ▾]  │  ← Symbolleiste
├───────────────┼──────────────────────────────────────────────────────────┤
│ BOARDS        │   ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  │
│ ▸ Reiseideen  │   ·  ┌──────────┐ ·  ·  ·  ·  ┌────────────┐ ·  ·  ·  ·  │
│   Küche       │   ·  │ Textkarte│ ·  ·  ·  ·  │  Bildkarte │ ·  ·  ·  ·  │
│   Lesestoff   │   ·  └──────────┘ ·  ·  ·  ·  │            │ ·  ·  ·  ·  │
│               │   ·  ·  ·  ·  ┌───────────┐  └────────────┘ ·  ·  ·  ·  │
│               │   ·  ·  ·  ·  │ 🔗 Titel   │  ·  ·  ·  ·  ·  ·  ·  ·  ·  │
│               │   ·  ·  ·  ·  │ domain.de │  ·  ·  ·  ·  ·  ·  ·  ·  ·  │
│               │   ·  ·  ·  ·  └───────────┘  ·  ·  ·  ·  ·  ·  ·  ·  ·  │
│ [+]           │   ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  ·  │
└───────────────┴──────────────────────────────────────────────────────────┘
```

- **Seitenleiste** (Systemstil von macOS 26): Überschrift „Boards“, darunter die Boards in eigener Reihenfolge, unten der Knopf [+] „Neues Board“. Ein- und ausblenden mit ⌃⌘S.
- **Symbolleiste:** Der Fenstertitel ist der Boardname. Rechts stehen drei Knöpfe nur mit Symbol (Neue Textkarte, Neuer Link …, Bild hinzufügen …) und ein Menü mit der Zoomstufe („100 %“), das Vergrößern, Verkleinern, Originalgröße und Alles zeigen enthält.
- **Fläche:** ohne Rand, mit einem dezenten Punktraster. Ab einer Zoomstufe unter 25 % wird das Raster ausgeblendet, damit es nicht flimmert.
- **Kein Inspektor, keine zweite Fensterart.** Alles wird direkt auf der Karte bearbeitet.

## 2. Karten: Aussehen nach Zustand

| Zustand | Aussehen | Nicht nur Farbe, weil … |
|---|---|---|
| Normal | Fläche in Kartenfarbe (hell: fast weiß, dunkel: dunkles Grau), feiner Rand, leichter Schatten | – |
| Zeiger darüber | Rand etwas kräftiger, sonst keine Verschiebung des Layouts | – |
| Ausgewählt | 2-pt-Rand in der Akzentfarbe des Systems, Griff unten rechts | Der Griff erscheint zusätzlich. |
| Bearbeiten | Rand in Akzentfarbe, Textcursor, Karte leicht angehoben (stärkerer Schatten) | Cursor und Schatten |
| Tastaturfokus | Systemfokusring | Systemstandard |

Langer Text wird unten mit „…“ abgeschnitten (geändert in Phase 5: ein weiches
Ausblenden kostete bei 500 Karten spürbar Leistung und sah beim Zoomen unruhig aus).
Im Modus Bearbeiten scrollt der ganze Text in der Karte.

## 3. Maus, Trackpad, Tastatur auf der Fläche

| Geste | Wirkung |
|---|---|
| Klick auf eine Karte | auswählen (die bisherige Auswahl wird ersetzt) |
| ⇧-Klick / ⌘-Klick | zur Auswahl hinzufügen oder entfernen |
| Ziehen auf freier Fläche | Auswahlrahmen |
| Ziehen einer Karte | Bewegen (alle ausgewählten Karten) |
| Doppelklick auf freie Fläche | Neue Textkarte an dieser Stelle |
| Doppelklick auf eine Karte, oder ↩ | Bearbeiten (Textkarte: Text · Linkkarte: Titel · Bildkarte: nichts) |
| ⌘-Klick auf eine Linkkarte, oder ⌘O | Im Browser öffnen |
| Zwei Finger / Mausrad | Verschieben |
| Leertaste halten und ziehen | Verschieben (der Zeiger wird zur Hand) |
| Pinch / ⌘-Mausrad | Zoom um den Zeiger |
| Pfeiltasten (⇧ = 10 pt) | Auswahl bewegen |
| ⌥-Pfeiltasten | nächste Karte in dieser Richtung auswählen |
| Esc | erst Bearbeiten beenden, dann Auswahl aufheben |
| ⌫ | Auswahl löschen (mit ⌘Z zurückholbar) |
| Rechtsklick | Kontextmenü der Karte oder der freien Fläche |

**Kontextmenü Karte:** Bearbeiten · Im Browser öffnen (nur Link) · Adresse bearbeiten … (nur Link) · Im Finder zeigen (nur Bild) · — · Ausschneiden · Kopieren · Duplizieren · — · Löschen
**Kontextmenü freie Fläche:** Neue Textkarte · Neuer Link … · Bild hinzufügen … · Einsetzen · — · Alles auswählen · Alles zeigen

## 4. Menüleiste

| Menü | Befehle (Kürzel) |
|---|---|
| Pinnwerk | Über Pinnwerk · Pinnwerk ausblenden ⌘H · Pinnwerk beenden ⌘Q (keine Einstellungen in Version 1) |
| Ablage | Neues Board ⌘N · Board umbenennen · Board löschen … ⌘⌫ · — · Sicherung exportieren … ⇧⌘E · Sicherung importieren … ⇧⌘I · — · Fenster schließen ⌘W |
| Bearbeiten | „…“ widerrufen ⌘Z · „…“ wiederholen ⇧⌘Z · — · Ausschneiden ⌘X · Kopieren ⌘C · Einsetzen ⌘V · Duplizieren ⌘D · Löschen ⌫ · Alles auswählen ⌘A |
| Karte | Neue Textkarte ⇧⌘N · Neuer Link … ⇧⌘L · Bild hinzufügen … ⇧⌘B · — · Bearbeiten ↩ · Im Browser öffnen ⌘O |
| Darstellung | Vergrößern ⌘+ · Verkleinern ⌘− · Originalgröße ⌘0 · Alles zeigen ⌘9 · — · Seitenleiste ein-/ausblenden ⌃⌘S · Vollbild ⌃⌘F |
| Fenster / Hilfe | Systemstandard |

Hinweis: Im deutschen macOS heißt ⌘V „Einsetzen“. Deshalb gibt es kein Menü
„Einfügen“, und neue Karten stehen im Menü „Karte“.

## 5. Oberflächen (in welcher Form etwas erscheint)

| Funktion | Oberfläche | Grund (Regel aus bama:ux-design) |
|---|---|---|
| Board umbenennen, Text bearbeiten, Titel bearbeiten | direkt an Ort und Stelle | ändert einen Wert, der schon zu sehen ist |
| Neuer Link … / Adresse bearbeiten … | Sheet „Neuer Link“ / „Link bearbeiten“ | kurze Aufgabe, die abgeschlossen oder abgebrochen wird |
| Zoomstufe | Menü in der Symbolleiste | wenige Befehle an einem Bedienelement |
| Board löschen | Bestätigungsdialog | selten, zerstört Daten, nicht widerrufbar |
| Sicherung importieren | ein einziges Sheet mit Wahl „Hinzufügen / Ersetzen“ | kurze Aufgabe. Es gibt nur ein modales Fenster, also keinen zusätzlichen Dialog |
| Bestätigung „Sicherung gespeichert“, „Kein Bild“ | Hinweis unten auf der Fläche | Information ohne nötige Aktion, deshalb keine Warnmeldung |

## 6. Zustände

| Ansicht | Leer | Fehler | Zu viel |
|---|---|---|---|
| Fenster ohne Boards | „Noch keine Boards“ · „Ein Board ist eine freie Fläche für Notizen, Bilder und Links.“ · Knopf „Neues Board“ | – | – |
| Leeres Board | in der Mitte: „Doppelklicke, um eine Textkarte anzulegen, oder ziehe Bilder und Links hierher.“ · Knopf „Neue Textkarte“ | – | – |
| Seitenleiste | – | – | lange Namen werden mit „…“ gekürzt, der volle Name steht im Hilfetext |
| Bildkarte | – | Platzhalter mit Symbol und „Bild fehlt“ | verkleinerte Vorschaubilder |
| Ablegen auf der Fläche | – | Hinweis „Diese Datei ist kein unterstütztes Bild.“ | mehrere Dateien ergeben versetzte Karten |
| Link-Sheet | – | unter dem Feld: „Gib eine Adresse mit http://, https:// oder mailto: ein.“ | – |
| Import | – | „Diese Datei ist keine Pinnwerk-Sicherung oder sie ist beschädigt. Es wurde nichts verändert.“ | Fortschritt „Bilder werden importiert … 12 von 40“, Knopf „Abbrechen“ bis zum Schreiben |
| 500 Karten | – | – | flüssig (S-014). Außerhalb des Ausschnitts wird nichts gezeichnet. |

## 7. Bewegung und Barrierefreiheit
- Zoom per Menü oder Tastatur animiert in 0,2 Sekunden. Mit „Bewegung reduzieren“ springt er sofort, Pinch folgt immer direkt.
- Die Tab-Reihenfolge ist Seitenleiste → Fläche. Auf der Fläche wählt Tab die erste Karte in Leserichtung (oben links nach unten rechts), danach führen die ⌥-Pfeiltasten weiter.
- VoiceOver: Die Fläche heißt „Board Reiseideen, 23 Karten“. Jede Karte ist ein eigenes Element mit den Aktionen Bearbeiten, Löschen und (bei Links) Im Browser öffnen. Eine bewegte Karte meldet ihre Position nicht dauernd, nur am Ende „Bewegt“.
- Erhöhter Kontrast: Kartenränder werden kräftiger, das Punktraster dunkler.
- Mindestschriftgröße 11 pt. Kartentext 13 pt bei 100 %, er wird mit der Fläche gezoomt.

## 8. Abweichungen im Stand nach Phase 8

- **⌘⌫ und ↩ sind keine Menükürzel.** Ein Menükürzel greift auch, während man in
  einem Textfeld tippt. Darum löscht ⌘⌫ ein Board nur, wenn die Seitenleiste den
  Fokus hat, und ↩ beginnt das Bearbeiten nur auf der Fläche. Im Menü stehen
  „Board löschen …“ und „Bearbeiten“ ohne Kürzel.
- **Seit Phase 6 da:** „Neuer Link …“ (⇧⌘L), „Bild hinzufügen …“ (⇧⌘B),
  „Im Browser öffnen“ (⌘O), „Einsetzen“ (⌘V) im Menü, in der Symbolleiste und im Kontextmenü.
- **Linkkarte ohne eigenen Titel:** Die erste Zeile zeigt die Domain, die zweite die
  Adresse ohne „https://www.“ (statt zweimal die Domain). Bei mailto steht „E-Mail“ darunter.
- **Adresse ohne http:** „www.beispiel.de“ im Sheet wird zu https://www.beispiel.de.
  Beim Einsetzen und Ziehen zählen nur vollständige Adressen, damit Text wie „z.B.“ kein Link wird.
- **⌘-Klick auf eine Linkkarte öffnet den Link** (S-020). Ab Phase 7 fügt ⌘-Klick sonst
  Karten zur Auswahl hinzu; eine Linkkarte kommt dann mit ⇧-Klick dazu.
- **Bildkarten behalten beim Ändern der Größe ihr Seitenverhältnis.**
- **Bilder gelöschter Karten** kommen beim nächsten Start in den Papierkorb des Macs
  (zurückholbar), nicht sofort. So kann ⌘Z in Phase 7 sie zurückbringen.
- **Menü „Karte“ steht zwischen „Darstellung“ und „Fenster“**, nicht vor „Darstellung“.
  SwiftUI ordnet eigene Menüs so ein.
- **Auswahl ohne Fokus ist grau.** Hat die Fläche den Tastaturfokus, sind Rahmen und Griff
  der ausgewählten Karten in Akzentfarbe, sonst grau (wie ausgewählte Zeilen in Listen).
- **Widerrufen gilt bis zum Beenden.** Nach einem Neustart ist die Liste der Schritte leer.
- **Fortschritt beim Sichern** erscheint als Kapsel unten auf der Fläche, an derselben Stelle
  wie die Hinweise, nicht in der Symbolleiste.
- **Fehler beim Öffnen einer Sicherung** erscheinen als Hinweis unten auf der Fläche, weil das
  Sheet erst nach erfolgreicher Prüfung aufgeht.
- **Bilder, die in einer Sicherung fehlen**, nennt das Sheet in einer eigenen Zeile.
- **Nach dem Import ist nichts mehr zu widerrufen.** Bei „Ersetzen“ schützt die automatische Sicherung.

## 9. Layout und Ordnen (Stand nach Phase 9)

Layout nah an gewohnten Board-Apps, mit eigenen Symbolen und Wörtern (Entscheidung vom 29.11.2026):

- **Werkzeugleiste links an der Fläche:** Text · Board, Spalte · Link, Bild. Klicken legt die Karte
  in die Mitte, Ziehen dorthin, wo man loslässt. Die drei Knöpfe zum Anlegen in der Symbolleiste
  sind dafür weggefallen; die Befehle stehen weiter im Menü „Karte“.
- **Pfadleiste oben links**, nur in Unterboards. ⌘↑ geht eine Ebene höher, ⌘↓ öffnet das
  ausgewählte Board. Der Name des Boards steht weiter als Fenstertitel.
- **Fach „Unsortiert“** schwebt oben rechts; Knopf in der Symbolleiste („Unsortiert 3“) und ⇧⌘U.
- **Seitenleiste als Baum:** Unterboards klappen unter ihrem Board auf; das gezeigte Board ist immer
  sichtbar. Unterboards lassen sich dort umbenennen, gelöscht werden sie über ihre Karte.
- **Kontextmenü der freien Fläche:** „Neu“ mit allen Werkzeugen an der Klickstelle.
- **Kontextmenü einer Karte:** dazu „Anordnen“, „Position fixieren“, „In „Unsortiert“ legen“, „In Board legen“.

Abweichungen und Regeln:

- **Kopien einer Board-Karte werden Verknüpfungen.** Ein Unterboard gehört genau einer Board-Karte.
- **Gelöschte Unterboards** bleiben bis zum Beenden für ⌘Z erhalten und werden beim nächsten
  Start samt Inhalt entfernt. Darum fragt Pinnwerk vor dem Löschen einer Board-Karte mit Inhalt.
- **Karten aufs Board in der Seitenleiste ziehen geht nicht**; stattdessen „In Board legen“.
- **⌥⌘↑/↓** ordnen die Auswahl nach vorne/hinten; ohne Auswahl verschieben sie wie bisher die Fläche.
- **Kein Papierkorb in der Werkzeugleiste**; er kommt mit Phase 14.

## 10. Kreativ (Stand nach Phase 10a)

- **Farben**: sechs eigene, sanfte Töne (Sand, Salbei, Himmel, Koralle, Lavendel, Rosé). Jede
  Farbe hat eine Fläche, eine Schrift aus derselben Familie und eine kräftige Strichfarbe für
  Pfeile und Symbole. Im Dunkelmodus sind die Flächen gedämpft, damit nichts grell leuchtet.
  Farbe trägt nie allein Bedeutung: VoiceOver nennt sie („Notizzettel Sand“), Menüs nennen sie beim Namen.
- **Fläche**: leicht warm getönt statt Fensterweiß, damit weiße Karten und farbige Zettel sich abheben.
- **Werkzeugleiste**: Text · Notiz | Pfeil | Board · Spalte | Link · Bild. Jedes Werkzeug hat einen
  eigenen Farbton, „Text“ bleibt neutral, „Notiz“ zeigt die Farbe des nächsten Zettels.
  „Pfeil“ ist ein Werkzeug mit Zustand: hinterlegt, Fadenkreuz, Hinweis unten; Esc beendet es.
- **Pfeile** liegen unter den Karten und verdecken nie Text. Ein ausgewählter Pfeil behält seine
  Farbe und bekommt einen Saum in der Akzentfarbe.
- **Boards** haben Farbe und Symbol; ohne eigene Wahl eine feste automatische Farbe.
- Noch nicht: Pfeile mit Beschriftung, gebogene Pfeile, freie Pfeilenden.

### Stifte (Stand nach Phase 10b)

- **Werkzeug „Stift“** in der Werkzeugleiste zwischen „Pfeil“ und „Board“, mit Zustand wie „Pfeil“.
  Die beiden schließen sich aus. Das Symbol trägt die Farbe des gewählten Stifts.
- **Stiftleiste** unten mittig, aus Glas: drei Stifte, Radierer, Trennstrich, „Ohne Farbe“ und sechs
  Farben, Trennstrich, „Fertig“. Hinweise rücken darüber. Sie ist nur da, solange man zeichnet.
- **Zeichnen** geht überall, auch über Karten; im Zeichenmodus wählt und verschiebt ein Klick nichts.
  Rechtsklick hat dort kein Menü.
- **Striche** haben keine Kartenfläche und keinen Schatten. Ausgewählt zeigen sie einen dünnen Rahmen
  in der Akzentfarbe und den Griff. Getroffen werden sie nur auf ihrer Linie, damit sie Karten darunter
  nicht verdecken.
- **Leuchtstift** zu 40 % deckend, damit Text darunter lesbar bleibt.

### Vorschau und Audio (Stand nach Phase 10c)

- **Werkzeugleiste**: neues Werkzeug „Audio“ nach „Bild“ (Notenzeichen, Koralle).
- **Linkvorschau**: Bild oben über die ganze Breite, darunter Link-Symbol, Titel und Domain.
  Während des Ladens steht „Vorschau wird geladen …“ an Stelle der Domain. Kein Spinner.
- **Audio- und Spotify-Karte** (300 × 84): Cover links (64 pt, abgerundet), daneben Titel halbfett,
  Künstler, Zeit; rechts ein runder Knopf ▶︎/⏸ in der Akzentfarbe (bei farbigen Karten in deren Farbe);
  unten ein schmaler Fortschrittsbalken. Ohne Cover ein Notenzeichen, fehlt die Datei ein Warnsymbol.
  Größe ändern macht sie nur breiter oder schmaler.
- **Klicks**: Knopf spielt oder hält an, Balken springt, der Rest der Karte wählt aus und zieht wie
  bisher. Doppelklick und Return spielen statt zu bearbeiten; der Titel ändert sich über das Kontextmenü.

### Planen (Stand nach Phase 11)

- **Werkzeugleiste**: „Aufgaben“ (Häkchenliste, Salbei) nach „Notiz“, „Farbe“ (Palette, Lavendel) am Ende.
  Der Trennstrich steht jetzt nach „Aufgaben“.
- **Aufgabenliste** (240 breit, Höhe folgt den Aufgaben, je Zeile 28 pt): links ein Kreis, erledigt
  gefüllt in der Akzentfarbe (bei farbigen Listen in deren Farbe) mit weißem Häkchen und durchgestrichenem,
  grauem Text. Rechts die Fälligkeit klein und grau: „Heute 17:00“, „Morgen 09:00“, „Gestern“,
  „Fr., 4. Dez.“; überfällig rot mit Warnsymbol und rotem Kreis. Erledigte zeigen kein Datum.
- **Bearbeiten** einer Liste: Die Kreise bleiben stehen, der Text daneben ist eine Zeile pro Aufgabe,
  Return beginnt die nächste. Größe ändern macht sie nur breiter (mindestens 160).
- **Farbkarte** (180 × 180): Farbfläche oben, darunter Name halbfett und der Wert klein in festen Ziffern.
  Ohne Namen steht der Wert als Titel da. Doppelklick bearbeitet den Namen.
- **Informationsbereich** rechts (⌥⌘I, Knopf ganz rechts in der Symbolleiste, „Darstellung ▸
  Informationen einblenden“): ein Inspector im Stil der Einstellungen (gruppiertes Formular). Oben „Art“,
  dann je nach Karte „Aufgaben“ (Häkchen, „Fällig“ mit Datum und Uhrzeit, „Erinnern“, darunter
  „2 von 5 erledigt“) oder „Farbwert“ (Farbwähler, „Wert“, Format HEX/RGB/HSL, „Aufnehmen“, „Kopieren“),
  dann „Farbe“ (Punkte) und „Position fixieren“. Ohne Auswahl „Keine Karte ausgewählt“.
- **Fläche** endet an ihrem Rand: Karten scheinen nicht mehr unscharf unter Seitenleiste und
  Informationsbereich durch.
- **Mitteilung** zur Fälligkeit: Titel ist die Aufgabe, darunter „Board „…““. Klick öffnet das Board und
  wählt die Liste aus. Ohne Erlaubnis einmal der Hinweis „Mitteilungen für Pinnwerk sind aus. Erlaube sie
  in den Systemeinstellungen unter Mitteilungen.“
