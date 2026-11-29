# Pinnwerk – Leistung (S-014)

Stand: Phase 5, 29.11.2026. Mac mit Apple Silicon, Bildschirm mit 60 Hz, macOS 27.3,
Release-Build.

## Ergebnis

| Messung (500 Textkarten) | Wert | Ziel |
| --- | --- | --- |
| Board öffnen, vom Auswählen bis zur fertigen Fläche | 128 ms (frühere Läufe 87–113 ms) | unter 500 ms |
| davon nur Aufbau der Kartenebenen | Mittel 37 ms, max 38 ms | – |
| Verschieben bei 50 % | 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Verschieben bei 10 % (alle 500 sichtbar) | 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Zoomen zwischen 10 % und 200 % | 60,0 Bilder/s, längstes Bild 16,8 ms, 0 über 33 ms | ≥ 60, keins über 33 ms |
| Arbeit auf dem Hauptthread je Bild | Mittel 0,3–0,8 ms, max 12,7 ms | unter 16,7 ms |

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
- Nur Textkarten. Bildkarten kommen in Phase 6 und werden dann neu gemessen.
