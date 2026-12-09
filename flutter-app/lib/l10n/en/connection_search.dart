/// English for the connection search area (`screens/connection_search/`),
/// see `../l10n.dart` (#125).
const Map<String, String> enConnectionSearch = {
  // bike filter
  'Nur mit Rad': 'Bike only',
  '1 Verbindung ohne Radmitnahme ausgeblendet':
      '1 connection without bike space hidden',
  '{n} Verbindungen ohne Radmitnahme ausgeblendet':
      '{n} connections without bike space hidden',
  'Anzeigen': 'Show',
  'Keine Verbindung nimmt dein Fahrrad mit — 1 Verbindung ohne Radmitnahme ausgeblendet.':
      'No connection takes your bike — 1 connection without bike space hidden.',
  'Keine Verbindung nimmt dein Fahrrad mit — {n} Verbindungen ohne Radmitnahme ausgeblendet.':
      'No connection takes your bike — {n} connections without bike space hidden.',
  'Trotzdem anzeigen': 'Show anyway',
  // earlier onward hint
  'Zug': 'Train',
  'gebuchter Zug': 'booked train',
  '{train} {time}{platform} statt {booked} {bookedTime}{arr}.':
      '{train} {time}{platform} instead of {booked} {bookedTime}{arr}.',
  'Gl. {platform}': 'Pl. {platform}',
  'an {time}': 'arr. {time}',
  'Anschluss': 'Connection',
  'Du wartest dann {min} min in {station} auf {train} statt hier. Anschluss bleibt gleich.':
      'You then wait {min} min in {station} for {train} instead of here. Your connection stays the same.',
  'Du bist {min} min früher da.': 'You arrive {min} min earlier.',
  'Früher weiter nach {station}': 'Go on earlier to {station}',
  'Nehmen': 'Take',
  // exit side
  'Einstieg rechts': 'Board on the right',
  'Einstieg links': 'Board on the left',
  'Ausstieg rechts': 'Exit on the right',
  'Ausstieg links': 'Exit on the left',
  'rechts': 'right',
  'links': 'left',
  // journey card
  'Reise teilen': 'Share journey',
  'Reise entfernen': 'Remove journey',
  'Reise lässt sich nicht teilen.': 'This journey cannot be shared.',
  'Bahn-Reise': 'Train journey',
  'Einzeln buchen spart {price}': 'Booking separately saves {price}',
  'Teilausfall — Halt entfällt': 'Partly cancelled — stop skipped',
  'Fällt aus': 'Cancelled',
  // best price calendar
  'Bestpreis-Kalender': 'Best price calendar',
  'Mo': 'Mon',
  'Di': 'Tue',
  'Mi': 'Wed',
  'Do': 'Thu',
  'Fr': 'Fri',
  'Sa': 'Sat',
  'So': 'Sun',
  'günstig': 'cheap',
  'teuer': 'dear',
  'Weitere 4 Wochen': '4 more weeks',
  'Nochmal': 'Try again',
  'Die Bahn bremst gerade (zu viele Anfragen). Gezeigt ist, was schon geladen ist. In ein paar Minuten nochmal versuchen.':
      'DB is slowing us down right now (too many requests). This is what has loaded so far. Try again in a few minutes.',
  'Tage ohne Preis zeigen „–“.': 'Days without a price show “–”.',
  'Lade Preise … {done}/{total}': 'Loading prices … {done}/{total}',
  '1 Tag ohne Antwort.': '1 day without an answer.',
  '{n} Tage ohne Antwort.': '{n} days without an answer.',
  'Günstigster Tag: {day} · {price}': 'Cheapest day: {day} · {price}',
  'kein Preis': 'no price',
  // best price
  'Bestpreis': 'Best price',
  'Kalender: Bestpreis pro Tag': 'Calendar: best price per day',
  'Tag zurück': 'Previous day',
  'Tag vor': 'Next day',
  'Für diesen Tag gibt es keine Preise.': 'There are no prices for this day.',
  'Für diesen Tag nennt die Bahn keine Preise — die Verbindungen stehen aber unten.':
      'DB gives no prices for this day — but the connections are below.',
  'Teilpreis': 'Partial price',
  '{n} Verb.': '{n} conn.',
  // leg alternatives
  'Weitere Abfahrten': 'More departures',
  'Nicht verfügbar.': 'Not available.',
  'Konnte nicht laden.': 'Could not load.',
  'Fahrt ersetzen': 'Replace train',
  'Diese Abfahrt in die Reise übernehmen': 'Use this departure in the journey',
  'Zugdetails öffnen': 'Open train details',
  'Fahrtverlauf, Karte, Wagenreihung': 'Route, map, coach sequence',
  'Keine weiteren Abfahrten.': 'No more departures.',
  'Mehr anzeigen': 'Show more',
  // leg switcher
  '{min} Min': '{min} min',
  '{h} Std': '{h} h',
  'nur {min} min': 'only {min} min',
  'Anschluss in {station} evtl. nicht erreichbar':
      'Connection in {station} may be missed',
  'Anschluss evtl. nicht erreichbar': 'Connection may be missed',
  'Knapper Anschluss': 'Tight connection',
  'für „{profile}"': 'for “{profile}”',
  'Wenn der Anschluss platzt: {duration} später am Ziel{arr}.':
      'If you miss the connection: {duration} later at your destination{arr}.',
  'Nächster erreichbarer Zug: {train}': 'Next train you can catch: {train}',
  'kurz|ab {time}': 'dep. {time}',
  'Anschluss in {station} gefährdet': 'Connection in {station} at risk',
  'Anschluss gefährdet': 'Connection at risk',
  'Früher aussteigen bringt hier nichts — keine Route ist schneller als der nächste Zug.':
      'Getting off earlier does not help here — no route is faster than the next train.',
  'Aussteigen in {station} · an {time}': 'Get off at {station} · arr. {time}',
  'Weiter mit {train} · {duration} Umstieg':
      'On with {train} · {duration} change',
  'direkt': 'direct',
  '{n}× umsteigen': '{n} changes',
  'Am Ziel {time} — {duration} früher als der nächste Zug':
      'At destination {time} — {duration} earlier than the next train',
  'Frühere Abfahrt': 'Earlier departure',
  'Spätere Abfahrt': 'Later departure',
  'Diese Abfahrt': 'This departure',
  'Block wischen für andere': 'Swipe the block for others',
  'Wechseln': 'Switch',
  'Suche frühere Ausstiege…': 'Looking for earlier exits…',
  'Früher aussteigen prüfen': 'Check getting off earlier',
  'Frühere Ausstiege konnten nicht geprüft werden.':
      'Could not check earlier exits.',
  'Erneut': 'Retry',
  'Oder früher aussteigen': 'Or get off earlier',
  'Weiterfahrt': 'Onward train',
  'Route übernehmen': 'Use this route',
  // travellers sheet
  'Reisende & Klasse': 'Travellers & class',
  'Schließen': 'Close',
  '2. Klasse': '2nd class',
  '1. Klasse': '1st class',
  'Regionalverkehr inklusive': 'Local trains included',
  'Person': 'Person',
  'Fahrrad': 'Bike',
  'Hund': 'Dog',
  'Übernehmen': 'Apply',
  'Entfernen': 'Remove',
  'Alter': 'Age',
  'Alter verringern': 'Decrease age',
  'Alter erhöhen': 'Increase age',
  'Schwerbehindertenausweis': 'Disability pass',
  'Weitere Ermäßigungen': 'Other discounts',
  // search options
  'Beliebig': 'Any',
  'Direkt': 'Direct',
  'Max. 1': 'Max. 1',
  'Max. {n}': 'Max. {n}',
  'Profil „{profile}" — ohne eigenen Mindestwert, die Bahn plant den Umstieg.':
      'Profile “{profile}” — no minimum of its own, DB plans the change.',
  'Profil „{profile}" — sucht Umstiege ab {min} min. Gibt es keine, zeigen wir knappere mit Hinweis.':
      'Profile “{profile}” — looks for changes of {min} min or more. If there are none, we show tighter ones with a note.',
  'Die Bahn sucht nur Verbindungen mit mindestens {min} min pro Umstieg.':
      'DB only looks for connections with at least {min} min per change.',
  'Die Verbindung führt über {station} — umsteigen musst du dort nicht.':
      'The connection goes via {station} — you do not have to change there.',
  'Suchen': 'Search',
  'Fertig': 'Done',
  'Suchoptionen': 'Search options',
  'Umstiege': 'Changes',
  'Mindest-Umstiegszeit': 'Minimum change time',
  'Automatisch': 'Automatic',
  'Über Station': 'Via station',
  'z. B. Frankfurt(Main)Hbf': 'e.g. Frankfurt(Main)Hbf',
  'Mindestaufenthalt dort': 'Minimum stay there',
  'Egal': 'Any',
  'Zurücksetzen': 'Reset',
  // tight chain / transfer coach
  'Knappster Umstieg: {min} min in {station}.':
      'Tightest change: {min} min in {station}.',
  'Schneller nach {station}: an {time} statt {booked} ({min} min früher)':
      'Faster to {station}: arr. {time} instead of {booked} ({min} min earlier)',
  'Mit knappen Umstiegen ({tight} min) statt DB-Mindestzeit. Hier nur {wait} min Umstieg.':
      'With tight changes ({tight} min) instead of the DB minimum. Only {wait} min change here.',
  'Fernverkehr: nur ohne Zugbindung (Flexpreis).':
      'Long-distance trains: only without a train-specific ticket (Flex Fare).',
  '{train} hält in Abschnitt {sector}': '{train} stops in section {sector}',
  'Dein Anschluss': 'Your connection',
  'Für den Umstieg in Abschnitt {sector} einsteigen':
      'For the change, board in section {sector}',
  'Für den Umstieg in Abschnitt {sector} einsteigen · {coaches}':
      'For the change, board in section {sector} · {coaches}',
  // stopover plan
  'Kein Zwischenstopp gewählt. Öffne eine Verbindung und tippe am Umstieg auf „Aufenthalt einplanen".':
      'No stopover chosen. Open a connection and tap “Plan a stopover” at a change.',
  'Zum Termin': 'To the appointment',
  'spätestens {time} da': 'there by {time}',
  'Hinfahrt zum Zwischenstopp': 'Outward trip to the stopover',
  'früher fahren = mehr Zeit': 'leave earlier = more time',
  'Suche Hinfahrten …': 'Looking for outward trips …',
  'Keine Hinfahrt mit {min} min Aufenthalt — {n} kämen knapper an. Kürzeren Aufenthalt wählen.':
      'No outward trip with a {min} min stay — {n} would arrive closer. Choose a shorter stay.',
  'Keine Hinfahrt gefunden.': 'No outward trip found.',
  'Da sein um {time} · {date}': 'Be there at {time} · {date}',
  'Aufenthalt in {station}: {stay}': 'Stay in {station}: {stay}',
  'Aufenthalt in {station}: mind. {stay}': 'Stay in {station}: at least {stay}',
  'Weiter um {time}': 'On at {time}',
  'Hinfahrt unten wählen · weiter um {time}':
      'Choose an outward trip below · on at {time}',
  'Etappe {n} · {title}': 'Leg {n} · {title}',
  '{stay} Aufenthalt': '{stay} stay',
  'Aufenthalt unbekannt': 'Stay unknown',
  'Hinfahrt wählen': 'Choose outward trip',
  'Beide Etappen speichern ({stay} Pause)': 'Save both legs ({stay} break)',
  'Beide Etappen speichern': 'Save both legs',
  'Beide Etappen sind schon im Reiseplan.':
      'Both legs are already in your trips.',
  'Als 1 einzelne Etappe im Reiseplan — nicht als eine Verbindung.':
      'Saved as 1 separate leg in your trips — not as one connection.',
  'Als {n} einzelne Etappen im Reiseplan — nicht als eine Verbindung.':
      'Saved as {n} separate legs in your trips — not as one connection.',
  'Aufenthalt einplanen': 'Plan a stopover',
  'Neu suchen': 'Search again',
  'Früher — noch mehr Zeit': 'Earlier — even more time',
  'Wann musst du da sein?': 'When do you need to be there?',
  'Mind. Aufenthalt': 'Min. stay',
  'gewählt': 'chosen',
  // connection search screen
  'Route entfernen': 'Remove route',
  'Route speichern': 'Save route',
  'Route entfernt': 'Route removed',
  'Route gespeichert': 'Route saved',
  'Ankunft {when}': 'Arrival {when}',
  'Abfahrt {when}': 'Departure {when}',
  'Abfahrt jetzt': 'Departure now',
  'Auf Jetzt zurücksetzen': 'Reset to now',
  'Jetzt': 'Now',
  'Gespeicherte Strecke {from} nach {to}': 'Saved route {from} to {to}',
  'Heute': 'Today',
  'Morgen': 'Tomorrow',
  'Gestern': 'Yesterday',
  'An': 'Arr.',
  'Ab': 'Dep.',
  'Suchoptionen, {n} aktiv': 'Search options, {n} active',
  'Keine Verbindung mit mindestens {min} min Puffer vor {time} — {n} knappere gibt es. Kleineren Puffer wählen, oder weiter zurück suchen.':
      'No connection with at least {min} min buffer before {time} — there are {n} tighter ones. Choose a smaller buffer, or search further back.',
  'Keine Verbindungen — ggf. einen Verkehrsmittel-Filter lockern.':
      'No connections — try loosening a transport filter.',
  'Keine Verbindung passt zu deinen Suchoptionen — tippe oben auf Optionen und lockere sie.':
      'No connection fits your search options — tap Options above and loosen them.',
  'Früher': 'Earlier',
  'Später': 'Later',
  'Sortiert nach Prognose: Anschluss erreicht & pünktlich an. Ohne Prognose stehen unten.':
      'Sorted by forecast: connection made & on time. Those without a forecast are at the bottom.',
  'Keine Verbindung mit {min} min Umstiegszeit ({profile}) — hier sind die knapperen.':
      'No connection with {min} min change time ({profile}) — here are the tighter ones.',
  'Da sein um {time}': 'Be there at {time}',
  'Zeit gilt für Ankunft': 'Time is for arrival',
  'Zeit gilt für Abfahrt': 'Time is for departure',
  'Auf Abfahrt umstellen': 'Switch to departure',
  'Auf Ankunft umstellen': 'Switch to arrival',
  'Für Ankunft erst eine Zeit wählen': 'Pick a time first to search by arrival',
  'Verbindungen': 'Connections',
  'Bestpreis über den Tag': 'Best price across the day',
  'Preise vergleichen (Split-Ticket für alle)':
      'Compare prices (split ticket for all)',
  'D-Ticket-Optimierer (nach Zuzahlung)': 'D-Ticket optimiser (by extra fare)',
  'Sortierung': 'Sort',
  'Abfahrt': 'Departure',
  'Ankunft': 'Arrival',
  'Dauer': 'Duration',
  'Zuverlässigkeit': 'Reliability',
  'Puffer vor Termin': 'Buffer before appointment',
  'Von — Bahnhof, Adresse oder Ort': 'From — station, address or place',
  'Nach — Bahnhof, Adresse oder Ort': 'To — station, address or place',
  'Tauschen': 'Swap',
  'Zeit wählen': 'Pick time',
  'Verbindungen suchen': 'Search connections',
  'Suche ändern': 'Change search',
  'Start und Ziel eingeben, um Verbindungen zu suchen.':
      'Enter start and destination to search for connections.',
  'Später suchen': 'Search later',
  'Früher suchen': 'Search earlier',
  'Puffer egal': 'Any buffer',
  'Nur D-Ticket': 'D-Ticket only',
  'Alle': 'All',
  // connection detail
  'Schnellere Kette übernommen': 'Faster chain applied',
  'Ankunft {time}': 'Arrival {time}',
  'Früher weiter: {train} übernommen': 'Going on earlier: {train} applied',
  'Keine Anschlüsse ab {station} gefunden — bitte prüfen':
      'No connections found from {station} — please check',
  'Anschlüsse neu gesucht': 'Connections searched again',
  'Neue Route ab {station}': 'New route from {station}',
  'Reiseplan': 'Itinerary',
  'Verbindung': 'Connection',
  'Benachrichtigungen aktiv — antippen zum Ausschalten':
      'Notifications on — tap to turn off',
  'Diese Reise überwachen': 'Watch this journey',
  'Benachrichtigungen für diese Reise aus.':
      'Notifications for this journey are off.',
  'Benachrichtigungen an: Erinnerungen, Verspätung, Gleiswechsel, Ausfall & Anschluss.':
      'Notifications on: reminders, delay, platform change, cancellation & connection.',
  'Reise speichern': 'Save journey',
  'Reise entfernt': 'Trip removed',
  'Reise gespeichert': 'Trip saved',
  'Deine geänderte Fahrt': 'Your changed journey',
  'Du hast hier Züge getauscht. Das Ticket zeigt den gebuchten Plan.':
      'You swapped trains here. The ticket shows the booked plan.',
  'Anschlüsse werden für die neue Ankunft gesucht …':
      'Looking for connections for the new arrival …',
  'Kaufen ab {price}': 'Buy from {price}',
  'Auf bahn.de kaufen': 'Buy on bahn.de',
  'Meine Ankunft — {station}': 'My arrival — {station}',
  'Ziel': 'Destination',
  'Die Reise wird dort geteilt: hin so früh du willst, weiter genau so, dass du rechtzeitig ankommst.':
      'The journey is split there: get there as early as you like, then go on just in time to arrive.',
  'Umstieg': 'Change',
  'Zwischenhalt': 'Intermediate stop',
  'Anschluss laut Live-Daten nicht erreichbar':
      'Live data says the connection will be missed',
  'Anschluss sehr knapp ({min} Min, live)':
      'Connection very tight ({min} min, live)',
  'Statt deiner bisherigen Reise. Live-Anzeige und Umstiegs-Hinweise folgen dann diesen Zügen.':
      'Instead of your current journey. Live view and change hints then follow these trains.',
  'Bei dir: {n} von {total} Fahrten pünktlich':
      'Your record: {n} of {total} trips on time',
  'kurz|ab': 'dep.',
  'kurz|an': 'arr.',
  '1 Umstieg': '1 change',
  '{n} Umstiege': '{n} changes',
  'Verkehrstage dieser Verbindung: {days}': 'Days of operation: {days}',
  'gleicher Bahnsteig': 'same platform',
  'mit Fußweg': 'with a walk',
  '{min} min Weg': '{min} min walk',
  'statt {previous}': 'instead of {previous}',
  '{source} statt {previous}': '{source} instead of {previous}',
  '{source} statt {previous} — DB sagt {planned}':
      '{source} instead of {previous} — DB says {planned}',
  'Steig': 'Stand',
  'Gleis': 'Platform',
  '{min} min zum Umsteigen': '{min} min to change',
  'Ausstieg Gleis {arr} · Einstieg Gleis {dep}':
      'Get off at platform {arr} · board at platform {dep}',
  'Einstieg Gleis {platform}': 'Board at platform {platform}',
  'Ausstieg Gleis {platform}': 'Get off at platform {platform}',
  'Umstieg in {station}': 'Change at {station}',
  '{min} min zum Umsteigen in {station}': '{min} min to change at {station}',
  'zu Gleis {platform}': 'to platform {platform}',
  '{facility} außer Betrieb': '{facility} out of service',
  'barrierefreier Umstieg hier unsicher': 'step-free change uncertain here',
  'Abschnitt {sector}': 'Section {sector}',
  'Zugteil Richtung {station} · {sector}':
      'Train portion towards {station} · {sector}',
  'Richtung {direction}': 'towards {direction}',
  'von {from} nach {to}': 'from {from} to {to}',
  'Live-Zugdetails nicht geladen — Halte aus der Verbindung, ohne Gleise und Auslastung.':
      'Live train details not loaded — stops from the connection, without platforms and occupancy.',
  'Anschluss nicht geschafft?': 'Missed your connection?',
  'Zug nicht geschafft?': 'Missed your train?',
  'Neue Verbindungen ab {station} suchen.':
      'Search for new connections from {station}.',
  'Teilausfall auf dieser Verbindung':
      'Partial cancellation on this connection',
  'Diese Verbindung fällt aus': 'This connection is cancelled',
  'Auf einem Abschnitt entfällt ein Halt. Prüfe die markierten Halte und weiche bei Bedarf auf eine andere Abfahrt aus.':
      'A stop is skipped on one section. Check the marked stops and switch to another departure if needed.',
  'Mindestens ein Zug dieser Verbindung fährt nicht. Wische über den betroffenen Fahrtblock oder tippe „Weitere Abfahrten“, um auf eine andere Abfahrt zu wechseln.':
      'At least one train of this connection does not run. Swipe the affected train block or tap “More departures” to switch to another departure.',
  'um {time}': 'at {time}',
  '{train} endet vorzeitig in {station}':
      '{train} terminates early at {station}',
  'Gleis {platform}': 'Platform {platform}',
  '{train}: Halt entfällt': '{train}: stop skipped',
  '{train}: Halt entfällt – {stops}': '{train}: stop skipped – {stops}',
  '{train} fällt aus': '{train} is cancelled',
  'Hinweise ausblenden': 'Hide notes',
  '1 Hinweis': '1 note',
  '{n} Hinweise': '{n} notes',
  'Ersatzbus zwischen {from} und {to}':
      'Rail replacement bus between {from} and {to}',
  'Auf diesem Abschnitt fährt kein Zug. In {from} bzw. {to} in den Bus umsteigen, danach geht es mit dem Zug weiter.':
      'No train runs on this section. Change to the bus at {from} or {to}, then go on by train.',
  'Zug beginnt hier': 'Train starts here',
  'Er steht oft schon am Gleis und zeigt noch sein voriges Ziel an. Die Anzeige wechselt meist erst kurz vor der Abfahrt.':
      'It often waits at the platform already and still shows its previous destination. The display usually changes just before departure.',
  'Fahrt ersetzt · Preis ggf. neu suchen':
      'Train replaced · search the price again if needed',
  'Fahrt ersetzt · Anschlüsse dahinter bitte prüfen':
      'Train replaced · please check the connections after it',
  'Fahrt ersetzt · Anschlüsse werden neu gesucht …':
      'Train replaced · searching connections again …',
  'Anschlüsse konnten nicht neu gesucht werden — bitte prüfen':
      'Could not search connections again — please check',
  'Route konnte nicht übernommen werden.': 'Could not apply the route.',
  'Ticket anzeigen': 'Show ticket',
  'Teilen / Öffnen': 'Share / open',
  'Ankunft für Abholer teilen': 'Share arrival with whoever picks you up',
  'Auf bahn.de öffnen': 'Open on bahn.de',
  'Andere Fahrten für diese Strecke suchen':
      'Search other trains for this route',
  'Reise aufteilen': 'Split journey',
  'Split-Ticket suchen': 'Find split ticket',
  'Preis aufteilen': 'Split the price',
  'Früher fahren, Zeit dazwischen': 'Leave earlier, time in between',
  'Original': 'Original',
  'Verbindung nicht verfügbar.': 'Connection not available.',
  'Ankunft lässt sich nicht teilen.': 'The arrival cannot be shared.',
  'Keine Alternativen — Start/Ziel unbekannt.':
      'No alternatives — start/destination unknown.',
  'Für diese Verbindung fehlen Start, Ziel oder Ankunft.':
      'This connection is missing start, destination or arrival.',
  'Keine Zwischenhalte bekannt — Verbindung erst öffnen/laden.':
      'No intermediate stops known — open/load the connection first.',
  'Wo willst du Zeit verbringen?': 'Where do you want to spend time?',
  'Zu wenige Haltestellen für ein Split-Ticket.':
      'Too few stops for a split ticket.',
  'Diese Verbindung verfolgen': 'Follow this connection',
  'Wird jetzt verfolgt': 'Now following',
  'Hier Aufenthalt einplanen — früher fahren, Zeit dazwischen':
      'Plan a stopover here — leave earlier, time in between',
  'In Träwelling einchecken': 'Check in on Träwelling',
  'Details erneut laden': 'Reload details',
  'Verpasst': 'Missed',
};
