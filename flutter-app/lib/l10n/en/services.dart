/// English for `lib/services/`: notifications, the Live Update, the home-screen
/// widget and the error messages a rider sees (#125). Log text and API values
/// stay German/raw and are not in here.
const Map<String, String> enServices = {
  // Generic words.
  'Zug': 'Train',
  'Reise': 'Journey',
  'Anschluss': 'Connection',
  'Ziel': 'Destination',
  'Umstieg': 'Change',
  'Ankunft': 'Arrival',
  'Abfahrt': 'Departure',
  'Verspätung': 'Delay',
  'Nächster Halt': 'Next stop',
  'Nein': 'No',
  'Anmeldung': 'Sign in',

  // Notification channels and actions.
  'Split-Ticket': 'Split ticket',
  'Ergebnis der Split-Ticket-Analyse': 'Result of the split ticket check',
  'Reise-Hinweise': 'Journey alerts',
  'Abfahrts-Erinnerungen, Verspätungen und Umstiege':
      'Departure reminders, delays and changes',
  'Ankunfts-Wecker': 'Arrival alarm',
  'Lauter Wecker kurz bevor du ankommst':
      'Loud alarm shortly before you arrive',
  'Alternativen suchen': 'Find alternatives',
  'Stoppen': 'Stop',
  'Anschluss verpasst?': 'Missed your connection?',
  'Zug verpasst?': 'Missed your train?',
  'Deine Position spricht dafür. Jetzt Alternativen ab {station} suchen?':
      'Your position suggests so. Find alternatives from {station} now?',

  // Position-based alerts (background tracking).
  'DB meldet dafür bislang noch keine Verspätung.':
      'DB has not reported a delay for it yet.',
  'DB meldet bislang nur +{min} Min.': 'DB reports only +{min} min so far.',
  'Mögliche Verspätung: etwa +{min} Min': 'Possible delay: about +{min} min',
  'Deine Position passt nicht mehr zum Fahrplan. {comparison}':
      'Your position no longer matches the timetable. {comparison}',
  'Gleich aussteigen: {station}': 'Get off soon: {station}',
  'Deine Position zeigt: Ziel in Kürze — trotz Verspätung.':
      'Your position shows: destination soon, despite the delay.',
  'Deine Position zeigt: Du bist fast da. Sachen schnappen!':
      'Your position shows: you are nearly there. Grab your things!',

  // Scheduled trip reminders.
  'In {min} Min: {line}': 'In {min} min: {line}',
  'ab {station} um {time}{platform} — mach dich bereit.':
      'from {station} at {time}{platform}. Get ready.',
  'Gleich Abfahrt: {line}': 'Departing soon: {line}',
  '{time} ab {station}{platform}.': '{time} from {station}{platform}.',
  ' — zum Gleis': ', go to the platform',
  ' · Gleis {platform}': ' · Platform {platform}',
  'Umstieg in {station}': 'Change at {station}',
  '{line} um {time}{platform}{gap}.': '{line} at {time}{platform}{gap}.',
  ' · Übergang {min} Min': ' · {min} min to change',
  'In {min} Minuten bist du da': 'You arrive in {min} minutes',
  'Ankunft {station} um {time}{platform}.':
      'Arrival {station} at {time}{platform}.',
  'Aufwachen — {station} in {min} Min': 'Wake up: {station} in {min} min',
  'Ankunft um {time}{platform} — mach dich fertig.':
      'Arrival at {time}{platform}. Get ready to get off.',

  // Live Update.
  'Laufende Reise': 'Current journey',
  'Live-Status der laufenden Reise (Verspätung, Umstieg, Ankunft)':
      'Live status of the current journey (delay, change, arrival)',
  '{head} · fällt aus': '{head} · cancelled',
  '{head} · +{min} min': '{head} · +{min} min',
  ' · fällt aus': ' · cancelled',
  'Abfahrt {time} ab {station}': 'Departure {time} from {station}',
  'Abfahrt {time}': 'Departure {time}',
  'Nächster Halt: {station}': 'Next stop: {station}',
  'Nächster Halt: {station} · {time}': 'Next stop: {station} · {time}',
  ' Gl {platform}': ' Pl {platform}',
  '{n} Hlt': '{n} stops',

  // Home-screen widget.
  'Ankunft {station}': 'Arrival {station}',
  'Umstieg · Abfahrt': 'Change · Departure',
  'Umstieg {station} · {min} Min': 'Change {station} · {min} min',
  'Anschluss in {station} gefährdet · {min} Min zu spät':
      'Connection at {station} at risk · {min} min late',
  'Anschluss in {station} fällt aus': 'Connection at {station} cancelled',
  'jetzt': 'now',
  '%d Min': '%d min',
  '%d Std': '%d h',
  '%d Std %d Min': '%d h %d min',
  '%s in': '%s in',
  'pünktlich': 'on time',
  'fällt aus': 'cancelled',
  'Gl. %s': 'Pl. %s',
  'Stand %s': 'As of %s',
  'Keine anstehende Reise': 'No upcoming journey',
  'Gemerkte Reisen erscheinen hier': 'Saved journeys show up here',
  'Mo.': 'Mon',
  'Di.': 'Tue',
  'Mi.': 'Wed',
  'Do.': 'Thu',
  'Fr.': 'Fri',
  'Sa.': 'Sat',
  'So.': 'Sun',

  // Location.
  'Standortdienste sind aus. Bitte in den Geräteeinstellungen aktivieren.':
      'Location services are off. Turn them on in the device settings.',
  'Standortzugriff ist dauerhaft abgelehnt. Erlaube in den App-Einstellungen „Immer“ bzw. „Jederzeit“.':
      'Location access is permanently denied. Allow "Always" in the app settings.',
  'Für den Hintergrundalarm bitte den Standortzugriff „Immer“ bzw. „Jederzeit“ erlauben und den Schalter danach erneut aktivieren.':
      'For the background alarm, allow location access "Always", then turn the switch on again.',
  'Standortzugriff abgelehnt. Tippe erneut, um zu erlauben.':
      'Location access denied. Tap again to allow it.',
  'Standortzugriff dauerhaft abgelehnt. Bitte in den App-Einstellungen erlauben.':
      'Location access permanently denied. Allow it in the app settings.',
  'Standort konnte nicht ermittelt werden. Bitte im Freien erneut versuchen.':
      'Could not find your location. Try again outdoors.',

  // Backup and offline package.
  'Die Sicherung enthält keine Daten.': 'The backup contains no data.',
  'Zuglauf nicht abrufbar ({error})': 'Train route not available ({error})',
  '{n} Abschnitt(e) ohne Zuglauf-ID': '{n} leg(s) without a train route ID',
  'Für manche Züge liefert DB keine Wagenreihung':
      'DB gives no coach sequence for some trains',
  'Nicht jeder Halt hat eine Bahnhofskarte': 'Not every stop has a station map',
  'Kartenstil nicht verfügbar — Karte offline nicht nutzbar':
      'Map style not available. The map cannot be used offline',
  'Keine Streckengeometrie — keine Kacheln nötig':
      'No route geometry. No tiles needed',
  'Lange Strecke — Karte (Zoom {zoom}) auf {size} begrenzt':
      'Long route. Map (zoom {zoom}) limited to {size}',
  'Kein Ticket zu dieser Reise': 'No ticket for this journey',
  'Ticket inkl. Barcode liegt bereits offline vor':
      'Ticket with barcode is already available offline',
  'Ticket noch nicht geladen — einmal im Profil öffnen':
      'Ticket not loaded yet. Open it once in Profile',
  '{n} Kachel(n) aus dem Kartencache verdrängt — neu laden':
      '{n} tile(s) removed from the map cache. Load again',

  // Station map.
  'Bahnhof "{station}" hat keine Karte.': 'Station "{station}" has no map.',
  'Zeitüberschreitung beim Laden der Karte für "{station}".':
      'Timeout while loading the map for "{station}".',
  'Bahnhof "{station}" nicht gefunden (HTTP {code}).':
      'Station "{station}" not found (HTTP {code}).',
  'Für "{station}" sind keine Kartendaten verfügbar.':
      'No map data available for "{station}".',

  // DB account, tickets, BahnBonus.
  'BahnBonus muss einmalig verknüpft werden': 'BahnBonus must be linked once',
  'Anmeldung für den Check-in abgelaufen.': 'Sign-in for check-in has expired.',
  'Die Angaben passen nicht zum Ticket.':
      'The details do not match the ticket.',
  'Gerade zu viele Anfragen. Bitte gleich nochmal.':
      'Too many requests right now. Try again in a moment.',
  'Komfort-Check-in nicht möglich (HTTP {code}).':
      'Comfort check-in not possible (HTTP {code}).',
  'Kein Ticket gefunden. Prüfe Auftragsnummer und Nachnamen.':
      'No ticket found. Check the order number and surname.',
  'Dieses Ticket lässt sich nur mit dem DB-Konto laden, mit dem es gebucht wurde.':
      'This ticket can only be loaded with the DB account that booked it.',
  'Dieses Ticket darf die Bahn nicht ohne Anmeldung herausgeben.':
      'DB cannot release this ticket without sign-in.',
  'Diese Ticketart kann die App nicht laden.':
      'The app cannot load this ticket type.',
  'Dieser Auftrag lässt sich nicht hinzufügen.': 'This order cannot be added.',
  'Die Auftragsnummer ist ungültig.': 'The order number is not valid.',
  'Zu viele Anfragen. Bitte in ein paar Minuten erneut versuchen.':
      'Too many requests. Try again in a few minutes.',
  'Ticket konnte nicht geladen werden (HTTP {code}).':
      'Could not load the ticket (HTTP {code}).',
  'Kein Autorisierungscode erhalten': 'No authorisation code received',
  'State stimmt nicht überein (Abbruch)': 'State does not match (cancelled)',
  'Anmeldung fehlgeschlagen: {body}': 'Sign-in failed: {body}',
  'Token-Antwort ohne access_token': 'Token response without access_token',
  'BahnBonus-Token-Antwort ohne access_token':
      'BahnBonus token response without access_token',
  'BahnBonus-Autorisierung: State stimmt nicht überein':
      'BahnBonus authorisation: state does not match',
  'BahnBonus-Autorisierung abgebrochen': 'BahnBonus authorisation cancelled',
  'BahnBonus-Autorisierung fehlgeschlagen': 'BahnBonus authorisation failed',
  'BahnBonus ist temporär nicht erreichbar':
      'BahnBonus is temporarily unavailable',
  'Sitzung abgelaufen': 'Session expired',
  'Anmeldung temporär nicht erreichbar': 'Sign-in temporarily unavailable',
  'Zeitüberschreitung – die Bahn antwortet nicht.':
      'Timeout: DB does not respond.',
  'Sitzung temporär nicht erreichbar — bitte erneut versuchen':
      'Session temporarily unavailable. Try again',
  'Einlösen fehlgeschlagen (HTTP {code})': 'Redeeming failed (HTTP {code})',
  'Die Bahn hat zu diesem Auftrag kein Ticket geliefert.':
      'DB sent no ticket for this order.',

  // Träwelling.
  'Profil konnte nicht geladen werden': 'Could not load the profile',
  'Token-Tausch fehlgeschlagen: {body}': 'Token exchange failed: {body}',
  'Nicht angemeldet': 'Not signed in',
  'Zeitüberschreitung – Träwelling antwortet nicht. Erneut versuchen.':
      'Timeout: Träwelling does not respond. Try again.',
  'Träwelling ist gerade nicht erreichbar. Erneut versuchen.':
      'Träwelling is not available right now. Try again.',
  'Träwelling hat der App keine Berechtigungen erteilt. Bitte in den Einstellungen neu mit Träwelling verbinden.':
      'Träwelling gave the app no permissions. Connect to Träwelling again in Settings.',
  'Fehler {code}': 'Error {code}',
  'Du bist bereits für eine überlappende Fahrt eingecheckt.':
      'You are already checked in to an overlapping journey.',
  'Bahnhof „{station}" bei Träwelling nicht gefunden.':
      'Station "{station}" not found on Träwelling.',
  'Abfahrt „{line}" um diese Zeit nicht gefunden.':
      'Departure "{line}" not found at this time.',
  'Ziel „{station}" nicht im Laufweg.':
      'Destination "{station}" is not on the route.',
  'Ankunftszeit am Ziel fehlt.': 'Arrival time at the destination is missing.',
};
