# Pinnwerk – Aufgaben (User Stories)

Quelle: `docs/BRIEF.md`. Es gibt keine Referenz-App. Unter `Screens:` stehen
deshalb die Snapshot-Seiten, die Pinnwerk selbst erzeugt (immer in Hell und Dunkel).

Prüfarten: `[unit]` Unit-Test mit eigener Testdatenbank im Arbeitsspeicher ·
`[snap]` Bildschirmfoto-Seite · `[self]` Selbsttest der App über die Bedienoberfläche ·
`[manual]` Daniel probiert es selbst aus.

Die `UX:`-Blöcke stammen aus Phase 3 (bama:ux-design). Gesamtbild in `docs/UX.md`, Begriffe in `docs/GLOSSARY.md`.

---

## M1 Fläche und Textkarten (Phase 4–5)

### S-001 Board anlegen
Als Nutzer lege ich mit ⌘N oder dem Plus-Knopf in der Seitenleiste ein neues Board an.
Screens: sidebar, board-leer
Acceptance:
- [self] Das neue Board heißt „Neues Board“, steht ausgewählt in der Seitenleiste, und der Name ist sofort zum Umbenennen markiert.
- [unit] Mehrere neue Boards heißen „Neues Board“, „Neues Board 2“, „Neues Board 3“ und so weiter.
- [snap] Ein leeres Board zeigt einen kurzen Hinweis, wie man die erste Karte anlegt.
UX:
- Flow: ⌘N, [+] unten in der Seitenleiste, Ablage > Neues Board, Leerzustand „Neues Board“ → Board erscheint ausgewählt, Name markiert → ↩ übernimmt, Esc behält „Neues Board“ → leere Fläche mit Hinweis
- Surface: direkt in der Seitenleiste (ändert einen Wert, der zu sehen ist)
- States: ohne Boards „Noch keine Boards“ mit Knopf „Neues Board“; leeres Board mit Hinweis und Knopf „Neue Textkarte“
- Words: „Neues Board“, Hilfetext [+] „Ein neues Board anlegen (⌘N)“, „„Neues Board“ widerrufen“
- Access: VoiceOver „Neues Board, Taste“; danach liegt der Fokus im Namensfeld
Status: done

### S-002 Board umbenennen
Als Nutzer benenne ich ein Board per Doppelklick, ↩ oder Kontextmenü „Umbenennen“ um.
Screens: sidebar
Depends: S-001
Acceptance:
- [self] ↩ übernimmt den Namen, Esc bricht ab und stellt den alten Namen wieder her.
- [unit] Ein leerer Name oder ein Name nur aus Leerzeichen wird abgelehnt, das Board behält dann den alten Namen.
UX:
- Flow: Doppelklick auf den Namen, ↩ bei ausgewähltem Board, Kontextmenü „Umbenennen“, Ablage > Board umbenennen → Name markiert → ↩ übernimmt, Esc bricht ab → ⌘Z widerruft
- Surface: direkt in der Seitenleiste (ändert einen Wert, der zu sehen ist)
- States: leerer Name → der alte Name bleibt, ohne Fehlermeldung; lange Namen werden gekürzt, der volle Name steht im Hilfetext
- Words: „Umbenennen“, „„Umbenennen“ widerrufen“
- Access: VoiceOver liest „Boardname, Textfeld“
Status: done

### S-003 Board löschen mit Rückfrage
Als Nutzer lösche ich ein Board per ⌘⌫ oder Kontextmenü und bestätige das in einem Dialog.
Screens: loeschen-dialog
Depends: S-001
Acceptance:
- [snap] Der Dialog nennt den Boardnamen und die Zahl der Karten. „Abbrechen“ ist die Standardtaste.
- [unit] Mit dem Board werden auch seine Karten und die dazugehörigen Bilddateien gelöscht. Bilder anderer Boards bleiben erhalten.
- [self] Danach wird das Board darüber ausgewählt, oder ein leerer Zustand erscheint, wenn es kein Board mehr gibt.
UX:
- Flow: ⌘⌫, Kontextmenü „Board löschen …“, Ablage > Board löschen … → Bestätigungsdialog → „Löschen“ entfernt das Board, Esc oder „Abbrechen“ bricht ab → das Board darüber ist ausgewählt
- Surface: Bestätigungsdialog (selten, zerstört Daten, nicht widerrufbar)
- States: Board ohne Karten: Text ohne Kartenzahl
- Words: Titel „„Reiseideen“ löschen?“, Text „Das Board und seine 23 Karten werden endgültig gelöscht. Das kann nicht widerrufen werden.“, Knöpfe „Löschen“ (rot) und „Abbrechen“ (Standard)
- Access: ↩ und Esc wählen beide „Abbrechen“; „Löschen“ nur per Klick oder ⌘⌫ im Dialog
Status: done

### S-004 Board-Reihenfolge ändern
Als Nutzer ziehe ich Boards in der Seitenleiste an eine neue Position.
Screens: sidebar
Depends: S-001
Acceptance:
- [unit] Die Reihenfolge (sortIndex) bleibt nach einem Neustart erhalten.
UX:
- Flow: Board in der Seitenleiste ziehen → Einfügelinie zeigt das Ziel → Loslassen → ⌘Z widerruft
- Surface: direkt in der Seitenleiste
- Words: „„Reihenfolge ändern“ widerrufen“
- Access: VoiceOver-Aktionen „Nach oben“ und „Nach unten“ am Board
Status: done

### S-005 Fläche verschieben
Als Nutzer verschiebe ich die Fläche mit zwei Fingern auf dem Trackpad, mit dem Mausrad oder mit gedrückter Leertaste und Ziehen.
Screens: board-karten
Depends: S-001
Acceptance:
- [manual] Das Verschieben folgt den Fingern ohne Verzögerung. Die Fläche hat keinen Rand.
- [snap] Das Punktraster bewegt sich mit der Fläche.
UX:
- Flow: zwei Finger, Mausrad (⇧ für waagerecht), Leertaste halten und ziehen → die Fläche folgt sofort → der Ausschnitt wird gespeichert (S-007)
- Surface: Fläche
- States: Zeiger wird beim Halten der Leertaste zur offenen Hand, beim Ziehen zur geschlossenen
- Access: ohne Maus ⌥⌘-Pfeiltasten verschieben um eine halbe Fensterbreite
Status: done

### S-006 Fläche zoomen
Als Nutzer zoome ich mit Zwei-Finger-Pinch, mit ⌘+ / ⌘− oder mit ⌘0 (zurück auf 100 %).
Screens: board-karten, board-zoom-25
Depends: S-005
Acceptance:
- [unit] Der Zoom bleibt zwischen 10 % und 400 %.
- [manual] Beim Pinch bleibt der Punkt unter dem Mauszeiger stehen.
- [snap] Die aktuelle Zoomstufe steht in der Symbolleiste.
UX:
- Flow: Pinch, ⌘-Mausrad, ⌘+ / ⌘− / ⌘0 / ⌘9, Zoommenü in der Symbolleiste → Zoom um den Zeiger (Tastatur: um die Mitte)
- Surface: Menü in der Symbolleiste (wenige Befehle an einem Bedienelement)
- States: an den Grenzen 10 % / 400 % ist der passende Befehl ausgegraut
- Words: „100 %“, „Vergrößern“, „Verkleinern“, „Originalgröße“, „Alles zeigen“; Hilfetext „Zoomstufe ändern“
- Access: VoiceOver „Zoomstufe, 100 Prozent“; „Bewegung reduzieren“ schaltet die Zoom-Animation ab
Status: done

### S-007 Ausschnitt wird je Board gespeichert
Als Nutzer finde ich jedes Board nach einem Wechsel oder Neustart genau so vor, wie ich es verlassen habe.
Depends: S-005, S-006
Acceptance:
- [unit] viewportX, viewportY und zoom werden gespeichert und wieder geladen.
- [self] Board A wechseln zu B und zurück: Der Ausschnitt von A ist unverändert.
UX:
- Flow: nichts zu tun: Board wechseln oder App beenden → Ausschnitt bleibt
- Surface: keine eigene
- States: ein neues Board startet bei 100 % mit dem Punkt (0, 0) in der Mitte
Status: done

### S-008 Textkarte anlegen
Als Nutzer lege ich mit Doppelklick auf eine freie Stelle oder mit ⇧⌘N (in der Mitte des sichtbaren Bereichs) eine Textkarte an.
Screens: board-karten
Depends: S-001
Acceptance:
- [self] Die Karte erscheint an der Klickstelle, und ich kann sofort tippen.
- [unit] Eine neue Karte liegt über allen anderen (höchster zIndex).
- [unit] Eine Karte, die beim Verlassen leer ist, wird wieder entfernt.
UX:
- Flow: Doppelklick auf freie Fläche, ⇧⌘N, Symbolleiste [≡+], Kontextmenü Fläche, Knopf im Leerzustand → Karte im Modus Bearbeiten mit Cursor → Esc oder Klick daneben beendet → ⌘Z widerruft
- Surface: direkt auf der Fläche
- States: eine leere Karte verschwindet beim Verlassen, ohne Spur im Widerrufen-Menü
- Words: „Neue Textkarte“, Hilfetext „Eine Textkarte anlegen (⇧⌘N)“, „„Neue Textkarte“ widerrufen“
- Access: VoiceOver „Textkarte, leer, wird bearbeitet“
Status: done

### S-009 Textkarte bearbeiten
Als Nutzer bearbeite ich den Text einer Karte per Doppelklick oder ↩.
Screens: karte-bearbeiten
Depends: S-008
Acceptance:
- [self] Esc oder ein Klick daneben beendet die Bearbeitung, der Text bleibt erhalten.
- [unit] Mehrzeiliger Text und Emojis bleiben unverändert gespeichert.
- [snap] Eine Karte im Bearbeitungsmodus ist klar von einer nur ausgewählten Karte zu unterscheiden.
UX:
- Flow: Doppelklick auf die Karte, ↩ bei ausgewählter Karte, Kontextmenü „Bearbeiten“ → Cursor am Textende → Esc oder Klick daneben beendet → ⌘Z widerruft den ganzen Bearbeitungsschritt
- Surface: direkt auf der Karte
- States: langer Text wird beim Anzeigen unten ausgeblendet, beim Bearbeiten scrollt er
- Words: „Bearbeiten“, „„Text bearbeiten“ widerrufen“
- Access: Im Modus Bearbeiten gelten die normalen Textkürzel (⌘A wählt nur den Text aus)
Status: done

### S-010 Karte bewegen
Als Nutzer ziehe ich eine Karte mit der Maus an eine neue Position oder bewege sie mit den Pfeiltasten (mit ⇧ in 10er-Schritten).
Depends: S-008
Acceptance:
- [unit] Die neue Position wird in Flächenkoordinaten gespeichert und hängt nicht vom Zoom ab.
- [manual] Beim Ziehen klebt die Karte am Mauszeiger, auch bei 25 % und bei 400 %.
- [unit] Eine gezogene Karte kommt nach vorne.
UX:
- Flow: Karte ziehen, Pfeiltasten (⇧ = 10 pt) → Karte kommt nach vorne → ⌘Z widerruft
- Surface: Fläche
- States: Zeiger beim Ziehen als Hand; leichte Hebung (Schatten) während des Ziehens
- Words: „„Bewegen“ widerrufen“
- Access: VoiceOver meldet am Ende „Bewegt“
Status: done

### S-011 Kartengröße ändern
Als Nutzer ändere ich die Größe einer Karte über einen Griff in der unteren rechten Ecke.
Screens: karte-ausgewaehlt
Depends: S-008
Acceptance:
- [unit] Eine Karte ist mindestens 80 × 40 Punkte groß.
- [snap] Der Griff erscheint nur an ausgewählten Karten.
UX:
- Flow: Griff unten rechts ziehen → Größe folgt; Textkarten passen den Umbruch live an → ⌘Z widerruft
- Surface: direkt an der Karte
- States: ab der Mindestgröße bleibt die Karte stehen, ohne zu springen
- Words: „„Größe ändern“ widerrufen“; Hilfetext am Griff „Größe ändern“
- Access: ⌥⇧-Pfeiltasten ändern die Größe ohne Maus
Status: done

### S-012 Karte löschen
Als Nutzer lösche ich ausgewählte Karten mit ⌫ oder über das Kontextmenü „Löschen“.
Depends: S-008
Acceptance:
- [unit] Die Karte ist danach aus der Datenbank verschwunden.
- [self] ⌘Z bringt sie zurück (siehe S-022).
UX:
- Flow: ⌫, Bearbeiten > Löschen, Kontextmenü „Löschen“ → Karten verschwinden sofort → ⌘Z holt sie zurück
- Surface: keine Rückfrage, weil man es widerrufen kann
- Words: „Löschen“, „„Löschen“ widerrufen“
- Access: VoiceOver-Aktion „Löschen“ an jeder Karte
Status: done

### S-013 Automatisch speichern
Als Nutzer speichere ich nie von Hand, alles bleibt erhalten.
Depends: S-008
Acceptance:
- [unit] Änderungen werden spätestens 1 Sekunde nach der letzten Eingabe gespeichert, außerdem beim Beenden und beim Wechsel in eine andere App.
- [self] Text tippen, App sofort mit ⌘Q beenden, neu starten: Der Text ist vollständig da.
- [unit] Das Datenmodell läuft über `VersionedSchema` und einen `SchemaMigrationPlan` (V1). Ein Test öffnet eine V1-Datenbank und prüft, dass alles erhalten bleibt.
UX:
- Flow: keiner, Pinnwerk speichert von selbst
- Surface: keine. Es gibt weder einen Speichern-Befehl noch einen Punkt für „ungesichert“.
- States: falls das Speichern fehlschlägt, Hinweis „Änderungen konnten nicht gesichert werden. Pinnwerk versucht es erneut.“ und eine Warnmeldung beim Beenden
Status: done

### S-014 500 Karten bleiben flüssig
Als Nutzer arbeite ich auch auf einem vollen Board ohne Ruckeln.
Screens: board-500
Depends: S-005, S-006, S-010
Acceptance:
- [self] Ein Messlauf mit 500 Karten ergibt beim Verschieben und Zoomen im Mittel mindestens 60 Bilder pro Sekunde. Kein einzelnes Bild braucht länger als 33 ms. Die Werte stehen in `docs/PERFORMANCE.md`.
- [self] Ein Board mit 500 Karten öffnet sich in unter 0,5 Sekunden.
- [unit] Die Testdaten für die Messung entstehen nur in einer Testdatenbank, nie in den echten Daten.
UX:
- Surface: keine eigene; die Messung läuft als Selbsttest
- States: Text und Bilder bleiben bei 10 % lesbar oder als ruhige Fläche; es gibt kein Aufblitzen beim Laden
Status: done

---

## M2 Bilder und Links (Phase 6)

### S-015 Bild per Drag-and-drop
Als Nutzer ziehe ich ein Bild (PNG, JPEG, HEIC, GIF, TIFF, WebP) aus dem Finder oder einer anderen App auf die Fläche oder wähle es über „Karte > Bild hinzufügen …“.
Screens: board-bilder
Depends: S-008
Acceptance:
- [unit] Die Bilddatei wird in den App-Ordner `Images/` kopiert. Das Löschen des Originals hat keine Auswirkung.
- [self] Die Karte erscheint an der Ablagestelle im Seitenverhältnis des Bildes und höchstens 400 Punkte breit.
- [unit] Mehrere Bilder auf einmal ergeben mehrere Karten, leicht versetzt.
- [unit] Dateien, die keine Bilder sind, werden abgelehnt, und es entsteht keine leere Karte.
UX:
- Flow: Bilder auf die Fläche ziehen (die Fläche zeigt beim Darüberziehen einen Rahmen), Karte > Bild hinzufügen … (⇧⌘B), Symbolleiste [🖼+] → Karte an der Ablagestelle bzw. in der Mitte → ⌘Z widerruft
- Surface: direkt auf der Fläche; die Dateiauswahl ist die des Systems
- States: keine unterstützte Datei → Hinweis „Diese Datei ist kein unterstütztes Bild.“; bei vielen großen Bildern zeigen die Karten kurz einen Platzhalter
- Words: „Bild hinzufügen …“, Hilfetext „Ein Bild auf das Board holen (⇧⌘B)“, „„Bild hinzufügen“ widerrufen“
- Access: VoiceOver „Bildkarte, Dateiname“
Status: done

### S-016 Bild einsetzen
Als Nutzer setze ich ein Bild aus der Zwischenablage mit ⌘V ein.
Depends: S-015
Acceptance:
- [self] Das Bild erscheint in der Mitte des sichtbaren Bereichs, als Kopie im App-Ordner.
UX:
- Flow: ⌘V, Bearbeiten > Einsetzen, Kontextmenü Fläche „Einsetzen“ → Bild in der Mitte des Ausschnitts → ⌘Z widerruft
- Surface: direkt auf der Fläche
- Words: „„Einsetzen“ widerrufen“
Status: done

### S-017 Bildkarte anzeigen
Als Nutzer sehe ich Bilder auch bei vielen Karten scharf und ohne Verzögerung.
Depends: S-015, S-014
Acceptance:
- [unit] Für die Anzeige werden verkleinerte Vorschaubilder genutzt, nicht die vollen Originale.
- [snap] Fehlt eine Bilddatei, erscheint ein Platzhalter mit dem Hinweis „Bild fehlt“ statt eines Absturzes.
UX:
- States: fehlende Datei → Platzhalter mit Bildsymbol und „Bild fehlt“; Kontextmenü „Im Finder zeigen“ ist dann ausgegraut
- Access: VoiceOver „Bildkarte, Bild fehlt“
Status: done

### S-018 Linkkarte anlegen
Als Nutzer lege ich eine Linkkarte an: per Drag-and-drop einer URL, per ⌘V mit einer URL in der Zwischenablage oder über das Menü „Karte > Neuer Link …“ (⇧⌘L).
Screens: board-links, link-dialog
Depends: S-008
Acceptance:
- [unit] Nur http-, https- und mailto-Adressen werden angenommen.
- [unit] Die App macht dabei keinen einzigen Netzwerkabruf. Ein Test prüft das, und die App-Sandbox hat keine Netzwerk-Berechtigung.
  Stand Phase 6: Der Test prüft den ganzen Quellcode auf Netzwerk-Funktionen. Die App-Sandbox ist noch nicht eingeschaltet, weil sie den Speicherort der Daten verschiebt. Entscheidung Phase 8: Die Sandbox bleibt aus. Eingeschaltet würde sie die Datenbank in einen anderen Ordner verlegen (Risiko für vorhandene Daten), und ohne Apple-Entwicklerkonto bringt sie wenig. Dass Pinnwerk nichts aus dem Netz lädt, sichert der Quelltext-Test ab.
- [snap] Die Karte zeigt Titel, Domain und ein Link-Symbol. Ohne eigenen Titel steht die Domain da.
UX:
- Flow: Adresse aus dem Browser ziehen, ⌘V mit einer Adresse in der Zwischenablage, ⇧⌘L, Symbolleiste [🔗+] → Sheet „Neuer Link“ (Adresse vorausgefüllt, wenn bekannt) → ↩ „Hinzufügen“, Esc „Abbrechen“ → Karte erscheint → ⌘Z widerruft
- Surface: Sheet (kurze Aufgabe, abschließen oder abbrechen); beim Ziehen und Einsetzen ohne Sheet
- States: ungültige Adresse → unter dem Feld „Gib eine Adresse mit http://, https:// oder mailto: ein.“, „Hinzufügen“ ausgegraut
- Words: Felder „Adresse“ und „Titel (optional)“, Knöpfe „Hinzufügen“ / „Abbrechen“, Hilfetext „Einen Link auf das Board legen (⇧⌘L)“
- Access: Fokus startet im Feld „Adresse“
Status: done

### S-019 Linktitel bearbeiten
Als Nutzer gebe ich einer Linkkarte einen eigenen Titel (Doppelklick oder ↩).
Depends: S-018
Acceptance:
- [unit] Titel und URL lassen sich getrennt ändern.
UX:
- Flow: Doppelklick oder ↩ → Titel direkt auf der Karte bearbeiten; die Adresse über das Kontextmenü „Adresse bearbeiten …“ → Sheet „Link bearbeiten“
- Surface: direkt (Titel) und Sheet (Adresse)
- Words: „Adresse bearbeiten …“, „Link bearbeiten“, „Sichern“ / „Abbrechen“
- Access: VoiceOver „Link: Titel, domain.de“
Status: done

### S-020 Link im Browser öffnen
Als Nutzer öffne ich einen Link mit ⌘-Klick, ⌘O oder dem Kontextmenü „Im Browser öffnen“.
Depends: S-018
Acceptance:
- [self] Der Link öffnet sich im Standardbrowser, ein einfacher Klick wählt nur aus.
UX:
- Flow: ⌘-Klick, ⌘O, Kontextmenü „Im Browser öffnen“ → Standardbrowser öffnet die Adresse
- Words: „Im Browser öffnen“; Hilfetext auf der Linkkarte zeigt die volle Adresse
- Access: VoiceOver-Aktion „Im Browser öffnen“
Status: done

---

## M3 Auswahl, Rückgängig, Menüs (Phase 7)

### S-021 Mehrere Karten auswählen
Als Nutzer wähle ich mehrere Karten aus: ⇧-Klick oder ⌘-Klick, ein Rahmen auf freier Fläche, ⌘A.
Screens: auswahl-mehrere
Depends: S-008
Acceptance:
- [unit] Der Auswahlrahmen erfasst jede Karte, die er berührt.
- [self] Esc hebt die Auswahl auf. Bewegen, Löschen und Pfeiltasten wirken auf alle ausgewählten Karten.
UX:
- Flow: Klick, ⇧-/⌘-Klick, Auswahlrahmen, ⌘A → Auswahl sichtbar → Esc hebt auf
- Surface: Fläche
- States: Auswahlrahmen halbtransparent in Akzentfarbe
- Access: VoiceOver meldet „3 Karten ausgewählt“
Notiz: Geprüft im Selbsttest (Auswahlrahmen, ⇧-/⌘-Klick, Esc, ⌘A, Ziehen und Pfeiltasten für alle) und in Unit-Tests. ⌘-Klick auf eine Linkkarte öffnet weiterhin den Link; Linkkarten kommen mit ⇧-Klick zur Auswahl. Snapshots: auswahl-mehrere, auswahl-inaktiv.
Status: done

### S-022 Rückgängig und Wiederholen
Als Nutzer mache ich jeden Schritt mit ⌘Z rückgängig und wiederhole ihn mit ⇧⌘Z.
Depends: S-008
Acceptance:
- [unit] Anlegen, Bearbeiten, Bewegen, Größe ändern, Löschen, Einsetzen und Duplizieren lassen sich rückgängig machen, jeweils als ein Schritt.
- [unit] Das Bewegen mehrerer Karten ist ein einziger Rückgängig-Schritt.
- [self] Das Menü „Bearbeiten“ nennt den Schritt, zum Beispiel „„Bewegen“ widerrufen“.
- [unit] Ein gelöschtes Bild ist nach ⌘Z wieder sichtbar. Die Bilddatei wird erst gelöscht, wenn der Schritt nicht mehr rückgängig gemacht werden kann.
UX:
- Flow: ⌘Z / ⇧⌘Z, Bearbeiten-Menü → der Ausschnitt springt zur betroffenen Karte, wenn sie nicht sichtbar ist
- Surface: Menü „Bearbeiten“
- Words: „„Bewegen“ widerrufen“, „„Löschen“ wiederholen“ usw.; Namen aus dem Glossar
- Access: VoiceOver sagt den widerrufenen Schritt an
Notiz: Jeder Schritt merkt sich die Karten vorher und nachher und steht im Menü „Bearbeiten“, z. B. „Bewegen widerrufen“. Liegt der Schritt auf einem anderen Board, springt die Fläche dorthin. Bilddateien gelöschter Karten kommen erst beim nächsten Start in den Papierkorb; bis dahin bringt ⌘Z sie zurück. Die Liste der Schritte gilt nur bis zum Beenden der App.
Status: done

### S-023 Kopieren und Einsetzen
Als Nutzer kopiere ich (⌘C), schneide aus (⌘X) und setze ein (⌘V), auch in ein anderes Board.
Depends: S-021
Acceptance:
- [unit] Eingesetzte Karten bekommen neue IDs, Bilder werden als eigene Dateien kopiert.
- [self] Beim Einsetzen behalten die Karten ihre Abstände zueinander und erscheinen in der Mitte des sichtbaren Bereichs.
- [unit] Kopierter Text landet zusätzlich als reiner Text in der Zwischenablage, für andere Apps.
UX:
- Flow: ⌘X / ⌘C / ⌘V, Bearbeiten-Menü, Kontextmenü → eingesetzte Karten in der Mitte des Ausschnitts, danach ausgewählt → ⌘Z widerruft
- Words: „Ausschneiden“, „Kopieren“, „Einsetzen“
Notiz: Pinnwerk-Karten liegen mit eigenem Typ in der Zwischenablage, dazu reiner Text. Der Selbsttest nutzt eine eigene Zwischenablage, die echte bleibt unberührt.
Status: done

### S-024 Duplizieren
Als Nutzer dupliziere ich die Auswahl mit ⌘D.
Depends: S-021
Acceptance:
- [unit] Die Kopien liegen um 20 Punkte versetzt und sind danach ausgewählt.
UX:
- Flow: ⌘D, Bearbeiten > Duplizieren, Kontextmenü → Kopien 20 pt versetzt und ausgewählt → ⌘Z widerruft
- Words: „Duplizieren“, „„Duplizieren“ widerrufen“
Notiz: Bilder bekommen beim Duplizieren eigene Dateien.
Status: done

### S-025 Menüleiste und Tastenkürzel
Als Nutzer finde ich jeden Befehl in der Menüleiste und erreiche ihn per Tastatur.
Screens: menue-ablage, menue-bearbeiten, menue-karte, menue-darstellung
Depends: S-001, S-008, S-022
Acceptance:
- [self] Ablage: Neues Board (⌘N), Board umbenennen, Board löschen … (⌘⌫), Sicherung exportieren … (⇧⌘E), Sicherung importieren … (⇧⌘I).
- [self] Karte: Neue Textkarte (⇧⌘N), Neuer Link … (⇧⌘L), Bild hinzufügen … (⇧⌘B), Bearbeiten (↩), Im Browser öffnen (⌘O).
- [self] Bearbeiten: Widerrufen, Wiederholen, Ausschneiden, Kopieren, Einsetzen, Duplizieren, Löschen, Alles auswählen.
- [self] Darstellung: Vergrößern, Verkleinern, Originalgröße, Alles zeigen (⌘9), Seitenleiste ein/aus (⌃⌘S).
- [self] Befehle, die gerade nicht passen, sind ausgegraut.
UX:
- Surface: Menüleiste, siehe `docs/UX.md` Abschnitt 4
- States: Befehle ohne passende Auswahl sind ausgegraut, nicht ausgeblendet
- Words: nur Glossar-Begriffe; „…“ bei Befehlen mit weiterer Eingabe
Notiz: Geprüft durch eine Liste aller Menüpunkte im Selbsttest (statt Snapshots der Menüs). „Sicherung exportieren/importieren“ kommt mit Phase 8. ⌘⌫ und ↩ sind keine Menükürzel (sie würden auch beim Tippen greifen); sie wirken nur in Seitenleiste bzw. Fläche. SwiftUI setzt das Menü „Karte“ zwischen „Darstellung“ und „Fenster“. Neu: Vollbild ⌃⌘F.
Status: done

### S-026 Tastaturbedienung und VoiceOver
Als Nutzer bediene ich die App ohne Maus, und VoiceOver beschreibt jede Karte.
Depends: S-021
Acceptance:
- [self] Tab wechselt zwischen Seitenleiste und Fläche. Auf der Fläche wählen ⌥-Pfeiltasten die nächste Karte in dieser Richtung.
- [self] VoiceOver liest zum Beispiel „Textkarte: Einkaufsliste …“, „Bildkarte“ oder „Link: Titel, Domain“ vor.
- [snap] Der Tastaturfokus ist auf der Fläche in Hell und Dunkel gut sichtbar.
UX:
- Flow: Tab: Seitenleiste → Fläche (erste Karte in Leserichtung) → ⌥-Pfeiltasten weiter → ↩ Bearbeiten → Esc zurück
- Access: siehe `docs/UX.md` Abschnitt 7; jede Karte hat Bezeichnung, Wert und Aktionen
Notiz: Tab führt auf die Fläche und wählt die erste Karte in Leserichtung; ⌥-Pfeiltasten wählen die nächste Karte. Ohne Fokus ist die Auswahl grau, mit Fokus in Akzentfarbe (Snapshots auswahl-mehrere, auswahl-inaktiv). Mit echtem VoiceOver nicht durchgespielt, nur die Bezeichnungen sind im Selbsttest geprüft.
Status: done

---

## M4 Sicherung, Icon, Abschluss (Phase 8)

### S-027 Sicherung exportieren
Als Nutzer exportiere ich alle Boards samt Bildern in eine `.pinnwerk-backup`-Datei.
Depends: S-013, S-015
Acceptance:
- [unit] Die Datei enthält `boards.json` (mit Formatversion) und alle Bilder.
- [unit] Export und anschließender Import in eine leere Testdatenbank ergeben inhaltlich identische Daten.
UX:
- Flow: Ablage > Sicherung exportieren … (⇧⌘E) → Sichern-Dialog mit Vorschlag „Pinnwerk-Sicherung 2026-11-29.pinnwerk-backup“ → „Sichern“ → Hinweis „Sicherung gespeichert“ mit Knopf „Im Finder zeigen“
- Surface: Sichern-Dialog des Systems
- States: dauert es länger als 0,5 s, erscheint ein Fortschrittsbalken in der Symbolleiste: „Sicherung wird erstellt …“
Notiz: Apple Archive (gehört zu macOS, keine fremde Bibliothek) mit boards.json (Formatkennung, Version 1) und Images/. Die Datei wird erst daneben geschrieben und dann umbenannt, damit eine halbe Sicherung nie eine alte überschreibt. Messung mit 500 Karten und 100 Fotos: Export 0,4 s, 198 MB. Den Fortschritt zeigt eine Kapsel unten auf der Fläche (wie die Hinweise), nicht die Symbolleiste. Snapshot: sicherung-gespeichert.
Status: done

### S-028 Sicherung importieren
Als Nutzer lese ich eine Sicherung wieder ein und wähle „Ersetzen“ oder „Hinzufügen“.
Screens: import-dialog
Depends: S-027
Acceptance:
- [snap] Der Dialog nennt die Zahl der Boards und Karten und fragt vor „Ersetzen“ ausdrücklich nach.
- [unit] Vor „Ersetzen“ legt die App automatisch eine Sicherung des aktuellen Stands an.
- [unit] Eine beschädigte oder fremde Datei wird mit einer verständlichen Meldung abgelehnt, und es wird nichts verändert.
UX:
- Flow: Ablage > Sicherung importieren … (⇧⌘I) → Öffnen-Dialog → Sheet „Sicherung importieren“ mit Zusammenfassung und Wahl „Boards hinzufügen“ (Standard) / „Alle Boards ersetzen“ → Knopf „Hinzufügen“ bzw. „Ersetzen“, Esc „Abbrechen“ → Hinweis „5 Boards importiert“
- Surface: ein einziges Sheet (kurze Aufgabe, nur ein modales Fenster)
- States: bei „Ersetzen“ erscheint im Sheet „Deine 4 aktuellen Boards werden ersetzt. Pinnwerk legt vorher automatisch eine Sicherung an.“; Fortschritt „Bilder werden importiert … 12 von 40“; Fehler „Diese Datei ist keine Pinnwerk-Sicherung oder sie ist beschädigt. Es wurde nichts verändert.“
- Words: Titel „Sicherung importieren“, Text „„Pinnwerk-Sicherung 2026-11-29“ enthält 5 Boards mit 312 Karten.“
Notiz: Geprüft im Selbsttest (kaputte Datei, Hinzufügen, Ersetzen mit automatischer Sicherung, Neustart) und in Unit-Tests (Zufallsdaten, Text, ZIP, fehlende boards.json, fremdes Format, symbolische Verknüpfung, neuere Version, Abbrechen). Automatische Sicherungen liegen in ~/Library/Application Support/Pinnwerk/Sicherungen und werden nie von selbst gelöscht. Beim Hinzufügen bekommen Boards und Karten neue IDs, bei Ersetzen behalten sie die der Sicherung. Bilder bekommen immer eigene Dateien. Nach dem Import ist die Liste zum Widerrufen leer. Import von 100 Fotos: 8,6 s (Vorschaubilder werden neu berechnet). Snapshots: import-dialog, import-ersetzen.
Status: done

### S-029 Eigenes App-Icon
Als Nutzer erkenne ich Pinnwerk im Dock an einem eigenen Icon.
Depends: –
Acceptance:
- [snap] Das Icon ist in Hell, Dunkel und den getönten Darstellungen geprüft (ictool).
UX:
- States: Icon in Hell, Dunkel, getönt und mit Klarglas geprüft
Notiz: Zwei schräg übereinanderliegende Karten mit einem gelben Pin auf Petrol, eigene Formen, kein SF Symbol. Geprüft in Hell, Dunkel, getönt, Klarglas, 32 und 16 pt: shots/phase8/icon-alle-darstellungen.png.
Status: done

### S-030 Installation nach ~/Applications
Als Nutzer starte ich Pinnwerk aus `~/Applications` wie jede andere App.
Depends: S-029
Acceptance:
- [manual] Ein Skript baut die Release-Version und kopiert sie nach `~/Applications`. Die App startet ohne Warnung von Gatekeeper (dem Mac-Schutz, der nicht signierte Apps prüft).
- [self] Ein Neustart nach der Installation zeigt alle Daten.
UX:
- Flow: `scripts/install.sh` im Terminal → App liegt in ~/Applications → Start über Launchpad oder Spotlight
Notiz: scripts/install.sh beendet eine laufende Pinnwerk-App sauber, baut, installiert und startet sie wieder. Die App ist lokal signiert (ad hoc) und trägt keine Quarantäne-Markierung, darum warnt Gatekeeper nicht. Daten bleiben unberührt. Der Neustart-Test im Selbsttest prüft, dass nach Beenden alles da ist.
Status: done

## M5 Ordnen (Phase 9)

Grundlage: `docs/research/FUNKTIONSABGLEICH.md`. Layout nah an Milanote, eigene Symbole und Wörter.
Neues Datenmodell (Schema 2) mit Migration: Eine Datenbank aus Version 1 geht ohne Verlust auf.

### S-031 Werkzeugleiste links an der Fläche
Als Nutzer lege ich Karten an, indem ich ein Symbol aus der Werkzeugleiste anklicke oder auf die Fläche ziehe.
Screens: board-karten, board-leer
Depends: S-008
Acceptance:
- [self] Klick legt die Karte mittig im sichtbaren Bereich an; Ziehen legt sie dort ab, wo man loslässt.
- [snap] Jedes Werkzeug hat ein Symbol und ein kurzes Wort darunter, in Hell und Dunkel lesbar.
- [self] Jedes Werkzeug hat einen Tooltip mit Kürzel und einen Eintrag im Menü „Karte“.
UX:
- Flow: Werkzeug anklicken oder ziehen → Karte erscheint ausgewählt (Text: gleich im Bearbeiten) → ⌘Z widerruft
- Surface: senkrechte Leiste links an der Fläche (Phase 9: Text, Board, Spalte, Link, Bild; weitere Werkzeuge und der Papierkorb kommen mit ihren Phasen). Kontextmenü der freien Fläche: „Neu“ mit denselben Werkzeugen an der Klickstelle
- Words: „Text“, „Board“, „Spalte“, „Link“, „Bild“
- Access: VoiceOver „Werkzeug Text, Taste: Karte anlegen“
Status: done

### S-032 Unterboards
Als Nutzer lege ich Boards in Boards an und öffne sie mit Doppelklick.
Screens: board-karten, unterboard, sidebar
Depends: S-001, S-031
Acceptance:
- [self] Eine Board-Karte zeigt Namen und die Zahl der Karten darin; Doppelklick öffnet das Unterboard.
- [self] Die Seitenleiste zeigt Boards als Baum zum Aufklappen; die Pfadleiste oben zeigt den Weg und springt zurück.
- [self] Löschen einer Board-Karte mit Inhalt fragt nach. ⌘Z holt sie samt Unterboard zurück, solange Pinnwerk offen ist; beim nächsten Start werden gelöschte Unterboards aufgeräumt.
- [unit] Eine Datenbank aus Schema 1 öffnet mit Schema 2 ohne Verlust; alle alten Boards stehen oben in der Seitenleiste.
UX:
- Flow: Werkzeug „Board“ → Name ist markiert, tippen, ↩ → Doppelklick oder ⌘↓ öffnet → Pfadleiste oder ⌘↑ zurück
- Words: „Neues Board“, „Öffnen“, Pfadleiste „Reiseideen › Norwegen“
- Access: Board-Karte: „Board Norwegen, 12 Karten“
Status: done

### S-033 Verknüpfung zu einem Board
Als Nutzer lege ich eine Verknüpfung zu einem Board an anderer Stelle ab.
Depends: S-032
Acceptance:
- [self] Kontextmenü einer Board-Karte oder Seitenleiste: „Verknüpfung erstellen“ legt eine Verknüpfungskarte an.
- [self] Löschen der Verknüpfung lässt das Board unberührt; ist das Board gelöscht, zeigt die Karte „Board gelöscht“.
Status: done

### S-034 Karten in ein anderes Board legen
Als Nutzer ziehe ich ausgewählte Karten auf eine Board-Karte oder lege sie über „In Board legen“ in ein beliebiges Board.
Depends: S-032
Acceptance:
- [self] Beim Darüberziehen hebt sich das Ziel hervor; nach dem Loslassen liegen die Karten im Ziel-Board.
- [self] ⌘Z holt sie zurück. Bilder bleiben dieselben Dateien.
- [self] Kontextmenü und Menü „Karte“: „In Board legen“ mit allen Boards als Baum. Ein Board kann nicht in sich selbst landen.
UX:
- Words: „In Board legen“, Hinweis „3 Karten in „Norwegen“ gelegt“ („Verschieben“ bleibt der Fläche vorbehalten, siehe Glossar)
- Abweichung: Ziehen auf ein Board in der Seitenleiste geht nicht, weil Karten auf der Fläche kein Ziehen des Systems sind; „In Board legen“ ersetzt es
Status: done

### S-035 Spalten
Als Nutzer stapele ich Karten in einer Spalte untereinander.
Screens: board-karten, spalte-ausgewaehlt
Depends: S-031
Acceptance:
- [unit] Karten in einer Spalte liegen in ihrer Reihenfolge untereinander mit festem Abstand; die Spalte wächst mit.
- [self] Karte in die Spalte ziehen fügt sie an der Stelle ein; herausziehen legt sie frei auf die Fläche; innerhalb ziehen ordnet um.
- [self] Spalte bewegen nimmt alle Karten mit; der Titel lässt sich bearbeiten; ⌘Z widerruft jeden Schritt.
UX:
- Flow: Werkzeug „Spalte“ → Titel tippen → Karten hineinziehen (Einfügelinie zeigt die Stelle)
- Words: „Spalte“, Titel-Platzhalter „Titel“, leer „Karten hierher ziehen“
- Regeln: Am Griff ändert sich nur die Breite. Karten in der Spalte haben keinen Griff; Textkarten wachsen mit ihrem Text. Löschen, Kopieren und Duplizieren einer Spalte nehmen ihre Karten mit.
Status: done

### S-036 Fach „Unsortiert“
Als Nutzer lege ich Karten im Fach „Unsortiert“ ab, bis ich weiß, wohin sie gehören.
Screens: unsortiert-offen
Depends: S-031
Acceptance:
- [self] Oben rechts zeigt ein Knopf „Unsortiert“ mit Zahl; er klappt ein Fach auf. Karten lassen sich hinein- und herausziehen.
- [self] Jedes Board hat sein eigenes Fach; der Inhalt bleibt nach Neustart.
UX:
- Flow: Knopf „Unsortiert 3“ oder ⇧⌘U → Karten aufs Fach ziehen (Rand in der Akzentfarbe) → herausziehen, doppelklicken oder „Auf die Fläche legen“
- Surface: schwebendes Fach oben rechts an der Fläche (wie ein Panel: bleibt offen, während man weiterarbeitet)
- Words: „Unsortiert“, leer „Ziehe Karten hierher, die du später einordnen willst.“, „Auf die Fläche legen“, Kontextmenü „In „Unsortiert“ legen“
Status: done

### S-037 Reihenfolge und Fixieren
Als Nutzer lege ich Karten nach vorne oder hinten und fixiere Karten, damit sie nicht verrutschen.
Depends: S-021
Acceptance:
- [self] ⌥⌘↑ nach vorne, ⌥⌘↓ nach hinten, mit ⇧ ganz nach vorne/hinten; ⌘Z widerruft.
- [self] „Position fixieren“: Die Karte lässt sich nicht ziehen, in der Größe ändern oder mit ⌫ löschen; ein kleines Schloss zeigt das.
Screens: karte-fixiert
UX:
- Words: Untermenü „Anordnen“ mit „Nach vorne holen“, „Nach hinten legen“, „Ganz nach vorne“, „Ganz nach hinten“; „Position fixieren“ / „Fixierung lösen“; VoiceOver „…, fixiert“
- Kürzel ⌥⌘↑/↓ verarbeitet die Fläche selbst (Pfeile nie als Menükürzel). Ohne Auswahl verschieben ⌥⌘↑/↓ wie bisher die Fläche.
Status: done

### S-038 Duplizieren durch ⌥-Ziehen
Als Nutzer halte ich ⌥ beim Ziehen und lege so eine Kopie ab.
Depends: S-024
Acceptance:
- [self] ⌥-Ziehen lässt die Originale liegen und legt Kopien am Ziel ab, ausgewählt, ein Schritt für ⌘Z.
Status: done

---

## M6 Kreativ (Phase 10)

Wunsch vom 29.11.2026: mehr Farbe und Kreativität, Boards wie auf dem Beispielbild des
Nutzers. Phase 10a: Notizzettel, Farben, Pfeile, farbige Boards. Phase 10b: Stifte (S-044 – S-046). Phase 10c: Vorschau und Audio (S-047 – S-049). Phase 11: Planen (S-050 – S-053).

### S-039 Notizzettel
Als Nutzer lege ich einen farbigen Notizzettel auf die Fläche und schreibe gleich darauf.
Screens: kreativ, notiz-bearbeiten
Depends: S-008, S-031
Acceptance:
- [self] „Notiz“ in der Werkzeugleiste (oder ⇧⌘M) legt einen Notizzettel in der zuletzt gewählten Farbe an, 180 × 160, gleich im Bearbeiten.
- [self] Anlegen und Schreiben sind ein Schritt „Neuer Notizzettel“; ein leerer Zettel verschwindet beim Verlassen.
- [snap] Sechs Farben (Sand, Salbei, Himmel, Koralle, Lavendel, Rosé), Schrift aus derselben Farbfamilie, im Dunkelmodus gedämpft.
- [manual] Rechtsklick auf „Notiz“ legt einen Zettel in einer bestimmten Farbe an.
UX:
- Flow: „Notiz“ anklicken, ziehen oder ⇧⌘M → Zettel erscheint im Bearbeiten → tippen → Klick daneben oder Esc → ⌘Z widerruft
- Surface: Werkzeug in der Werkzeugleiste; Farbe über das Kontextmenü des Werkzeugs (Rechtsklick)
- Words: „Notiz“ (Werkzeug), „Neuer Notizzettel“ (Menü und Widerrufen), Farbnamen wie oben
- Access: VoiceOver „Notizzettel Sand: Einkaufen“
Abweichung: Ein Notizzettel ist eine Textkarte mit Farbe, keine eigene Kartenart. „Ohne Farbe“ macht ihn wieder zur Textkarte.
Status: done

### S-040 Kartenfarbe
Als Nutzer gebe ich Text-, Link- und Spaltenkarten eine Farbe.
Screens: kreativ
Depends: S-039
Acceptance:
- [self] Kontextmenü und Menü „Karte ▸ Farbe“: „Ohne Farbe“ und sechs Farben; wirkt auf alle ausgewählten Karten, ein Schritt „Farbe ändern“.
- [self] Die gewählte Farbe wird die Farbe für den nächsten Notizzettel.
- [snap] Farbige Spalten tönen ihren Hintergrund, die Karten darin bleiben weiß.
UX:
- Flow: Karte(n) auswählen → Rechtsklick ▸ Farbe ▸ Sand (oder Menü Karte ▸ Farbe) → ⌘Z widerruft
- Surface: Untermenü mit runden Farbmustern, Häkchen bei der aktuellen Farbe
- Words: „Farbe“, „Ohne Farbe“, „Farbe ändern“
Status: done

### S-041 Pfeile zwischen Karten
Als Nutzer verbinde ich zwei Karten mit einem Pfeil, der mitwandert, wenn ich die Karten bewege.
Screens: kreativ, pfeil-werkzeug
Depends: S-008
Acceptance:
- [self] „Pfeil“ (oder ⇧⌘A) schaltet das Werkzeug ein; Ziehen von Karte zu Karte legt einen Pfeil an; das Werkzeug bleibt an, Esc oder Klick ins Leere beendet es.
- [self] „Mit Pfeil verbinden“ (⇧⌘J) verbindet zwei ausgewählte Karten in Leserichtung.
- [self] Der Pfeil beginnt und endet mit 6 Punkten Abstand am Kartenrand und folgt beim Bewegen sofort.
- [self] Loslassen im Leeren legt keinen Pfeil an; derselbe Pfeil entsteht nicht doppelt.
- [self] Löschen einer Karte löscht ihre Pfeile; ⌘Z holt beides zurück. Duplizieren und Kopieren nehmen Pfeile zwischen den kopierten Karten mit.
- [self] Liegt eine Karte im Fach „Unsortiert“, ist ihr Pfeil unsichtbar und kommt mit ihr zurück. Beim Start verschwinden Pfeile, deren Karte es nicht mehr gibt.
- [unit] Geometrie, Kopien, Sicherung und Übernahme alter Daten.
UX:
- Flow: „Pfeil“ → Hinweis „Ziehe von einer Karte zur anderen. Esc beendet.“ → ziehen, Zielkarte leuchtet in der Akzentfarbe → loslassen → Pfeil
- Surface: Werkzeug mit Zustand (hinterlegt, solange es an ist), Fadenkreuz als Zeiger
- Words: „Pfeil“, „Pfeile ziehen“, „Mit Pfeil verbinden“, Hinweis „Lass den Pfeil auf einer anderen Karte los.“
- Access: Ohne Maus über „Mit Pfeil verbinden“; VoiceOver „Pfeil von „Idee“ nach „Wetter““
Abweichung: Pfeile verbinden in 10a nur Karten (keine freien Enden, keine Beschriftung, gerade Linie). Freies Zeichnen kommt mit den Stiften in 10b.
Status: done

### S-042 Pfeil auswählen, färben, umkehren, löschen
Als Nutzer klicke ich einen Pfeil an und ändere ihn.
Screens: pfeil-ausgewaehlt
Depends: S-041
Acceptance:
- [self] Klick auf den Pfeil (6 Punkte Spielraum) wählt ihn aus; ⇧-Klick nimmt ihn dazu.
- [self] Kontextmenü: „Farbe“, „Richtung umkehren“, „Löschen“; ⌫ löscht; alles mit ⌘Z.
- [snap] Ein ausgewählter Pfeil behält seine Farbe und bekommt einen hellen Saum in der Akzentfarbe (grau, wenn die Fläche nicht den Fokus hat).
UX:
- Words: „Richtung umkehren“; VoiceOver-Aktionen „Richtung umkehren“, „Löschen“
Status: done

### S-043 Farbige Boards, getönte Fläche, bunte Werkzeuge
Als Nutzer erkenne ich meine Boards an Farbe und Symbol; die App wirkt farbiger, ohne grell zu sein.
Screens: kreativ, sidebar, unterboard
Acceptance:
- [self] Seitenleiste, Kontextmenü eines Boards: „Farbe ▸ Automatisch / Sand …“ und „Symbol ▸ …“ (16 Symbole). Board-Karten zeigen Farbe und Symbol ihres Boards.
- [unit] Ohne gewählte Farbe bekommt jedes Board eine feste, aus seiner ID abgeleitete Farbe (es wird nichts in die Daten geschrieben).
- [snap] Die Fläche ist leicht warm getönt (hell #F5F4F0, dunkel #1E1E1C); jedes Werkzeug hat einen eigenen Farbton, „Text“ bleibt neutral.
UX:
- Surface: Kontextmenü der Seitenleiste; „Farbe“ im Kontextmenü einer Board-Karte färbt ihr Board
Abweichung: Farbe und Symbol eines Boards sind (wie das Umbenennen in der Seitenleiste) nicht über ⌘Z widerrufbar; man stellt sie im selben Menü zurück.
Status: done

### S-044 Mit Stiften zeichnen
Als Nutzer zeichne ich mit der Maus oder dem Trackpad frei auf die Fläche, auch über Karten.
Screens: zeichnen, strich-ausgewaehlt, kreativ
Depends: S-005
Acceptance:
- [self] „Stift“ in der Werkzeugleiste (oder ⇧⌘D, Menü „Karte ▸ Zeichnen“) schaltet das Zeichnen ein; Ziehen zeichnet einen Strich, auch über einer Karte; ein Klick macht einen Tupfer. Jeder Strich ist ein Schritt „Zeichnen“.
- [self] Das Zeichnen bleibt an; Esc, „Fertig“ oder ein anderes Board beendet es. Esc während des Ziehens verwirft nur den angefangenen Strich.
- [self] Beim Ziehen ist der Strich sofort zu sehen; der fertige liegt vor allen Karten.
- [self] Ohne Zeichenmodus wählt ein Klick auf die Linie den Strich aus (6 Punkte Spielraum), ein Klick in die leere Fläche daneben nicht. Ein Strich lässt sich bewegen, in der Größe ändern (er streckt sich mit), färben, kopieren, duplizieren, löschen und fixieren.
- [self] Striche zählen nicht als Karten eines Boards, kommen nicht ins Fach „Unsortiert“ oder in Spalten, und Pfeile verbinden keine Striche.
- [unit] Punkte speichern, Rechteck und Strecken, Vereinfachen, Treffen, Kopien, Sicherung, Übernahme der Daten aus Schema 3.
UX:
- Flow: „Stift“ anklicken oder ⇧⌘D → Stiftleiste unten, Hinweis „Zeichne auf der Fläche. 1 bis 4 wechselt den Stift, Esc beendet.“ → ziehen → loslassen → Strich, ⌘Z widerruft → Esc oder „Fertig“
- Surface: Werkzeug mit Zustand in der Werkzeugleiste plus schwebende Stiftleiste (Panel-Zeile der Tabelle: Werkzeug, das man beim Arbeiten offen hält)
- Words: „Stift“, „Zeichnen“, „Fertig“, „Strich“
- Access: Zeichnen braucht Maus oder Trackpad; Striche sind mit VoiceOver als „Strich mit Marker, Koralle“ erreichbar und per Tastatur auswählbar, verschiebbar und löschbar.
Abweichung: Kein Druck oder Neigen eines Stifts (Grafiktablett), keine Formerkennung.
Status: done

### S-045 Radieren
Als Nutzer lösche ich Striche, indem ich mit dem Radierer darüberfahre.
Screens: zeichnen
Depends: S-044
Acceptance:
- [self] Radierer in der Stiftleiste (oder Taste 4): Ziehen über einen Strich lässt ihn sofort verschwinden; beim Loslassen ist das ein Schritt „Radieren“, ⌘Z holt alle Striche dieses Zugs zurück.
- [self] Der Radierer löscht keine Karten und keine fixierten Striche.
- [manual] Der Zeiger ist ein Kreis in der Größe des Radierers.
UX:
- Words: „Radierer“, „Radieren“; VoiceOver „2 Striche radiert“
Abweichung: Der Radierer löscht ganze Striche, nicht Teile davon.
Status: done

### S-046 Stift und Farbe wählen
Als Nutzer wähle ich Fineliner, Marker oder Leuchtstift und eine Farbe dazu.
Screens: zeichnen
Depends: S-044
Acceptance:
- [self] Stiftleiste: Fineliner (2 pt), Marker (6 pt), Leuchtstift (18 pt, durchscheinend), Radierer; Tasten 1 bis 4; Menü „Karte ▸ Stift ▸ …“.
- [self] Farben: „Ohne Farbe“ (schwarz, im Dunkelmodus weiß) und die sechs Farben. Jeder Stift merkt sich seine Farbe, auch über Neustarts (Startfarben: Fineliner ohne Farbe, Marker Koralle, Leuchtstift Sand).
- [self] „Farbe“ im Kontextmenü färbt fertige Striche.
- [snap] Das Symbol „Stift“ in der Werkzeugleiste zeigt die Farbe des gewählten Stifts.
UX:
- Surface: Stiftleiste (Glas, unten mittig), gewählter Stift hinterlegt, gewählte Farbe mit Ring; Farben ausgegraut beim Radierer
- Words: Stiftnamen wie oben; Hilfetexte nennen die Taste, z. B. „Marker: kräftige Linie zum Hervorheben (2)“
Status: done

## Vorschau und Audio (Phase 10c)

Wunsch vom 29.11.2026: Unter einem Link soll eine kleine Vorschau der Seite erscheinen, und Lieder
vom Mac oder aus Spotify sollen auf das Board und dort spielen. Entscheidungen: Die Vorschau lädt
automatisch beim Hinzufügen (ersetzt E1 „nur auf Knopfdruck“). Die Spotify-Karte steuert die
Spotify-App, kein eingebetteter Player.

### S-047 Linkvorschau
Als Nutzer sehe ich unter einem neuen Link ein Vorschaubild der Seite und ihren Titel.
Screens: medien
Depends: S-018
Acceptance:
- [self] Beim Hinzufügen (Sheet, Ziehen, ⌘V) holt Pinnwerk Titel und Vorschaubild dieser einen Adresse. Solange es lädt, steht „Vorschau wird geladen …“ auf der Karte.
- [self] Mit Bild wird die Karte 260 × 208 groß, das Bild liegt oben. Ein eigener Titel bleibt.
- [self] Board öffnen lädt nichts. mailto-Links laden nichts. Ohne Vorschau bleibt die schlichte Linkkarte, ohne Hinweis.
- [self] Kontextmenü „Vorschau neu laden“; gibt es keine, sagt ein Hinweis es.
- [unit] Nur `LinkPreviewService.swift` darf ins Netz, und nur über LinkPresentation von Apple. Ein Test prüft den ganzen Quellcode.
- [unit] Das Vorschaubild kommt mit in die Sicherung.
- [manual] Mit echtem Netz: ein Link auf eine Nachrichtenseite bekommt ihr Bild.
UX:
- Flow: Link hinzufügen → Karte erscheint sofort → „Vorschau wird geladen …“ → Bild und Titel erscheinen → ⌘Z entfernt die Karte
- Surface: inline auf der Karte (zeigt einen Wert, den man schon sieht)
- States: lädt (Text unter dem Titel), keine Vorschau (schlichte Karte), Bild fehlt (schlichte Karte)
- Words: „Vorschau wird geladen …“, „Vorschau neu laden“, „Für diese Seite gibt es keine Vorschau.“
- Access: VoiceOver liest wie bisher „Link: Titel, Domain“
Abweichung: Das Laden ist kein Widerrufen-Schritt. Die Vorschau ist eine Anzeige, keine Änderung.
Status: done

### S-048 Audio auf dem Board
Als Nutzer ziehe ich ein Lied oder eine Audiodatei vom Mac auf das Board und spiele es dort ab.
Screens: medien
Depends: S-015
Acceptance:
- [self] Ziehen aus dem Finder, ⌘V oder „Karte ▸ Audio hinzufügen …“ (⇧⌘T) und das Werkzeug „Audio“ legen je Datei eine Audiokarte an. Die Datei wird in den Ordner „Audio“ kopiert.
- [self] Titel, Künstler, Länge und Cover kommen aus der Datei, sonst gilt der Dateiname.
- [self] ▶︎ spielt, ⏸ hält an, Klick auf den Balken springt; Return, Doppelklick und „Abspielen oder anhalten“ (⇧⌘P) tun dasselbe. Es spielt immer nur eine Karte.
- [self] Löschen hält die Wiedergabe an; Widerrufen bringt die Karte mit Datei zurück.
- [self] Fehlt die Datei, steht „Datei fehlt“ auf der Karte und ▶︎ gibt einen Hinweis. Dateien, die kein Audio sind, werden abgelehnt.
- [unit] Schema 5 öffnet Datenbanken aus Schema 4 ohne Verlust; Audiodateien kommen mit in die Sicherung.
- [manual] Echter Ton aus den Lautsprechern.
UX:
- Flow: Datei ziehen, ⇧⌘T oder Werkzeug „Audio“ → Karte erscheint → ▶︎ → ⏸ → ⌘Z widerruft das Hinzufügen
- Surface: Karte mit Bedienelementen (Cover, Titel, Künstler, Zeit, Knopf, Balken)
- States: spielt (⏸, Zeit „1:14 / 3:07“), angehalten (▶︎), Datei fehlt (Warnsymbol, grauer Knopf)
- Words: „Audio“, „Audio hinzufügen …“, „Abspielen“, „Anhalten“, „Abspielen oder anhalten“, „Datei fehlt“, „Diese Datei ist kein unterstütztes Audio.“
- Access: VoiceOver „Audio: Titel von Künstler, spielt“, Aktion „Abspielen oder anhalten“
Status: done

### S-049 Spotify-Karte
Als Nutzer lege ich einen Spotify-Link auf das Board und starte das Lied von dort in der Spotify-App.
Screens: medien
Depends: S-018, S-047
Acceptance:
- [self] Ein Link auf open.spotify.com (Lied, Album, Playlist, Folge) wird eine Spotify-Karte mit Cover und Titel. Eine „spotify:“-Adresse aus der Spotify-App wird ebenfalls erkannt.
- [self] ▶︎ sagt der Spotify-App per Apple Events, sie soll das Lied spielen; ⏸ hält an. Die Karte fragt Spotify jede Sekunde nach Stelle, Länge und Künstler und merkt sich den Künstler.
- [self] Ohne Spotify geht der Link im Browser auf, mit Hinweis. Ohne Erlaubnis sagt ein Hinweis, wo man sie gibt (Datenschutz & Sicherheit > Automation).
- [manual] Mit echter Spotify-App: Beim ersten ▶︎ fragt macOS einmal, ob Pinnwerk Spotify steuern darf.
UX:
- Flow: Spotify-Link ziehen oder einsetzen → Karte mit Cover → ▶︎ → Spotify spielt, die Karte zeigt die Zeit → ⏸
- Surface: dieselbe Karte wie Audio; Kontextmenü „In Spotify öffnen“, „Im Browser öffnen“
- Words: „Spotify“ als Untertitel, „Spielt in Spotify“, Hinweise wie oben
- Access: VoiceOver „Spotify: Titel von Künstler, spielt“
Abweichung: Pinnwerk spielt Spotify nicht selbst ab. Das erlaubt Spotify nur in seinem eigenen Player.
Status: done

## Planen (Phase 11)

Aus dem Funktionsabgleich: Aufgabenliste mit Fälligkeit und Erinnerung, Farbkarte mit Pipette,
dazu der Informationsbereich rechts, der seit Phase 9 für Farben und Fälligkeiten vorgesehen ist.

### S-050 Aufgabenliste
Als Nutzer lege ich eine Aufgabenliste an, schreibe eine Aufgabe pro Zeile und hake sie direkt auf der Fläche ab.
Screens: planen, aufgaben-bearbeiten
Depends: S-008, S-031
Acceptance:
- [self] Werkzeug „Aufgaben“ (oder ⇧⌘C, „Karte ▸ Neue Aufgabenliste“) legt eine Liste an, gleich im Bearbeiten. Jede Zeile ist eine Aufgabe; Return beginnt die nächste.
- [self] Klick auf den Kreis hakt ab oder wieder auf, ein Schritt „Aufgabe erledigt“ bzw. „Aufgabe offen“. Erledigte sind durchgestrichen und grau.
- [self] Beim Bearbeiten bleiben Häkchen und Fälligkeit an ihrer Aufgabe, auch wenn Zeilen dazukommen. Leere Zeilen fallen weg; eine leere Liste verschwindet.
- [self] Die Höhe folgt der Zahl der Aufgaben; Größe ändern macht sie nur breiter.
- [unit] Aufgaben gehen durch Kopieren, Widerrufen und Sicherung; Schema 6 öffnet Schema 5 ohne Verlust.
UX:
- Flow: „Aufgaben“ anklicken, ziehen oder ⇧⌘C → Liste im Bearbeiten → Zeilen tippen → Klick daneben oder Esc → Kreis anklicken hakt ab → ⌘Z widerruft
- Surface: Karte auf der Fläche (Abhaken inline); Details im Informationsbereich
- Words: „Aufgaben“ (Werkzeug), „Neue Aufgabenliste“, „Aufgabe erledigt“, „Aufgabe offen“
- Access: VoiceOver „Aufgabenliste, 2 von 5 erledigt“, Aktionen „Abhaken: Zelt“
Status: done

### S-051 Fälligkeit und Erinnerung
Als Nutzer gebe ich einer Aufgabe ein Datum und werde zur Zeit von macOS erinnert.
Screens: planen
Depends: S-050, S-053
Acceptance:
- [self] Im Informationsbereich: „Fällig“ an schaltet ein Datum mit Uhrzeit ein (Start: morgen 9:00), „Erinnern“ ist dann an.
- [snap] Auf der Karte steht rechts neben der Aufgabe „Heute 09:00“, „Morgen 09:00“, „Gestern“, „Mo., 1. Dez.“; überfällig rot mit Warnsymbol, erledigt ohne Datum.
- [self] Erinnerungen werden als Mitteilung von macOS geplant: nur offene Aufgaben mit Datum in der Zukunft und „Erinnern“. Abhaken, Löschen oder Datum ändern plant sie neu.
- [self] Erst beim ersten Datum fragt macOS um Erlaubnis. Ist sie aus, sagt ein Hinweis, wo man sie gibt.
- [manual] Die Mitteilung erscheint zur Zeit; Klick darauf öffnet das Board mit der Liste.
UX:
- Flow: Liste auswählen → ⌥⌘I → bei einer Aufgabe „Fällig“ an → Datum wählen → Mitteilung kommt zur Zeit
- Surface: Informationsbereich (Details der Auswahl, während man weiterarbeitet)
- Words: „Fällig“, „Erinnern“, „Überfällig“, Hinweis „Mitteilungen für Pinnwerk sind aus. Erlaube sie in den Systemeinstellungen unter Mitteilungen.“
Status: done

### S-052 Farbkarte
Als Nutzer lege ich eine Farbe als Karte ab, mit Namen und Farbwert in HEX, RGB oder HSL.
Screens: farbkarte
Depends: S-031, S-053
Acceptance:
- [self] Werkzeug „Farbe“ (oder ⇧⌘R, „Karte ▸ Neue Farbkarte“) legt eine Farbkarte an und öffnet den Informationsbereich.
- [self] Im Informationsbereich: Farbwähler des Systems, Abschnitt „Farbwert“ mit Feld „Wert“ (nimmt #4A90D9, rgb(…), hsl(…)), Format HEX/RGB/HSL, „Aufnehmen“ (Pipette, auch aus Bildern auf dem Board) und „Kopieren“.
- [self] Kontextmenü: „Farbe aufnehmen“, „Farbwert kopieren“, „Farbformat ▸ …“, „Titel bearbeiten“. Jede Änderung ist ein Schritt zum Widerrufen.
- [unit] Umrechnen HEX ↔ RGB ↔ HSL, Einlesen der drei Schreibweisen.
UX:
- Flow: „Farbe“ → Karte und Informationsbereich erscheinen → Farbe wählen oder aufnehmen → Doppelklick gibt ihr einen Namen → ⌘Z widerruft
- Surface: Karte; Einstellungen im Informationsbereich (Farbwähler ist ein Panel des Systems)
- Words: „Farbe“, „Neue Farbkarte“, „Farbwert“, „Wert“, „Farbformat“, „Aufnehmen“, „Farbe aufnehmen“ (Kontextmenü), „Farbwert kopieren“, „Kopieren“
- Access: VoiceOver „Farbkarte Himmel, #4A90D9“
Status: done

### S-053 Informationsbereich
Als Nutzer blende ich rechts einen Bereich mit den Einstellungen der ausgewählten Karte ein.
Screens: planen
Depends: S-021
Acceptance:
- [self] ⌥⌘I, „Darstellung ▸ Informationen einblenden“ oder der Knopf rechts in der Symbolleiste blendet ihn ein und aus; der Zustand bleibt über Neustarts.
- [snap] Ohne Auswahl: „Keine Karte ausgewählt“. Bei einer Karte: Art, Farbe, „Position fixieren“, dazu Aufgaben oder Farbwert. Bei mehreren: Zahl, Farbe, Fixieren.
- [self] Änderungen im Informationsbereich sind Schritte zum Widerrufen; schnelle Änderungen hintereinander (Farbwähler) sind ein Schritt.
UX:
- Surface: Inspector (Details der Auswahl, während man weiterarbeitet)
- Words: „Informationen“, „Keine Karte ausgewählt“, „Position fixieren“
Status: done

## Sicherheit (nach Phase 11)

### S-054 Löschen legt in den Papierkorb
Als Nutzer lösche ich Karten oder ein Board und kann sie 30 Tage lang zurückholen.
Screens: loeschen-dialog
Depends: S-003, S-022
Acceptance:
- [self] Löschen auf der Fläche (⌫, Kontextmenü), im Fach „Unsortiert“ und „Board löschen …“ legt das Gelöschte in den Papierkorb. Ausschneiden, Radieren und das Entfernen leerer Karten nicht.
- [self] ⌘Z holt Karten wie bisher zurück; der Eintrag verschwindet dann aus der Liste, nach ⌘⇧Z ist er wieder da.
- [unit] Board-Karten nehmen ihre Unterboards mit, auch wenn das Aufräumen beim Start die Unterboards schon entfernt hat.
- [unit] Bild- und Audiodateien von Einträgen bleiben beim Aufräumen erhalten.
- [unit] Eine Datenbank aus Schema 6 geht mit Schema 7 ohne Verlust auf; vorher legt Pinnwerk eine Kopie in „Sicherungen/Datenbank vor Schema 7“ an.
UX:
- Words: Rückfrage „„Reiseideen“ löschen?“, Knopf „In den Papierkorb“, Satz „Dort kannst du es 30 Tage lang zurückholen.“
Status: done

### S-055 Papierkorb ansehen und zurücklegen
Als Nutzer sehe ich gelöschte Karten und Boards und lege sie zurück oder lösche sie endgültig.
Screens: papierkorb
Depends: S-054
Acceptance:
- [self] „Ablage ▸ Papierkorb …“ oder das Papierkorb-Symbol unten in der Seitenleiste öffnet das Sheet.
- [snap] Je Eintrag: Titel, „N Karten aus „Board““ bzw. „Board mit N Karten“, wann gelöscht, wie lange noch.
- [self] „Zurücklegen“ legt Karten mit derselben ID auf ihr Board (fehlt es, in ein neues Board mit dem alten Namen), Boards samt Unterboards oben in die Seitenleiste; das Board wird geöffnet, ein Hinweis nennt das Ergebnis. Vorhandenes wird nie überschrieben.
- [self] „Endgültig löschen …“ (Kontextmenü) und „Papierkorb leeren …“ fragen nach. Die Dateien räumt der nächste Start auf.
- [unit] Beim Start verschwinden Einträge, die älter als 30 Tage sind.
UX:
- Flow: Papierkorb-Symbol oder Ablage-Menü → Sheet → „Zurücklegen“ → Sheet schließt, Board mit dem Inhalt ist offen
- Surface: Sheet (kurze Aufgabe, die endet)
- States: leer „Der Papierkorb ist leer“; ab acht Einträgen scrollt die Liste
- Words: „Papierkorb“, „Zurücklegen“, „Endgültig löschen …“, „Papierkorb leeren …“, „Fertig“
Status: done

### S-056 Tägliche automatische Sicherung
Als Nutzer habe ich jeden Tag eine Sicherung aller Boards, ohne daran zu denken.
Screens: einstellungen-sicherung
Depends: S-027
Acceptance:
- [unit] Beim Start und stündlich: Gibt es für heute keine „Automatische Sicherung JJJJ-MM-TT“, schreibt Pinnwerk sie im Hintergrund.
- [unit] Danach bleiben die neuesten 14 automatischen Sicherungen; ältere kommen in den Papierkorb des Macs. Andere Dateien im Ordner (auch „Vor dem Ersetzen …“) bleiben unberührt.
- [unit] Fehlt der Ordner auf einer nicht angeschlossenen Platte, entsteht kein Ordner auf der internen; ein Hinweis meldet es.
- [self] „Ablage ▸ Jetzt sichern“ und „Jetzt sichern“ in den Einstellungen schreiben sofort; Testläufe sichern nie von selbst.
Status: done

### S-057 Sicherungsordner wählen und wiederherstellen
Als Nutzer wähle ich den Ordner der Sicherungen (z. B. eine externe Platte) und spiele eine Sicherung zurück.
Screens: einstellungen-sicherung
Depends: S-056, S-028
Acceptance:
- [snap] Einstellungen (⌘,) ▸ „Sicherung“: Schalter „Täglich automatisch sichern“, Ordner mit „Ändern …“, „Standardordner verwenden“, Liste der Sicherungen im Ordner, „Jetzt sichern“, „Im Finder zeigen“.
- [self] „Wiederherstellen …“ öffnet „Sicherung importieren“ mit „Boards hinzufügen“ oder „Alle Boards ersetzen“.
- [manual] Ordner auf einer externen Platte wählen, Platte abziehen, Pinnwerk starten: Hinweis statt Fehler.
UX:
- Surface: Settings-Fenster, Tab „Sicherung“ (eine Einstellung, die man selten ändert)
- Words: „Täglich automatisch sichern“, „Ordner“, „Ändern …“, „Standardordner verwenden“, „Sicherungen in diesem Ordner“, „Jetzt sichern“, „Wiederherstellen …“, „Im Finder zeigen“
Status: done

## Gestalten (nach Phase 11)

### S-058 Hintergrund pro Board
Als Nutzer gebe ich jedem Board ein eigenes Muster (Punkte, Linien, Karo, leer), eine Farbe oder ein Bild.
Screens: hintergrund, hintergrund-bild
Depends: S-053
Acceptance:
- [snap] Ohne ausgewählte Karte zeigt der Informationsbereich das Board mit „Hintergrund“: Muster, Farbe, Bild „Wählen …“ / „Ändern …“ / „Entfernen“.
- [snap] Karo auf Hellblau und ein Hintergrundbild sehen in Hell und Dunkel gut aus; das Bild ist im Dunkelmodus gedämpft.
- [self] Jedes Muster gilt sofort auf der Fläche; Farbe und Bild lassen sich mit ⌘Z widerrufen; ein anderes Board behält seinen eigenen Hintergrund.
- [self] Das Aufräumen unbenutzter Bilder lässt Hintergrundbilder liegen.
- [unit] Schema 7 → 8 ohne Verlust; Sicherung und Papierkorb behalten Muster, Farbe und Bild; fehlt das Bild in der Sicherung, bleibt der Hintergrund ohne Bild.
UX:
- Flow: Darstellung ▸ Hintergrund ▸ Muster/Farbe/Bild wählen …, oder Informationsbereich ohne Auswahl → Fläche ändert sich sofort → ⌘Z widerruft
- Surface: Informationsbereich (Einstellung des gezeigten Boards, man sieht das Ergebnis daneben)
- Words: „Hintergrund“, „Muster“, „Punkte“, „Linien“, „Karo“, „Leer“, „Farbe“, „Standard“, „Bild“, „Wählen …“, „Ändern …“, „Entfernen“, „Bild wählen …“, „Bild entfernen“, Widerrufen „Hintergrund ändern“
Status: done

### S-059 Sticker
Als Nutzer lege ich Emojis als frei platzierbare Sticker auf die Fläche.
Screens: gestalten
Acceptance:
- [snap] Sticker haben keinen Kartenhintergrund und keinen Schatten; ausgewählt zeigen sie einen dünnen Rahmen.
- [self] Werkzeug „Sticker“ legt einen Stern an und öffnet die Emoji-Auswahl; „Emoji ändern …“ übernimmt nur das erste Emoji; ⌘Z holt das alte zurück.
- [self] Ein gelöschter Sticker liegt im Papierkorb.
- [unit] Nur ein Emoji, auch zusammengesetzte (Familie, Flagge); leer wird ⭐️.
UX:
- Flow: Werkzeug „Sticker“ oder Karte ▸ Neuer Sticker → Emoji-Auswahl als Popover → Klick setzt das Emoji; Doppelklick auf einen Sticker öffnet sie wieder
- Surface: Popover an der Karte (eine Auswahl, die zu einer Karte gehört); dazu das Emoji-Raster im Informationsbereich
- Words: „Sticker“, „Neuer Sticker“, „Emoji ändern …“, „Anderes Emoji“, „Übernehmen“
Status: done

### S-060 Formen mit Text
Als Nutzer lege ich Kreis, Rechteck, Wolke oder Sprechblase an und schreibe Text hinein.
Screens: gestalten
Acceptance:
- [snap] Die Form ist gefüllt in ihrer Farbe, der Text steht zentriert im Inneren; die Auswahl folgt dem Umriss.
- [self] Jede der vier Formen wird angelegt und gezeichnet; eine neue Form startet mit der Texteingabe; Text ändert die Größe nicht.
- [self] „Form ▸“ wechselt die Form und behält den Text; ⌘Z holt die alte zurück; Formen lassen sich färben.
- [unit] Umriss liegt in der Karte, der Textbereich liegt im Umriss.
UX:
- Flow: Werkzeug „Form“ (Rechtsklick wählt die Form) oder Karte ▸ Neue Form ▸ … → Text tippen → Esc beendet
- Surface: inline auf der Fläche; Form wechseln im Kontextmenü und im Informationsbereich
- Words: „Form“, „Neue Form“, „Kreis“, „Rechteck“, „Wolke“, „Sprechblase“
Status: done

### S-061 Schriftart pro Karte
Als Nutzer stelle ich für Text-, Form-, Spalten- und Aufgabenkarten Handschrift, Serif oder Mono ein.
Screens: gestalten
Acceptance:
- [snap] Informationsbereich ▸ „Schrift“ mit Standard, Handschrift, Serif, Mono; die Karten zeigen die Schrift.
- [self] Schrift setzen ändert Karte und Ebene; eine Textkarte wächst, wenn der Text mehr Platz braucht; ⌘Z holt die alte zurück.
- [self] Sticker und Bilder bekommen keine Schrift; Kopieren behält die Schrift.
UX:
- Flow: Karte ▸ Schrift ▸ …, Kontextmenü „Schrift ▸“ oder Informationsbereich → sofort sichtbar → ⌘Z widerruft
- Surface: Informationsbereich und Menü (ändert einen Wert der Auswahl)
- Words: „Schrift“, „Standard“, „Handschrift“, „Serif“, „Mono“, Widerrufen „Schrift ändern“
Status: done

---

## Ordnen und Denken, schneller erfassen (nach „Gestalten“)

### S-062 Einfügen mit Verstand
Als Nutzer setze ich Text ein und bekomme die passende Karte: Zeilen werden eine Aufgabenliste, Links Linkkarten, Tabellen eine Tabellenkarte, Bilder Bildkarten.
Screens: board-karten
Acceptance:
- [unit] Mehrere kurze Zeilen (bis 60 Zeichen, keine Sätze) oder Zeilen mit Aufzählungszeichen, Nummern oder Kästchen („[x]“ ist abgehakt) werden Aufgaben; lange Absätze bleiben Text; nur Links (bis 20) werden Linkkarten; Zeilen mit Tabulatoren werden eine Tabelle.
- [self] ⌘V legt die passende Karte an, ein Schritt zum Widerrufen; mehrere Links werden mehrere Linkkarten.
- [self] Bearbeiten ▸ „Als Text einsetzen“ (⌥⇧⌘V) legt immer eine Textkarte an.
UX:
- Flow: ⌘V auf der Fläche → passende Karte, ausgewählt → ⌘Z widerruft; wer Text will: ⌥⇧⌘V
- Surface: inline auf der Fläche
- Words: „Als Text einsetzen“, Widerrufen „Einsetzen“
Status: done

### S-063 Automatisch anordnen und Hilfslinien
Als Nutzer richte ich eine Auswahl als Raster, Reihe oder Stapel aus, gleiche Abstände an und sehe beim Ziehen Hilfslinien.
Screens: board-karten
Acceptance:
- [unit] Raster, Reihe, Stapel, links/oben ausrichten, waagerecht/senkrecht verteilen ergeben die erwarteten Positionen; Einrasten findet Kanten und Mitten bis 6 Bildschirmpunkte entfernt.
- [self] Anordnen ist ein Schritt zum Widerrufen mit dem Namen der Anordnung; ein Rahmen nimmt seine Karten mit.
- [self] Beim Ziehen rastet die Karte an Kanten und Mitten anderer Karten ein, Hilfslinien zeigen es; ⌘ beim Ziehen schaltet das Einrasten ab.
UX:
- Flow: Auswahl → Anordnen ▸ Ausrichten ▸ … oder Kontextmenü → sofort angeordnet → ⌘Z widerruft
- Surface: Menü und Kontextmenü (Befehl auf die Auswahl); Hilfslinien inline beim Ziehen
- Words: „Ausrichten“, „Als Raster“, „In einer Reihe“, „Untereinander“, „Links ausrichten“, „Oben ausrichten“, „Waagerecht verteilen“, „Senkrecht verteilen“
Status: done

### S-064 Mindmap-Modus
Als Nutzer lege ich mit Tab eine Kind-Karte und mit Return eine Geschwister-Karte an; Pfeile und Anordnung kommen von selbst.
Screens: mindmap
Acceptance:
- [snap] Thema links, Gedanken rechts daneben, mittig zum Thema, mit Pfeilen in der Farbe des Themas; unten der Hinweis zu Tab, Return und ⌥↩.
- [self] „Neue Mindmap“ legt ein Thema an und schaltet den Modus ein; Tab legt eine Kind-Karte mit Pfeil an, Return eine Geschwister-Karte, beide gleich im Bearbeiten.
- [self] ⌥↩ beginnt eine neue Zeile; eine leer gelassene Karte verschwindet samt Pfeil, die Geschwister rücken zurück; ⌘Z nimmt eine Kind-Karte samt Pfeil zurück.
- [self] Ohne Mindmap-Modus legt Tab keine Karte an.
- [unit] Die Anordnung stellt Kinder rechts vom Elternteil untereinander, mittig zu ihm, ohne Überlappung.
UX:
- Flow: Karte ▸ Neue Mindmap oder Darstellung ▸ Mindmap-Modus (⌥⌘M) → tippen → Tab / Return → Esc beendet
- Surface: inline auf der Fläche, Hinweis unten
- Words: „Neue Mindmap“, „Mindmap-Modus“, Hinweis „Mindmap: Tab legt eine Kind-Karte an, Return eine Geschwister-Karte, ⌥↩ eine neue Zeile.“
Status: done

### S-065 Rahmen um Karten
Als Nutzer ziehe ich einen farbigen Rahmen um Karten; die Karten bewegen sich mit dem Rahmen.
Screens: rahmen-tabelle
Acceptance:
- [snap] Getönte, deckende Fläche mit Rand in der Farbe und Titel oben links; kein Schatten; liegt hinter den Karten.
- [self] „Neuer Rahmen“ (⌥⌘G) umschließt die Auswahl und liegt ganz hinten; Mitglieder sind die Karten ganz darin.
- [self] Fassen nur an Titelzeile oder Rand; innen wählt ein Auswahlrahmen die Karten, nicht den Rahmen; ziehen nimmt die Karten mit; ⌘Z legt alles zurück.
- [self] Rahmen löschen lässt die Karten liegen; der Titel lässt sich bearbeiten.
UX:
- Flow: Karten wählen → Karte ▸ Neuer Rahmen → Titel tippen → Rahmen am Titel ziehen
- Surface: inline auf der Fläche
- Words: „Rahmen“, „Neuer Rahmen“, Widerrufen „Neuer Rahmen“, „Titel bearbeiten“
Status: done

### S-066 Tabellen-Karte
Als Nutzer lege ich eine kleine Tabelle an; Spalten mit Zahlen bekommen eine Summe.
Screens: rahmen-tabelle
Acceptance:
- [snap] Kopfzeile, Linien zwischen Zeilen und Spalten, Zahlen rechtsbündig, fette Summenzeile.
- [unit] Zahlen wie „1.234,50 €“, „-3“, „12 %“ werden erkannt; die Summe behält Einheit und Nachkommastellen; Spalten mit Text bekommen keine Summe.
- [self] Eine Zeile mehr lässt die Karte wachsen und die Summe stimmt; ⌘Z nimmt sie zurück; eine leer gelassene neue Tabelle verschwindet.
UX:
- Flow: Karte ▸ Neue Tabelle → bearbeiten: eine Zeile pro Reihe, Tab trennt Spalten → Esc beendet
- Surface: inline auf der Fläche (Text in fester Breite beim Bearbeiten)
- Words: „Tabelle“, „Neue Tabelle“, „Summe“
Status: done

### S-067 Zeitstrahl-Karte
Als Nutzer trage ich Daten mit Text ein und sehe sie als Punkte auf einer Linie.
Screens: struktur, rahmen-tabelle
Acceptance:
- [snap] Punkte nach Datum verteilt, Beschriftung abwechselnd oben und unten, Datum in der Akzentfarbe.
- [unit] „15.12.“, „15.12.2026“, „2026-12-15“ und „15. Dez.“ / „15. Dezember 2026“ werden erkannt; Zeilen ohne Datum liegen zwischen ihren Nachbarn.
- [self] Der Zeitstrahl zeigt die Einträge; gelöscht heißt er im Papierkorb „Zeitstrahl“.
UX:
- Flow: Karte ▸ Neuer Zeitstrahl → eine Zeile pro Termin: Datum, dann Text → Esc beendet
- Surface: inline auf der Fläche
- Words: „Zeitstrahl“, „Neuer Zeitstrahl“
Status: done

### S-068 Kanban-Karte
Als Nutzer schiebe ich Aufgaben in einer Karte mit den Spalten „Offen / Läuft / Fertig“ per Ziehen weiter.
Screens: struktur
Acceptance:
- [snap] Drei Spalten mit Titel und Anzahl, Aufgaben als kleine Kärtchen.
- [self] Ziehen schiebt eine Aufgabe in eine andere Spalte, die Karte selbst bleibt liegen; Schritt „Aufgabe verschieben“; ⌘Z holt sie zurück.
- [self] Mehr Einträge lassen die Karte wachsen; Kopieren und Sicherung behalten den Inhalt.
- [unit] Text mit „# Spalte“ und Einträgen wird gelesen und unverändert zurückgeschrieben; Verschieben innerhalb und zwischen Spalten.
UX:
- Flow: Karte ▸ Neues Kanban → Aufgabe ziehen → loslassen in der Zielspalte; Bearbeiten: „# Spalte“ und eine Aufgabe pro Zeile
- Surface: inline auf der Fläche
- Words: „Kanban“, „Neues Kanban“, „Offen“, „Läuft“, „Fertig“, Widerrufen „Aufgabe verschieben“
Status: done

### S-069 Neues Board aus Vorlage
Als Nutzer lege ich ein Board aus einer fertigen Vorlage an: Reiseplanung, Wochenplan, Moodboard, Projekt, Mindmap.
Screens: vorlagen, struktur, rahmen-tabelle, mindmap
Acceptance:
- [snap] Dialog mit „Mitgeliefert“ (Symbol, Name, Beschreibung) und „Eigene Vorlagen“; leer erklärt ein Satz, wie man eine anlegt.
- [self] Jede der fünf Vorlagen legt ein neues Board an und öffnet es; die Karten passen in den Ausschnitt.
- [unit] Jede Vorlage enthält die versprochenen Karten; Daten im Zeitstrahl liegen in der Zukunft; die Tabelle rechnet.
UX:
- Flow: Ablage ▸ Neues Board aus Vorlage … (⌥⇧⌘N) → Vorlage wählen → „Erstellen“ oder Doppelklick → Board offen; Esc bricht ab
- Surface: Sheet (eine kurze Wahl, bevor es weitergeht)
- Words: „Neues Board aus Vorlage …“, „Mitgeliefert“, „Eigene Vorlagen“, „Erstellen“, „Vorlagen-Ordner zeigen“
Status: done

### S-070 Board als Vorlage sichern
Als Nutzer sichere ich ein eigenes Board als Vorlage und lege später neue Boards daraus an.
Screens: vorlagen
Acceptance:
- [self] Die Vorlage liegt als Datei „.pinnwerk-vorlage“ im Ordner „Vorlagen“ (im Test in einem eigenen Testordner); gleicher Name bekommt eine Zahl.
- [self] Aus der eigenen Vorlage entsteht ein neues Board mit denselben Karten, Bildern und Unterboards; Entfernen legt die Datei in den Papierkorb des Mac.
- [unit] Verknüpfungen nach außen fallen weg, „Unsortiert“ wird geleert; die Datei lässt sich lesen und wieder anlegen.
UX:
- Flow: Ablage ▸ Board als Vorlage sichern … → Hinweis mit Namen → später im Vorlagen-Dialog unter „Eigene Vorlagen“; Rechtsklick „Entfernen“
- Surface: Hinweis unten (keine Eingabe nötig; Name ist der Board-Name)
- Words: „Board als Vorlage sichern …“, „Eigene Vorlagen“, „Entfernen“
Status: done

### S-071 Schnell-Notiz von überall
Als Nutzer drücke ich ⌃⌥N in jeder App, tippe eine Notiz und sie landet in „Unsortiert“.
Screens: schnell-notiz
Acceptance:
- [snap] Kleines Fenster über allem mit Feld und Hinweis, wohin die Notiz geht; nur der Knopf zum Schließen.
- [self] Return legt die Notiz in „Unsortiert“ des gezeigten Boards und schließt; eine Adresse wird eine Linkkarte; leer wird nichts abgelegt; Esc schließt.
- [self] Testläufe melden kein globales Kürzel an.
- [manual] ⌃⌥N in einer anderen App öffnet das Fenster, ohne Pinnwerk nach vorne zu holen; Einstellungen ▸ Allgemein schaltet das Kürzel ab.
UX:
- Flow: ⌃⌥N (oder Ablage ▸ Schnell-Notiz) → tippen → Return legt ab, Hinweis „In „Unsortiert“ von „…“ gelegt“; Esc schließt
- Surface: Panel (Eingabe, die man in jeder App braucht, ohne die Arbeit zu verlassen)
- Words: „Schnell-Notiz“, „Was möchtest du festhalten?“
Status: done

### S-072 An Pinnwerk senden (Teilen-Menü)
Als Nutzer teile ich aus Safari, Fotos oder Finder direkt an Pinnwerk.
Screens: –
Acceptance:
- [self] Geteilter Link, Text und Bild landen in „Unsortiert“; das Bild wird als eigene Datei übernommen; die Ablage ist danach leer.
- [self] pinnwerk://note?text=… legt eine Notiz ab.
- [manual] „An Pinnwerk senden“ steht im Teilen-Menü (falls nicht: in den Systemeinstellungen unter Erweiterungen einschalten, Knopf in Einstellungen ▸ Allgemein); ein Link aus Safari wird eine Linkkarte.
UX:
- Flow: Teilen ▸ Pinnwerk → Pinnwerk zeigt „1 Karte in „Unsortiert“ gelegt“
- Surface: Teilen-Erweiterung des Systems, ohne eigenes Fenster
- Words: „An Pinnwerk senden …“
Status: done

### S-073 Kurzbefehle und Siri
Als Nutzer lege ich in der Kurzbefehle-App oder per Siri eine Notiz an oder öffne ein Board.
Screens: –
Acceptance:
- [self] „Notiz anlegen“ legt die Notiz in „Unsortiert“, mit Board dort; leer meldet einen Fehler.
- [self] „Board öffnen“ zeigt das Board; Kurzbefehle bieten alle Boards an, die Suche findet sie nach Namen.
- [manual] Die Aktionen stehen in der Kurzbefehle-App unter Pinnwerk; „Notiz in Pinnwerk anlegen“ funktioniert mit Siri.
UX:
- Flow: Kurzbefehle ▸ Pinnwerk ▸ Notiz anlegen / Board öffnen
- Surface: Kurzbefehle-App und Siri
- Words: „Notiz anlegen“, „Board öffnen“, „Pinnwerk ist noch nicht bereit. Versuche es gleich noch einmal.“
Status: done

---

## Abdeckung des Briefs

| Brief / Version 1 | Stories |
|---|---|
| 1 Boards, Seitenleiste | S-001 – S-004 |
| 2 Fläche, Zoom, Ausschnitt | S-005 – S-007 |
| 3 Textkarten | S-008 – S-012 |
| 4 Bildkarten | S-015 – S-017 |
| 5 Linkkarten, kein Netzwerk | S-018 – S-020 |
| 6 Auswahl, Kopieren, Einsetzen, Duplizieren | S-021, S-023, S-024 |
| 7 Rückgängig, Speichern | S-013, S-022 |
| 8 Menüs, Kürzel | S-025, S-026 |
| Qualität 500 Karten | S-014 |
| Sicherung | S-027, S-028 |
| Icon, Installation | S-029, S-030 |
| Ordnen (Phase 9) | S-031 – S-038 |
| Kreativ (Phase 10a) | S-039 – S-043 |
| Stifte (Phase 10b) | S-044 – S-046 |
| Vorschau und Audio (Phase 10c) | S-047 – S-049 |
| Planen (Phase 11) | S-050 – S-053 |
| Ordnen und Denken, schneller erfassen | S-062 – S-073 |

## Testdaten (Seed)
Die Snapshot-Seiten zeigen nur, was die Stories erlauben: Boards mit Namen,
Text-, Bild- und Linkkarten mit eigenem Titel, frei platziert und in der Größe
verändert. Ab Phase 9 Unterboards, Spalten, Fach „Unsortiert“; ab Phase 10a Notizzettel,
Kartenfarben, Pfeile und Boards mit Farbe und Symbol (Board „Wochenende am See“); ab Phase 10b
Striche mit allen drei Stiften (Kreis, Sonne, Wellen, Leuchtstift); ab Phase 10c eine Linkkarte
mit Vorschaubild, eine Audiokarte (erzeugter Ton) und eine Spotify-Karte; seit „Gestalten“
das Board „Ideenwand“ (Karo auf Hellblau, vier Formen, drei Sticker, Karten in Handschrift,
Serif und Mono) und ein Hintergrundbild auf „Lesestoff“; seit „Ordnen und Denken“ die Boards
„Projekt“, „Mindmap“ und „Reiseplanung“ aus den eingebauten Vorlagen. Keine Tags,
denn die kann man noch nicht anlegen.

## Später
Aufgabenlisten · Suche · Export als PDF oder Bild ·
Pfeile mit Beschriftung und Bogen · Teile von Strichen radieren · Formen erkennen · siehe docs/research/FUNKTIONSABGLEICH.md

## Dropped
- Konten und Anmeldung: Es gibt nur einen Nutzer.
- Synchronisation und Cloud: nur dieser Mac.
- Teilen und Zusammenarbeit: nur für mich.
- iPhone- oder iPad-App: nicht geplant.
- Bezahlfunktionen, App Store, Notarisierung: keine Veröffentlichung.
- Eingebetteter Spotify-Player: Spotify erlaubt das Abspielen nur im eigenen Player; die Karte steuert die Spotify-App.
