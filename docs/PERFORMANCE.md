# Pinnwerk – Leistung (S-014)

Stand: Phase 8, 29.11.2026. Mac mit Apple Silicon, Bildschirm mit 60 Hz, macOS 27.3,
Release-Build.

## Ergebnis (500 Textkarten, Phase 5)

| Messung (500 Textkarten) | Wert | Ziel |
| --- | --- | --- |
| Board öffnen, vom Auswählen bis zur fertigen Fläche | 128 ms (frühere Läufe 87–113 ms) | unter 500 ms |
| davon nur Aufbau der Kartenebenen | Mittel 37 ms, max 38 ms | – |
| Verschieben bei 50 % | 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Verschieben bei 10 % (alle 500 sichtbar) | 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Zoomen zwischen 10 % und 200 % | 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Arbeit auf dem Hauptthread je Bild | Mittel 0,3–0,8 ms, max 12,7 ms | unter 16,7 ms |

## Mit Bildern (Phase 6, S-017)

Gleiches Board, aber jede fünfte Karte ist ein Foto: 100 eigene Bilddateien mit
1600 × 1200 Pixeln, wie aus dem Finder gezogen.

| Messung (400 Text- und 100 Bildkarten) | Wert | Ziel |
| --- | --- | --- |
| 100 Fotos in den Bilder-Ordner kopieren, samt Vorschaubild | 4,1 s (einmalig beim Hinzufügen) | – |
| Board öffnen | 175 ms, Aufbau der Kartenebenen 49 ms | unter 500 ms |
| Verschieben bei 50 % und 10 %, Zoomen 10–200 % | je 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Alle 100 Bilder bei 10 % sichtbar und geladen | nach 0,48 s | – |
| Arbeitsspeicher der App | 39 MB vor dem Öffnen, 198 MB mit allen Bildern bei 10 %, 183 MB bei 100 % | – |

Phase 7 (Auswahl, Widerrufen, Kopieren) noch einmal gemessen, gleiches Board: Import 3,7 s,
öffnen 117 ms, alle Bewegungen 60,0 Bilder/s ohne Bild über 33 ms, alle Bilder bei 10 % nach
0,47 s, Speicher 216–217 MB bei 10 % und 202–251 MB bei 100 % (zwei Läufe, die Werte
schwanken von Lauf zu Lauf).

Bilder werden im Hintergrund geladen, nur für Karten in Sichtweite und nur so groß,
wie sie auf dem Bildschirm erscheinen (128 bis 1024 Pixel aus dem Vorschaubild,
2048 aus dem Original bei starkem Zoom). Karten weit außerhalb geben ihr Bild frei.

## Sicherung (Phase 8, S-027, S-028)

| Messung (500 Karten, davon 100 Fotos 1600 × 1200, je etwa 2 MB) | Wert |
| --- | --- |
| Sicherung exportieren | 0,4 s, Datei 198 MB |
| Sicherung öffnen, Bilder kopieren, einlesen | 8,6 s (meist Vorschaubilder neu berechnen) |

Gemessen mit `PINNWERK_MESSUNG=1 swift test --scratch-path ~/Library/Developer/Pinnwerk/test-build --filter backupTiming`.
Die Fläche selbst ist in Phase 8 unverändert: 60 Bilder/s, öffnen 127 ms, Speicher 202–212 MB.

## Ordnen (Phase 9)

Neues Datenmodell (Schema 2), Board-Karten, Spalten und das Fach „Unsortiert“. Gleicher Messlauf
(`tools/bench.sh`, 500 Karten, davon 100 Bilder):

| Messung | Wert |
| --- | --- |
| Verschieben 50 % und 10 % (alle 500 sichtbar), Zoomen 10–200 % | je 60 Bilder/s, 0 Bilder über 33 ms |
| Hauptthread je Bild (Mittel) | 0,4–1,0 ms |
| Board öffnen | 147 ms (Flächenaufbau 41 ms) |
| Speicher bei 100 % | 91 MB |

Öffnen dauert etwa 20 ms länger als in Phase 8. Gemessen wurde zweimal. die Werte schwanken von Lauf zu Lauf.
Spalten ordnen ihre Karten nur nach einer Änderung neu, nicht beim Verschieben oder Zoomen.

## Kreativ (Phase 10a)

Schema 3, Farben, Pfeile. Der Messlauf hat jetzt zusätzlich 160 Pfeile und färbt jede dritte
Textkarte als Notizzettel (500 Karten, davon 100 Bilder):

| Messung | Wert |
| --- | --- |
| Verschieben 50 % und 10 % (alle 500 sichtbar), Zoomen 10–200 % | je 60 Bilder/s, 0 Bilder über 33 ms |
| Hauptthread je Bild (Mittel) | 0,6–1,0 ms |
| Board öffnen | 179–210 ms (Flächenaufbau 55 ms) |
| Speicher bei 100 % | 89–95 MB |

Pfeile sind eigene Ebenen in der Welt-Ebene und bewegen sich beim Verschieben und Zoomen mit,
ohne neu berechnet zu werden. Neu berechnet werden nur die Pfeile an einer Karte, die man gerade
zieht. Öffnen dauert mit den Pfeilen etwa 30 ms länger. Gemessen wurde zweimal.

## Stifte (Phase 10b)

Schema 4, Striche. Der Messlauf hat zusätzlich 100 Striche mit je 80 Punkten (alle drei Stifte),
neben 500 Karten (100 Bilder) und 160 Pfeilen:

| Messung | Wert |
| --- | --- |
| Verschieben 50 % und 10 % (alle sichtbar), Zoomen 10–200 % | je 60 Bilder/s, 0 Bilder über 33 ms |
| Hauptthread je Bild (Mittel) | 0,7–1,3 ms |
| Board öffnen | 227 ms (Flächenaufbau 87 ms) |
| Speicher bei 100 % | 96 MB |

Ein Strich ist eine CAShapeLayer in seiner Karte. Verschieben und Zoomen rechnen ihn nicht neu.
Sein Pfad wird nur beim Laden und bei Größenänderung gebaut; das macht das Öffnen etwa 30 ms
langsamer. Während man zeichnet, wird nur die Vorschau neu gebaut. Gemessen wurde einmal.

## Vorschau und Audio (Phase 10c)

Schema 5. Im Messlauf sind von den 500 Karten 25 Linkkarten mit Vorschaubild und 25 Audiokarten
mit Cover; dazu 160 Pfeile und 100 Striche:

| Messung | Wert |
| --- | --- |
| Verschieben 50 % und 10 % (alle sichtbar), Zoomen 10–200 % | je 60 Bilder/s, 0 Bilder über 33 ms |
| Hauptthread je Bild (Mittel) | 0,8–1,3 ms |
| Board öffnen | 230 ms (Flächenaufbau 91 ms) |
| Speicher bei 100 % | 170 MB (vorher 96 MB: die 50 Vorschaubilder und Cover sind die 1600 × 1200-Testbilder) |

Vorschaubild und Cover laden wie Bildkarten nur in Sichtweite und nur so groß, wie sie gerade zu
sehen sind. Eine spielende Karte zeichnet sich fünfmal pro Sekunde neu (Spotify einmal pro
Sekunde), nur diese eine. Gemessen wurde zweimal: Im ersten Lauf hing beim Verschieben ein Bild
1,2 s, der Hauptthread der App brauchte dabei höchstens 17 ms (also ein Hänger außerhalb der
App); der zweite Lauf hatte überall 60 Bilder/s.

## Planen (Phase 11)

Schema 6. Von den 500 Karten sind jetzt außerdem 25 Aufgabenlisten mit je fünf Aufgaben (eine
überfällig) und 25 Farbkarten; dazu wie bisher 160 Pfeile und 100 Striche:

| Messung | Wert |
| --- | --- |
| Verschieben 50 % und 10 % (alle sichtbar), Zoomen 10–200 % | je 60 Bilder/s, 0 Bilder über 33 ms |
| Hauptthread je Bild (Mittel) | 0,2–0,9 ms |
| Board öffnen | 200 ms (Flächenaufbau 85 ms) |
| Speicher bei 100 % | 189 MB (nach dem Laden aller 50 Bilder bei 10 %: 225 MB) |

Aufgabenliste und Farbkarte zeichnen wie Textkarten einmal in ihre Ebene und nur in Sichtweite.
Erinnerungen werden nach dem Speichern abgeglichen, nicht beim Zeichnen. Gemessen wurde einmal.

## So wird gemessen

```bash
tools/bench.sh
```

- Legt in einer frischen Testdatenbank unter `/tmp` ein Board mit 500 Karten an
  (25 Spalten, Texte von kurz bis drei Zeilen, auch Emoji). Die echten Daten
  bleiben unberührt; ohne `APP_STORE` in `/tmp` verweigert die App den Messlauf.
- Jedes Bild wird vom Bildschirmtakt (`CADisplayLink`) ausgelöst. Gemessen werden
  der Abstand zwischen zwei Bildern und die Zeit, die die App je Bild braucht.
- Je Messung 4 Sekunden, Verschieben im Kreis, Zoomen auf und ab um die Fenstermitte.

## Was die Fläche schnell macht

- Karten sind Core-Animation-Ebenen (eine Art Folie, die die Grafikkarte bewegt).
  Beim Verschieben und Zoomen ändert sich nur eine einzige Verschiebung der
  ganzen Welt; keine Karte wird neu gezeichnet.
- Das Punktraster wird nicht gezeichnet: Ein Punkt wird von der Grafikkarte vervielfältigt.
- Text wird nur für Karten gezeichnet, die im Bild oder bis eine Bildschirmbreite
  daneben liegen („Culling“). Erst wenn die Bewegung zur Ruhe kommt, wird Text in
  der neuen Zoomstufe scharf nachgezeichnet.
- Die Bedienungshilfen (VoiceOver) bauen ihre Kartenliste erst, wenn sie gefragt wird.

## Grenzen der Messung (offen gesagt)

- Der Bildschirmtakt misst, ob die App jedes Bild rechtzeitig liefert. Die Zeit,
  die macOS danach zum Zusammensetzen auf der Grafikkarte braucht, sieht er nicht.
  Im Bildschirmfoto bei 33 % war nichts Auffälliges zu sehen.
- Verschoben und gezoomt wird vom Programm, nicht mit einem echten Trackpad.
  Das echte Gefühl bitte von Hand prüfen.
- Gemessen auf einem 60-Hz-Bildschirm. Auf 120 Hz (ProMotion) ist nicht gemessen.
- Die Testfotos sind einfache, erzeugte Bilder. Echte Fotos (z. B. 48 Megapixel vom iPhone)
  brauchen beim Hinzufügen länger; beim Anzeigen zählt nur das Vorschaubild.
