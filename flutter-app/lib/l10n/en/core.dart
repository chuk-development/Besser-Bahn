/// English for app-wide strings: settings for the language itself, common
/// words, and the text built in `lib/core/`, `lib/models/` and
/// `lib/providers/` (spoken labels, passenger rights, share texts, alerts,
/// enum labels). See `../l10n.dart` for how `tr()` uses it.
const Map<String, String> enCore = {
  'Sprache': 'Language',
  'Wie das Telefon': 'Same as phone',
  'Deutsch': 'German',
  'Englisch': 'English',

  // ---- core/a11y_labels.dart: screen reader sentences (#74) ----
  '1 Minute': '1 minute',
  '{n} Minuten': '{n} minutes',
  '1 Stunde': '1 hour',
  '{n} Stunden': '{n} hours',
  '{duration} Verspätung': '{duration} delay',
  'Gleis {platform}': 'Platform {platform}',
  'Gleis {platform}, geändert von Gleis {old}':
      'Platform {platform}, changed from platform {old}',
  '{amount} Euro': '{amount} euros',
  '{word} {time}': '{word} {time}',
  'Fällt aus': 'Cancelled',
  'Teilausfall, ein Halt entfällt': 'Partly cancelled, a stop is skipped',
  'von {origin} nach {destination}': 'from {origin} to {destination}',
  ', dann ': ', then ',
  'ab': 'departs',
  'an': 'arrives',
  'Dauer {duration}': 'Duration {duration}',
  'ohne Umstieg': 'direct',
  '1 Umstieg': '1 change',
  '{n} Umstiege': '{n} changes',
  'Auslastung {level}': 'Occupancy {level}',
  'Anschluss klappt zu {n} Prozent': 'Connection works {n} percent',
  'pünktlich zu {n} Prozent': 'on time {n} percent',
  'Fahrrad: {label}': 'Bike: {label}',
  'einzeln buchen spart {amount}': 'booking separately saves {amount}',
  '{line} aus {station}': '{line} from {station}',
  '{line} nach {station}': '{line} to {station}',
  'fällt aus': 'cancelled',
  'über {stations}': 'via {stations}',
  'Fährt jetzt ab': 'Departing now',
  'Abfahrt in {duration}': 'Departure in {duration}',
  'Ankunft jetzt': 'Arriving now',
  'Noch {duration} bis {destination}': '{duration} left to {destination}',
  '{n} Prozent der Fahrt geschafft': '{n} percent of the journey done',
  'Umstieg in {station} in {duration}': 'Change at {station} in {duration}',
  'Umstieg in {station}': 'Change at {station}',
  'Halt fällt aus': 'Stop cancelled',
  'Zusatzhalt': 'Extra stop',
  'Hält nur zum Aussteigen': 'Stops to set down only',
  'Hält nur zum Einsteigen': 'Stops to pick up only',

  // ---- core/disruption_rights.dart ----
  'Sparpreis: Zugbindung aufgehoben': 'Saver Fare: no longer train-specific',
  'Fernverkehrs-Ticket: anderer Zug, auch andere Strecke':
      'Long-distance ticket: another train, also another route',
  'Du darfst den nächsten Zug nehmen, auch ICE/IC und über eine andere Strecke. Nur reservierungspflichtige Züge (z. B. Nachtzüge) sind ausgenommen. Kein Aufpreis.':
      'You may take the next train, also ICE/IC and on another route. Only trains that need a reservation (e.g. night trains) are excluded. No extra charge.',
  'Nahverkehrs-Ticket: ICE/IC mit Erstattung':
      'Local ticket: ICE/IC with refund',
  'Du darfst einen ICE/IC nehmen, musst aber vorher die Fahrkarte oder den Aufpreis kaufen. Das Geld holst du dir über das Fahrgastrechte-Formular zurück.':
      'You may take an ICE/IC, but you must buy the ticket or the extra charge first. You get the money back with the passenger rights form.',
  'Heute ausnahmsweise erlaubt: ICE/IC oder Taxi. Ticket bzw. Taxi erst selbst zahlen, erstattet werden bis 120 €.':
      'Allowed today as an exception: ICE/IC or taxi. Pay for the ticket or taxi yourself first, up to €120 is refunded.',
  'Kein ICE/IC: dafür brauchst du ein eigenes Ticket, das nicht erstattet wird. Nimm den nächsten Nahverkehrszug.':
      'No ICE/IC: for that you need a separate ticket, which is not refunded. Take the next local train.',
  'Länder-Ticket / Schönes-Wochenende-Ticket':
      'Länder-Ticket / Schönes-Wochenende-Ticket',
  'Kein ICE/IC mit Erstattung, diese Tickets sind „stark ermäßigt“. Nimm den nächsten Nahverkehrszug.':
      'No ICE/IC with refund, these tickets are "heavily discounted". Take the next local train.',
  'Bis 120 € werden erstattet: die letzte Verbindung des Tages ist betroffen. Quittung aufheben.':
      'Up to €120 is refunded: the last connection of the day is affected. Keep the receipt.',
  'Bis 120 € werden erstattet: planmäßige Ankunft zwischen 0 und 5 Uhr, ≥60 Min Verspätung. Quittung aufheben.':
      'Up to €120 is refunded: scheduled arrival between midnight and 5 am, ≥60 min delay. Keep the receipt.',
  'Wird nicht erstattet, solange heute noch ein Zug fährt. Erst bei der letzten Verbindung des Tages oder Ankunft zwischen 0 und 5 Uhr mit ≥60 Min Verspätung.':
      'Not refunded while another train runs today. Only for the last connection of the day or an arrival between midnight and 5 am with ≥60 min delay.',

  // ---- core/passenger_rights.dart ----
  'Einzelticket': 'Single ticket',
  'Hin- und Rückfahrt': 'Return ticket',
  'Deutschlandticket': 'Deutschland-Ticket',
  'Andere Zeitkarte / Abo': 'Other season ticket / subscription',
  'Unbekannt': 'Unknown',
  'Nach den gespeicherten Reisedaten könnten Fahrgastrechte bestehen. Bitte prüfe die Angaben vor dem Einreichen. Dies ist keine Rechtsberatung.':
      'Based on the saved journey data, you may have passenger rights. Please check the details before you submit. This is not legal advice.',
  'Bei höherer Gewalt (z. B. Unwetter, Streik) kann die Entschädigung entfallen.':
      'In cases of force majeure (e.g. storms, strikes) there may be no compensation.',
  'War die Störung schon vor dem Kauf bekannt, besteht meist kein Anspruch.':
      'If the disruption was known before you bought the ticket, there is usually no claim.',
  'Bei Split-Tickets zählt jede Fahrkarte einzeln — pro Ticket prüfen.':
      'With split tickets each ticket counts on its own — check per ticket.',
  'Für Verbund- und Ländertickets ist oft nicht die DB zuständig.':
      'For regional transport association and Länder tickets, DB is often not responsible.',
  'Fahrgastrechte – Verspätung': 'Passenger rights – delay',
  'Datum: {date}': 'Date: {date}',
  'Züge: {trains}': 'Trains: {trains}',
  'Planmäßige Ankunft: {time}': 'Scheduled arrival: {time}',
  'Tatsächliche Ankunft: {time}': 'Actual arrival: {time}',
  'Verspätung: {n} Min': 'Delay: {n} min',
  'Anspruch: {n} % Entschädigung': 'Claim: {n} % compensation',

  // ---- core/recurring_trips.dart ----
  'Verbindung': 'Connection',
  'Täglich': 'Daily',
  'Werktags': 'Weekdays',
  'Am Wochenende': 'At the weekend',
  'Jeden {weekday}': 'Every {weekday}',
  'Mo': 'Mon',
  'Di': 'Tue',
  'Mi': 'Wed',
  'Do': 'Thu',
  'Fr': 'Fri',
  'Sa': 'Sat',
  'So': 'Sun',
  'Montag': 'Monday',
  'Dienstag': 'Tuesday',
  'Mittwoch': 'Wednesday',
  'Donnerstag': 'Thursday',
  'Freitag': 'Friday',
  'Samstag': 'Saturday',
  'Sonntag': 'Sunday',
  ' · Gleis {platform}': ' · Platform {platform}',
  'Fällt aus: {line} {time}': 'Cancelled: {line} {time}',
  'Deine Verbindung ab {origin} fällt heute aus. Tippe für Ersatz.':
      'Your connection from {origin} is cancelled today. Tap for alternatives.',
  'Gleiswechsel: {line} jetzt Gleis {platform}':
      'Platform change: {line} now platform {platform}',
  '{line} heute +{n} Min': '{line} today +{n} min',
  'In {n} Min: {line}': 'In {n} min: {line}',
  ' (heute {time})': ' (today {time})',
  'ab {origin} um {time}': 'from {origin} at {time}',
  '{line} {time} nicht im Fahrplan': '{line} {time} not in the timetable',
  'Heute keine passende Verbindung ab {origin} gefunden. Bitte prüfen.':
      'No matching connection from {origin} found today. Please check.',
  ' · Gleis {platform} (laut Plan)': ' · Platform {platform} (scheduled)',

  // ---- core/share_text.dart ----
  'Zug': 'Train',
  'Nach {direction}': 'To {direction}',
  ', Gleis {platform}': ', platform {platform}',
  'Ab {time} {station}': 'Dep {time} {station}',
  'An {time} {station}': 'Arr {time} {station}',
  'Verbindung ansehen: {link}': 'View connection: {link}',
  'Ziel': 'Destination',
  '🚆 Ich komme nach {destination}': '🚆 I am on my way to {destination}',
  'Ankunft ~{time}': 'Arrival ~{time}',
  '+{n} Min später als geplant': '+{n} min later than planned',
  'Live verfolgen: {link}': 'Follow live: {link}',

  // ---- core/indoor_nav/indoor_route.dart ----
  'Auf dem Bahnsteig': 'On the platform',
  'ca. {n} m': 'approx. {n} m',
  'geradeaus': 'straight on',
  'zur {name}{label}, runter auf {level}':
      'to the {name}{label}, down to {level}',
  'zur {name}{label}, hoch auf {level}': 'to the {name}{label}, up to {level}',
  'zu {target}': 'to {target}',
  'deinem Gleis': 'your platform',
  'nach vorne (Zugspitze)': 'forwards (front of the train)',
  'nach hinten (Zugende)': 'backwards (rear of the train)',
  'Aufzug': 'Lift',
  'Rolltreppe': 'Escalator',
  'Treppe': 'Stairs',
  'EG': 'Ground floor',
  'Ebene −{n}': 'Level −{n}',
  'OG {n}': 'Floor {n}',

  // ---- core/lift_outage_transfer.dart (#73) ----
  'mit Aufzugsausfall unter {n} min knapp':
      'tight with the lift out of order, under {n} min',
  'Verbindung mit mehr Umstiegszeit suchen':
      'Search a connection with more change time',
  'Anderen Umsteigebahnhof suchen': 'Search another change station',
  'Ohne Umstieg in {station}': 'Without a change at {station}',
  'Ohne Umstieg in {station} · {n} ausgeblendet':
      'Without a change at {station} · {n} hidden',
  'Aufheben': 'Clear',
  'Alle Verbindungen hier steigen in {station} um. Später suchen oder den Filter aufheben.':
      'All connections here change at {station}. Search later or clear the filter.',

  // ---- core: missed connection, offline package, stop poles ----
  'Anschluss verpasst': 'Connection missed',
  'Zug verpasst': 'Train missed',
  'Reiseplan': 'Journey plan',
  'Wagenreihung': 'Coach sequence',
  'Bahnhofskarten': 'Station maps',
  'Kartenkacheln': 'Map tiles',
  'Ticket': 'Ticket',
  'Nicht geladen': 'Not downloaded',
  'Lädt…': 'Loading…',
  'Fehlgeschlagen': 'Failed',
  'Unvollständig': 'Incomplete',
  'Veraltet': 'Out of date',
  'Offline verfügbar': 'Available offline',
  'gerade eben': 'just now',
  'vor {n} min': '{n} min ago',
  'vor {n} h': '{n} h ago',
  'vor {n} d': '{n} d ago',
  'Richtung {directions}': 'Towards {directions}',

  // ---- core: errors translated when shown (BackupError, PdfTextException) --
  'Ohne Passwort geht es nicht.': 'A password is required.',
  'Die Datei ist keine Besser-Bahn-Sicherung.':
      'This file is not a Besser Bahn backup.',
  'Die Sicherung ist beschädigt.': 'The backup is damaged.',
  'Falsches Passwort — oder die Datei ist beschädigt.':
      'Wrong password — or the file is damaged.',
  'Das ist keine PDF-Datei.': 'This is not a PDF file.',
  'Die PDF ist verschlüsselt und kann nicht gelesen werden.':
      'The PDF is encrypted and cannot be read.',
  'Die PDF enthält keinen lesbaren Text (vielleicht ein Scan oder Foto).':
      'The PDF contains no readable text (maybe a scan or photo).',

  // ---- models: account, ticket, journey, station ----
  'Herr': 'Mr',
  'Frau': 'Ms',
  'Silber': 'Silver',
  'Gold': 'Gold',
  'Platin': 'Platinum',
  'Blau': 'Blue',
  '{n}× {type}': '{n}× {type}',
  'Reisende:r': 'traveller',
  'Erwachsene:r': 'adult',
  'Jugendliche:r': 'young person',
  'Kind': 'Child',
  'Senior:in': 'senior',
  'Wagen {coach}': 'Coach {coach}',
  ' · Platz {seat}': ' · Seat {seat}',
  'Wagen {coach}, Platz {seat}': 'Coach {coach}, seat {seat}',
  'FÄHRE': 'FERRY',
  'ZUG': 'TRAIN',
  'Keine Daten': 'No data',
  'Gering': 'Low',
  'Mittel': 'Medium',
  'Hoch': 'High',
  'Sehr hoch': 'Very high',
  'Geringe Auslastung erwartet': 'Low occupancy expected',
  'Mittlere Auslastung erwartet': 'Medium occupancy expected',
  'Hohe Auslastung erwartet': 'High occupancy expected',
  'Sehr hohe Auslastung erwartet': 'Very high occupancy expected',
  'Sitzplatzreservierung empfohlen': 'Seat reservation recommended',
  'Rad: keine Stellplätze': 'Bike: no spaces',
  'Rad: Reservierung nötig': 'Bike: reservation needed',
  'Rad: begrenzt möglich': 'Bike: limited',
  'Rad: Sperrzeiten': 'Bike: restricted hours',
  'keine Stellplätze frei': 'no spaces left',
  'reservierungspflichtig': 'reservation required',
  'begrenzt möglich': 'limited',
  'Sperrzeiten beachten': 'mind the restricted hours',
  'Fahrradmitnahme: {details}': 'Bikes: {details}',
  '1 Reisende·r': '1 traveller',
  '{n} Reisende': '{n} travellers',
  '1. Kl.': '1st cl.',
  '2. Kl.': '2nd cl.',
  '  ·  frei in Wagen {coaches}': '  ·  free in coach {coaches}',
  'Haltestelle': 'Stop',
  'Adresse': 'Address',
  'Ort': 'Place',

  // ---- models: enum labels (key = the enum's labelDe) ----
  // TravelerType
  'Person': 'Person',
  '27–64 Jahre': '27–64 years',
  'ab 65 Jahre': '65 years and over',
  '15–26 Jahre': '15–26 years',
  '6–14 Jahre': '6–14 years',
  '0–5 Jahre': '0–5 years',
  'Fahrrad': 'Bike',
  'Hund': 'Dog',
  // Reduction / BahnCardType
  'Keine': 'None',
  'BahnCard 25 · 2. Kl.': 'BahnCard 25 · 2nd cl.',
  'BahnCard 25 · 1. Kl.': 'BahnCard 25 · 1st cl.',
  'BahnCard 50 · 2. Kl.': 'BahnCard 50 · 2nd cl.',
  'BahnCard 50 · 1. Kl.': 'BahnCard 50 · 1st cl.',
  'BahnCard 100 · 2. Kl.': 'BahnCard 100 · 2nd cl.',
  'BahnCard 100 · 1. Kl.': 'BahnCard 100 · 1st cl.',
  'BahnCard Business 25 · 2. Kl.': 'BahnCard Business 25 · 2nd cl.',
  'BahnCard Business 25 · 1. Kl.': 'BahnCard Business 25 · 1st cl.',
  'BahnCard Business 50 · 2. Kl.': 'BahnCard Business 50 · 2nd cl.',
  'BahnCard Business 50 · 1. Kl.': 'BahnCard Business 50 · 1st cl.',
  'CH-General-Abo · 2. Kl.': 'Swiss GA travelcard · 2nd cl.',
  'CH-General-Abo · 1. Kl.': 'Swiss GA travelcard · 1st cl.',
  'HalbtaxAbo (CH)': 'Half Fare travelcard (CH)',
  'Vorteilscard (AT)': 'Vorteilscard (AT)',
  'NL-40 %': 'NL-40 %',
  'NL-100 %': 'NL-100 %',
  'KlimaTicket (AT)': 'KlimaTicket (AT)',
  'BahnCard 25 (2. Kl)': 'BahnCard 25 (2nd cl.)',
  'BahnCard 25 (1. Kl)': 'BahnCard 25 (1st cl.)',
  'BahnCard 50 (2. Kl)': 'BahnCard 50 (2nd cl.)',
  'BahnCard 50 (1. Kl)': 'BahnCard 50 (1st cl.)',
  // SbaOption
  'Keiner': 'None',
  'Schwerbehinderung, ohne Rollstuhlplatz':
      'Severe disability, without wheelchair space',
  'Schwerbehinderung, mit Rollstuhlplatz':
      'Severe disability, with wheelchair space',
  'Begleitperson, ohne Rollstuhlplatz': 'Companion, without wheelchair space',
  'Begleitperson, mit Rollstuhlplatz': 'Companion, with wheelchair space',
  // TrwlVisibility
  'Öffentlich': 'Public',
  'Nicht gelistet': 'Unlisted',
  'Nur Follower': 'Followers only',
  'Privat': 'Private',
  'Angemeldete': 'Signed-in users',
  // TransferProfile
  'Schnell': 'Fast',
  'Du kennst die Bahnhöfe und gehst zügig.':
      'You know the stations and walk fast.',
  'Normal': 'Normal',
  'Standard — wie die Bahn plant.': 'Standard — as DB plans it.',
  'Mit Gepäck': 'With luggage',
  'Koffer, Treppen kosten Zeit.': 'Suitcases, stairs take time.',
  'Mit Kind': 'With a child',
  'Kinderwagen, kleine Schritte, Aufzüge.': 'Pram, small steps, lifts.',
  'Mit Fahrrad': 'With a bike',
  'Aufzug oder Rampe statt Treppe.': 'Lift or ramp instead of stairs.',
  'Barrierearm': 'Step-free',
  'Nur Aufzüge und Rampen.': 'Only lifts and ramps.',
  'Mehr Zeit': 'More time',
  'Umsteigen darf nicht hetzen.': 'No rushing when you change.',
  // ProductCategory (providers/journey_search_provider.dart)
  'Fernverkehr': 'Long-distance trains',
  'Regional': 'Regional',
  'S-Bahn': 'S-Bahn',
  'U-Bahn': 'U-Bahn',
  'Tram': 'Tram',
  'Bus & Fähre': 'Bus & ferry',

  // ---- providers: errors, notifications, Live alerts ----
  'Sitzung abgelaufen – bitte neu anmelden.':
      'Session expired – please sign in again.',
  'Anmeldung abgebrochen': 'Sign-in cancelled',
  'Anmeldung fehlgeschlagen': 'Sign-in failed',
  'Aktualisieren fehlgeschlagen: {error}': 'Refresh failed: {error}',
  'Aktualisieren fehlgeschlagen': 'Refresh failed',
  'Die Bahn hat zu diesem Auftrag kein lesbares Ticket geliefert.':
      'DB sent no readable ticket for this order.',
  'Dieses Ticket gehört nicht mehr zum Auftrag.':
      'This ticket is no longer part of the order.',
  'Live-Reisebegleitung aktiv': 'Live journey companion on',
  'Ausstieg und Reiseverlauf werden im Hintergrund erkannt.':
      'Your stop and journey progress are detected in the background.',
  'Fehler: {error}': 'Error: {error}',
  'Fehler beim Laden: {error}': 'Error while loading: {error}',
  'Start und Ziel eingeben.': 'Enter a start and a destination.',
  'Startstation nicht gefunden.': 'Start station not found.',
  'Zielstation nicht gefunden.': 'Destination station not found.',
  '{line} ab {station}': '{line} from {station}',
  '{line} an {station}': '{line} at {station}',
  'Anschluss': 'Connection',
  'Fahrt fällt aus': 'Trip cancelled',
  '{line} entfällt an {station}.': '{line} is cancelled at {station}.',
  '+{n} Min: {what}': '+{n} min: {what}',
  'Neu: {time}.': 'New: {time}.',
  'Verspätung +{n} Min.': 'Delay +{n} min.',
  '⚠️ Gleiswechsel: {station}': '⚠️ Platform change: {station}',
  'Jetzt Gleis {platform} (statt {planned}).':
      'Now platform {platform} (not {planned}).',
  'Anschluss gefährdet: {line}': 'Connection at risk: {line}',
  'In {station} {n} Min zu spät — Anschluss könnte weg sein.':
      '{n} min late at {station} — the connection may be gone.',
  'Knapper Umstieg: {line}': 'Tight change: {line}',
  ' (Profil „{profile}")': ' (profile "{profile}")',
  'Nur {n} Min in {station}{why} · ab {time}, beeil dich.':
      'Only {n} min at {station}{why} · departs {time}, hurry.',
  'Fernzug': 'Long-distance train',
  '✅ Zugbindung aufgehoben': '✅ No longer train-specific',
  '{line} fällt aus — bei Sparpreis darfst du jetzt beliebige Züge zum Ziel nehmen.':
      '{line} is cancelled — with a Saver Fare you may now take any train to your destination.',
  '{line} +{n} Min — bei Sparpreis ist die Zugbindung aufgehoben, nimm den nächsten passenden Zug.':
      '{line} +{n} min — a Saver Fare is no longer train-specific, take the next suitable train.',
  '{line} hält nicht in {station}': '{line} does not stop at {station}',
  'Anschluss {line} in {station} weg': 'Connection {line} at {station} missed',
  'Alternativen ab {station} suchen?': 'Search alternatives from {station}?',
  'den nächsten Zug': 'the next train',
  'Nimm {train}': 'Take {train}',
  ' Gl. {platform}': ' Pl. {platform}',
  ' → an {time}': ' → arr {time}',
  ' (1 Umstieg)': ' (1 change)',
  ' ({n} Umstiege)': ' ({n} changes)',
  'Analyse wird vorbereitet…': 'Preparing the analysis…',
  'Split-Ticket {amount} € günstiger ({percent}%)':
      'Split ticket €{amount} cheaper ({percent}%)',
  'Kein günstigeres Split-Ticket – Direktpreis bleibt am besten.':
      'No cheaper split ticket – the direct price is still the best.',
  'Karte konnte nicht geladen werden ({error}).':
      'Could not load the map ({error}).',
  'dein Halt (laut Fahrplan)': 'your stop (timetable)',
  'vermutlich dein Halt (Fahrtrichtung)':
      'probably your stop (direction of travel)',
  'mit Wartehäuschen': 'with shelter',
  'Ab {hub} ist {destination} um {time} nicht erreichbar. Späteren Termin wählen.':
      'From {hub} you cannot reach {destination} by {time}. Choose a later time.',
  'Träwelling-Verbindung erneuern: die App braucht jetzt einzelne Berechtigungen. Bitte neu verbinden.':
      'Renew the Träwelling connection: the app now needs individual permissions. Please connect again.',
  'Nicht gefunden. Für Busse/Straßenbahnen wähle eine Haltestelle aus.':
      'Not found. For buses/trams, choose a stop.',
  'An dieser Haltestelle nicht gefunden. Prüfe die Nummer.':
      'Not found at this stop. Check the number.',
};
