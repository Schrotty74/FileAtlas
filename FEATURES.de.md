# FileAtlas – Funktionsübersicht

[English](FEATURES.md)

Diese Seite beschreibt die stabilen Funktionen ausführlich. Installation und tägliche Nutzung erklären das [deutsche Handbuch (PDF)](output/pdf/FileAtlas-Handbuch.pdf) und das [englische Manual (PDF)](output/pdf/FileAtlas-Manual-EN.pdf).

## Indizierung und Navigation

- Indiziert mehrere ausgewählte Ordner rekursiv mit Live-Fortschritt.
- Scannt auf Wunsch automatisch neu, wenn sich Dateien ändern. Der Schalter in den Scan-Einstellungen ist zunächst aus.
- Scannt den gewählten Ort über die Werkzeugleiste oder das Menü neu, alle Orte über die Scan-Einstellungen. Ein laufender Scan lässt sich abbrechen. Danach zeigt FileAtlas, wie viele Ordner nicht verfügbar waren oder wegen fehlender Rechte übersprungen wurden.
- Behält den Zugriff auf ausgewählte Ordner über App-Neustarts hinweg mit Security-Scoped Bookmarks.
- Bietet neu anordenbare Spalten für Name, Typ, Status, Tags, Größe und Geändert, sortierbar nach Name, Typ, Größe und Geändert, sowie kompakte, normale und große Zeilenhöhen.
- Bietet eine kompakte Listenansicht und eine Tabellenansicht, QuickLook mit der Leertaste sowie eine Inline-Vorschau im Detailbereich.
- Durchsucht Namen, Endungen und Größen, einschließlich Abfragen wie `> 10 MB` und `< 500 KB`.
- Durchsucht den gewählten Ort oder mit **Alle Ordner durchsuchen** sämtliche gespeicherten Orte.
- Filtert nach Änderungsdatum oder Tag und zeigt auf Wunsch nur Duplikate.
- Speichert Filter mit Ein- und Ausschlusslisten und unterstützt ignorierte Ordner, Bundle-Erkennung, Endungs-Whitelists und Unterordneranzeige ohne die Oberfläche zu blockieren.
- Hält mehrere Filtersets gleichzeitig aktiv, zum Beispiel für jeden Ordner ein eigenes. Filtersets für denselben Ordner ergänzen sich: Eines für Videos und eines für Bilder zeigen beides. Filtersets, die nur etwas ausblenden oder die Größe begrenzen, gelten immer.
- Bietet einen manuell verwalteten Schnellzugriff auf die fünf zuletzt gescannten Ordner.
- Zeigt gespeicherte Orte in der Seitenleiste als Ordnerbaum, mit Dateianzahl und Größe je Ordner.
- Öffnet Dateien über das Kontextmenü, zeigt sie im Finder oder kopiert ihren Pfad.

## Analyse und Vergleich

- Erkennt Duplikate über Größengruppierung und SHA-256-Inhaltshashes. Vergleiche bleiben standardmäßig innerhalb jedes gespeicherten Orts; ein ortsübergreifender Vergleich ist optional. Auf Mac-formatierten Laufwerken (APFS und Mac OS Extended) liest FileAtlas bei weiteren Scans nur neue und geänderte Dateien; auf anderen, zum Beispiel exFAT, liest es sie jedes Mal neu. Die gelbe Markierung in der Liste lässt sich einschalten.
- Behält pro Ort die zwei neuesten automatischen JSON-Snapshots, vergleicht den neuesten mit dem aktuellen Scan und fasst Änderungen nach einem weiteren Scan zusammen. Manuell gespeicherte Snapshots bleiben separat verfügbar.
- Vergleicht zwei Ordner direkt und zeigt, welche Dateien in beiden oder nur in einem davon liegen. Verglichen werden Namen und Pfade, nicht die Inhalte.
- Öffnet ein separates, größenveränderbares Fenster für die Speicheranalyse mit Dateityp-Karte, den größten indizierten Einträgen, Duplikatspeicher und Statushinweisen für nicht verfügbare Orte, fehlende Backup-Ziele und fällige Backups.
- Gruppiert lokal ähnliche Bilder mit Apples Vision-Feature-Prints auf dem Gerät in einer begrenzten Auswahl von bis zu 250 Bildern. Bilder werden niemals hochgeladen.

## Organisation und Automatisierung

- Fügt vordefinierte oder eigene farbcodierte Tags hinzu, einschließlich endungsbasierter Tags über alle gespeicherten Orte.
- Bietet Smart Collections für Dateityp, Größe, letzte Änderungen, Duplikate, maximale Größe, Tags, Orte und ausgeschlossene Dateitypen.
- Bietet Regeln für Dateityp, Mindestgröße und Dateialter mit Benachrichtigungen beim Scan und optionaler Aufnahme in die Aufräumwarteschlange.
- Wendet alle Regeln jederzeit auf den aktuellen Scan an, über **Regeln jetzt ausführen** in den Einstellungen.
- Verwendet eine prüfbare Aufräumwarteschlange; ausgewählte Elemente werden erst nach Bestätigung in den macOS-Papierkorb verschoben.
- Behält auf Wunsch eine Kopie einer doppelten Datei und legt die übrigen mit einem einzigen Befehl im Kontextmenü in die Aufräumwarteschlange.
- Benennt Stapel sicher mit Vorschau, Präfix, Suffix, optionaler fortlaufender Nummerierung, Kollisionsprüfung und ausdrücklicher Bestätigung um.
- Kennzeichnet gespeicherte Orte als nicht verfügbar, wenn ein Laufwerk oder Ordner momentan nicht erreichbar ist. Orte, die beim Start fehlen, bleiben gespeichert und erscheinen wieder, wenn FileAtlas sie bei einem späteren Start findet.

## Backups und Wiederherstellung

- Erstellt Index-Backups als JSON-Metadatenexport, vollständige ZIP-Backups, inkrementelle ZIP-Backups nach einer ersten Vollsicherung oder ZIP-Backups ausgewählter Dateien und Ordner.
- Sichert einen einzelnen Ordner direkt über sein Kontextmenü in der Seitenleiste.
- Unterstützt optionale ZIP-Komprimierung, AES-256-Verschlüsselung mit im Schlüsselbund gespeicherten Passwörtern und optionale SHA-256-Manifeste.
- Prüft Archiv-Inhalte, validiert ZIP-Struktur und optionale SHA-256-Manifestinhalte und stellt ausgewählte archivierte Einträge wieder her. Vor dem Ersetzen vorhandener Dateien fragt FileAtlas nach. Passwortgeschützte Archive entpackst du mit einer App, die AES-verschlüsselte ZIP-Dateien unterstützt, zum Beispiel Keka.
- Plant Backups je Ort als Aus, Täglich oder Wöchentlich. Fällige Backups laufen nur während FileAtlas geöffnet ist oder beim Start; die App ist kein Hintergrunddienst.
- Führt einen Backup-Verlauf je Ort und kann die letzten 3, 5 oder 10 FileAtlas-Archive behalten oder alle Archive aufbewahren.

## Export, Oberfläche und Einstellungen

- Exportiert Scan-Daten als Excel (`.xlsx`), PDF oder CSV. CSV verwendet UTF-8 mit BOM und Semikolon-Trennung; XLSX wird ohne externe Bibliothek erzeugt.
- Exportiert alle Einträge oder nur die sichtbaren. Snapshot-Vergleiche lassen sich in denselben drei Formaten exportieren.
- Zeigt App-Bundle-Metadaten wie Name, Version, Entwickler und Bundle-Kennung im Detailbereich.
- Bietet unabhängige Darstellungsmodi Hell, Dunkel und System sowie die Themes Midnight Teal, Retro, Graphite Lime, Herbst, Winter und Glas.
- Das Glas-Theme verwendet einen vollflächigen transparenten AppKit-Hintergrund; die Seitenleiste fügt keine separate Materialebene hinzu.
- Ein Regler für die Transparenz des Glas-Themes (Einstellungen > Darstellung) reicht von durchsichtig bis deckend und zeigt den Wert in Prozent an. Er wirkt nicht, solange in macOS „Transparenz reduzieren“ eingeschaltet ist.
- Knöpfe verwenden in allen Themes den Glas-Stil des Systems, ab macOS 27 mit dessen zusätzlichen Effekten.
- Bietet optionale Tooltips, eine Reduce-Motion-Einstellung mit Beachtung der macOS-Bedienungshilfen und optionales Scannen beim App-Start.
- Verwendet standardmäßig die Systemsprache und bietet Deutsch und Englisch. Die DACH-Sprachregel wählt Deutsch für `de_AT`, `de_DE` und `de_CH`.
- Enthält ein Einstellungsfenster mit Seitenleistennavigation, Darstellungsoptionen, Cache-Leerung, Umschalter für generische Icons sowie einem Info-&-Kontakt-Bereich.
- Kopiert Einstellungen, Filtersets, Orte und Scans zwischen Final und Beta auf demselben Mac.
- Sichert alle Einstellungen in einer JSON-Datei und importiert sie wieder. Dateien, Scans, Backup-Verlauf und Passwörter sind nicht enthalten, Ordnerpfade schon.
- Sichert alle oder einzelne Filtersets getrennt. Beim Import bleiben die anderen Filtersets erhalten.

## KI-Agenten (MCP)

- Enthält einen MCP-Server, über den Claude, Codex, Antigravity und andere KI-Apps Fragen zu gespeicherten Scans beantworten: gescannte Ordner, Duplikate, Speicherbelegung und Änderungen zwischen zwei Scans.
- Erlaubt nur Lesezugriff. macOS sperrt dem Server das Schreiben von Dateien, den Netzwerkzugriff und den Start anderer Programme.
- Kopiert die fertigen Einrichtungsbefehle unter **Einstellungen → KI-Agenten (MCP)**. FileAtlas ändert die Einstellungen anderer Apps nicht und muss bei einer Abfrage nicht geöffnet sein.
- Gibt Datei- und Ordnernamen, Pfade, Größen und Datumsangaben an die verwendete KI-App weiter, bei Cloud-Diensten auch an deren Anbieter. Dateiinhalte werden nicht gelesen. Einrichtung und Beispiele stehen in der [MCP-Anleitung](MCP.de.md).

## Datenschutz und Sicherheit

- Verwendet ausschließlich Apple-Frameworks und keine Drittanbieter-Abhängigkeiten.
- Speichert Scan-Daten und Einstellungen lokal auf dem Mac.
- Die optionale Startpruefung kann fuer nur Final oder Beta und Final aktiviert werden; ein sichtbarer Hinweis oeffnet ein gefundenes Release erst nach einem Klick.
- Bei aktivem Filterset zeigen Ortszeilen die passenden Dateien aus der gesamten Indexanzahl und nennen den angewendeten Filter.
- „Zuletzt zwischengespeicherte Ordner wiederherstellen“ zeigt beim Start sofort den zuletzt gespeicherten lokalen Index ohne automatischen erneuten Scan. Aktive Filtersets lassen sich nach einem Neustart auf Wunsch ebenfalls wiederherstellen.
- Bietet Handbuch und KI-Hilfe jederzeit über das KI-Symbol (Sterne) oben links und das Menü „Hilfe“.
- Zeigt die Startseite nur ohne gespeicherte Orte, zuletzt verwendete Orte und indizierte Einträge. Die KI-Hilfe kopiert eine feste, datensparsame Frage mit einem öffentlichen Handbuch-Link und öffnet den gewählten Dienst erst nach einem Klick; lokale Dateidaten werden nie automatisch übertragen.
- Veröffentlicht und benötigt keine privaten Daten, API-Keys, Zertifikate, Konten, Analysedienste oder Cloud-Synchronisation.
