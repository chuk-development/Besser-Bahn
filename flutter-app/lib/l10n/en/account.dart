/// English for the account area: Profil (DB account, tickets, BahnBonus,
/// BahnCard, Komfort-Check-in), settings, onboarding, sign-in, Träwelling
/// and the debug log. See `../l10n.dart` for how `tr()` uses it.
///
/// Some keys are model labels the screens pass through `tr()` (transfer
/// profile, Träwelling visibility, BahnCard and discount names, BahnBonus
/// levels, the sign-in page title).
const Map<String, String> enAccount = {
  'Melde dich im Profil mit deinem DB-Konto an, um BahnBonus zu nutzen.':
      'Sign in with your DB account in Profile to use BahnBonus.',
  'BahnBonus konnte nicht geladen werden.\n{error}':
      'Could not load BahnBonus.\n{error}',
  'Erneut versuchen': 'Try again',
  'Für Punkte-Verlauf, Gutscheine, Prämien und die digitale BahnBonus-Karte muss Besser-Bahn einmal mit BahnBonus verknüpft werden. Das nutzt dein DB-Konto, ein zweites Passwort brauchst du nicht.':
      'For points history, vouchers, rewards and the digital BahnBonus card, link Besser Bahn with BahnBonus once. This uses your DB account. You do not need a second password.',
  'Mit BahnBonus verknüpfen': 'Link with BahnBonus',
  'Offline: zuletzt gespeicherter Stand.': 'Offline: last saved data.',
  'Gutscheine & Statusvorteile': 'Vouchers & status benefits',
  'Prämien gegen Punkte': 'Rewards for points',
  'Mehr': 'More',
  'Punkteverlauf': 'Points history',
  'Gesammelte und eingelöste Punkte': 'Points collected and redeemed',
  'Prämienwelt': 'Rewards shop',
  'Alle Prämien, angemeldet im Browser':
      'All rewards, signed in, in the browser',
  'Meine Prämienbestellungen': 'My reward orders',
  'Browser konnte nicht geöffnet werden': 'Could not open the browser',
  'BahnBonus {level}': 'BahnBonus {level}',
  'Zum Punktesammeln an der Kasse vorzeigen. Tippen zum Vergrößern.':
      'Show at the till to collect points. Tap to enlarge.',
  'BahnBonus-Nummer kopiert': 'BahnBonus number copied',
  'Nummer kopieren': 'Copy number',
  'Prämienpunkte': 'Reward points',
  'Statuspunkte': 'Status points',
  '{points} Prämienpunkte verfallen am {date}':
      '{points} reward points expire on {date}',
  '{points} Punkte vorgemerkt': '{points} points pending',
  'Status {level} · gültig bis {date}': 'Status {level} · valid until {date}',
  'Status {level}': 'Status {level}',
  'Genug Statuspunkte für {level}': 'Enough status points for {level}',
  'Noch {points} Statuspunkte bis {level}':
      '{points} more status points to {level}',
  '{open} von {total} verfügbar': '{open} of {total} available',
  'Eingelöst': 'Redeemed',
  'Gültig bis {date}': 'Valid until {date}',
  'Verfügbar': 'Available',
  'Code kopieren': 'Copy code',
  'Code kopiert': 'Code copied',
  'Öffnen': 'Open',
  'Für {points} Prämienpunkte einlösen? Die Punkte werden sofort abgebucht.':
      'Redeem for {points} reward points? The points are deducted at once.',
  'Abbrechen': 'Cancel',
  'Einlösen': 'Redeem',
  '{title} eingelöst. Den Gutschein findest du unter „Gutscheine“.':
      '{title} redeemed. You find the voucher under "Vouchers".',
  '{points} Punkte': '{points} points',
  'Verlauf konnte nicht geladen werden.\n{error}':
      'Could not load the history.\n{error}',
  'Noch keine Buchungen.': 'No entries yet.',
  'vorgemerkt': 'pending',
  'Profil': 'Profile',
  'Einstellungen': 'Settings',
  'Abmelden': 'Sign out',
  'Abmelden?': 'Sign out?',
  'Dein DB-Konto wird aus der App entfernt. Profil, BahnCards und Tickets sind dann nicht mehr sichtbar.':
      'Your DB account is removed from the app. Profile, BahnCards and tickets are then no longer shown.',
  'Mit DB-Konto anmelden': 'Sign in with DB account',
  'Melde dich mit deinem Deutsche-Bahn-Konto an, um Profil, BahnBonus, deine BahnCard und gebuchte Tickets direkt hier zu sehen.':
      'Sign in with your Deutsche Bahn account to see your profile, BahnBonus, your BahnCard and booked tickets here.',
  'Angemeldet wird auf der Original-Seite der Bahn (accounts.bahn.de), die dafür in der App geöffnet wird. Gespeichert wird nur der Zugangs-Token, nie dein Passwort.':
      "You sign in on DB's own page (accounts.bahn.de), which opens in the app. Only the access token is stored, never your password.",
  'Diese App ist inoffiziell und nicht mit der Deutschen Bahn verbunden. Die Anmeldung nutzt eine inoffizielle Schnittstelle — theoretisch kann die Bahn dein Konto dafür einschränken oder sperren. Die Nutzung erfolgt auf eigenes Risiko; für Kontosperren oder daraus entstehende Schäden übernehmen wir keine Haftung.':
      'This app is unofficial and not connected to Deutsche Bahn. The sign-in uses an unofficial interface. In theory, DB can limit or block your account for this. Use it at your own risk. We accept no liability for blocked accounts or any damage that results.',
  'Ich habe das Risiko verstanden und melde mich auf eigene Verantwortung an.':
      'I understand the risk and sign in at my own risk.',
  'Anmelden…': 'Signing in…',
  'Anmelden': 'Sign in',
  'Keine gültige BahnCard in deinem Konto. Eine abgelaufene BahnCard liefert die Bahn hier nicht mehr mit.':
      'No valid BahnCard in your account. DB no longer sends an expired BahnCard here.',
  'BahnCard nicht ladbar: {error}': 'Could not load BahnCard: {error}',
  'Erneut': 'Retry',
  'Meine Tickets': 'My tickets',
  'Ticket hinzufügen': 'Add ticket',
  'Tickets konnten nicht geladen werden.\n{error}':
      'Could not load tickets.\n{error}',
  'Zuletzt aktualisiert: {time}': 'Last updated: {time}',
  'Kundennummer': 'Customer number',
  'E-Mail': 'Email',
  'Geburtsdatum': 'Date of birth',
  'Adresse': 'Address',
  '{label} kopiert': '{label} copied',
  'Keine Tickets gefunden.': 'No tickets found.',
  '{points} Punkte · {status} Statuspunkte':
      '{points} points · {status} status points',
  'BahnBonus-Nummer': 'BahnBonus number',
  'BahnBonus-Nummer kopieren': 'Copy BahnBonus number',
  'Nr. {number}': 'No. {number}',
  'abgelaufen am {date}': 'expired on {date}',
  'gültig bis {date}': 'valid until {date}',
  'Abgelaufen': 'Expired',
  'Auftrag {number}': 'Order {number}',
  'Hinzugefügt': 'Added',
  'Von diesem Gerät entfernen': 'Remove from this device',
  'Reiseplan': 'Itinerary',
  'Ticket konnte nicht geladen werden.\n{error}':
      'Could not load the ticket.\n{error}',
  'BahnCard · Kontrolle': 'BahnCard · Inspection',
  'Reservierte Sitzplätze': 'Reserved seats',
  'Deine Reservierung': 'Your reservation',
  'von {from} nach {to}': 'from {from} to {to}',
  '{n} Platz reserviert': '{n} seat reserved',
  'Reservierung storniert': 'Reservation cancelled',
  'Ticket storniert': 'Ticket cancelled',
  'Reservierung nicht mehr gültig': 'Reservation no longer valid',
  'Ticket nicht mehr gültig': 'Ticket no longer valid',
  'Reservierung gültig': 'Reservation valid',
  'Ticket gültig': 'Ticket valid',
  '1.Kl': '1st cl.',
  '2.Kl': '2nd cl.',
  'Sitzplatzreservierung': 'Seat reservation',
  'Einzelkarte': 'Single ticket',
  'unbekannt': 'unknown',
  '1. Klasse': '1st class',
  '2. Klasse': '2nd class',
  'gültig ab {date}': 'valid from {date}',
  'Ticket-Barcode zum Vorzeigen': 'Ticket barcode to show',
  'Reine Sitzplatzreservierung – kein Fahrschein, daher kein Barcode.':
      'Seat reservation only – not a ticket, so no barcode.',
  'Kein Barcode in diesem Ticket.': 'No barcode in this ticket.',
  'Tarif': 'Fare',
  'Klasse': 'Class',
  'Reisende': 'Travellers',
  'Gültig ab': 'Valid from',
  'Gültig bis': 'Valid until',
  'Status': 'Status',
  'Keine BahnCard im Konto.': 'No BahnCard in the account.',
  'BahnCard wird geladen …': 'Loading BahnCard …',
  'Keine Kontrollansicht verfügbar.': 'No inspection view available.',
  'Komfort-Check-in': 'Comfort check-in',
  'Jetzt einchecken, dann entfällt die Kontrolle':
      'Check in now and skip the ticket inspection',
  'Kontrolliert': 'Inspected',
  'Eingecheckt': 'Checked in',
  'Noch nicht möglich': 'Not possible yet',
  'Möglich ab {time} Uhr': 'Possible from {time}',
  'Wer eingecheckt ist, wird im Zug nicht mehr kontrolliert. Check-in geht ab der Abfahrt bis kurz vor dem Ausstieg.':
      'When you are checked in, nobody inspects your ticket on the train. Check-in is open from departure until shortly before you get off.',
  'Einchecken': 'Check in',
  'noch nicht': 'not yet',
  'ab {time}': 'from {time}',
  'Abschnitt {n}': 'Section {n}',
  'Check-in fehlgeschlagen: {error}': 'Check-in failed: {error}',
  'Einchecken · {title}': 'Check in · {title}',
  'Dein reservierter Platz ist eingetragen.':
      'Your reserved seat is filled in.',
  'Auf welchem Platz sitzt du? Die Nummern stehen am Sitz.':
      'Which seat are you in? The numbers are on the seat.',
  'Wagen': 'Coach',
  'Platz': 'Seat',
  'BahnCard-Nummer ({cards})': 'BahnCard number ({cards})',
  'Benachrichtigungen': 'Notifications',
  'Reise-Erinnerungen': 'Trip reminders',
  'Vor Abfahrt & Umstieg erinnern — offline geplant, für deine gespeicherten Reisen.':
      'Reminders before departure & change. Planned offline, for your saved trips.',
  'Vorlaufzeit': 'Lead time',
  'Wie früh vor Abfahrt erinnern': 'How early to remind you before departure',
  '{m} Min': '{m} min',
  'Umstiegs-Hinweise': 'Change alerts',
  'Kurz bevor dein Anschluss abfährt — mit Gleis & Übergang.':
      'Shortly before your connecting train leaves, with platform & walk.',
  'Ankunfts-Wecker': 'Arrival alarm',
  'Gleich Abfahrt': 'Departing soon',
  '5 Min vor Abfahrt noch einmal erinnern — mit Gleis.':
      'One more reminder 5 min before departure, with the platform.',
  'Schon 10 Min vorher': 'Also 10 min before',
  'Aus: nur der eine Hinweis kurz vor dem Ausstieg.':
      'Off: only the one reminder just before you get off.',
  'Änderungen unterwegs': 'Changes on the way',
  'Verspätung, Gleiswechsel, Ausfall oder gefährdeter Anschluss auf der laufenden Reise.':
      'Delay, platform change, cancellation or a connection at risk on the running journey.',
  'Live-Anzeige': 'Live display',
  'Dauerbenachrichtigung der laufenden Reise mit Chip in der Statusleiste (ab Android 16).':
      'Ongoing notification of the running journey with a chip in the status bar (Android 16 and later).',
  '10 Min und 5 Min vor Ankunft erinnern (vibriert) — damit du deinen Halt nicht verschläfst.':
      'Reminds you 10 min and 5 min before arrival (vibrates), so you do not sleep past your stop.',
  'Laut klingeln': 'Ring loudly',
  'Ankunfts- und GPS-Hinweis als echten Wecker klingeln lassen, bis du ihn stoppst.':
      'Ring the arrival and GPS alert like a real alarm clock until you stop it.',
  'GPS-Ausstiegsalarm': 'GPS exit alarm',
  'Läuft im Hintergrund: warnt am Ziel und erkennt per Fahrplan + Position mögliche ungemeldete Verspätung.':
      'Runs in the background: warns you at your destination and uses timetable + position to spot delays that are not reported.',
  'Ohne Benachrichtigungen kann der Ausstiegsalarm dich nicht warnen — bitte in den Systemeinstellungen erlauben.':
      'Without notifications, the exit alarm cannot warn you. Please allow them in the system settings.',
  'Live-Chip: Stationen statt Zeit': 'Live chip: stops instead of time',
  'Der kleine Status-Indikator (auch Samsung Now Bar) zeigt die Anzahl Halte bis zum Ausstieg statt der Restzeit.':
      'The small status chip (also Samsung Now Bar) shows the number of stops until you get off instead of the time left.',
  'Umsteigeprofil': 'Change profile',
  '@{user} · angemeldet': '@{user} · signed in',
  'Nicht angemeldet · zum Einloggen tippen': 'Not signed in · tap to sign in',
  'Automatisch einchecken': 'Check in automatically',
  'Ein Tipp auf das Träwelling-Symbol im Zug checkt sofort ein – ohne Nachfrage.':
      'One tap on the Träwelling icon on a train checks you in at once – without asking.',
  'Sichtbarkeit': 'Visibility',
  'Standard für App-Check-ins': 'Default for check-ins from the app',
  'Weitere Ermäßigung': 'Other discount',
  'Halbtax, Vorteilscard, NL-40 etc.': 'Halbtax, Vorteilscard, NL-40 etc.',
  'Nahverkehr automatisch abziehen': 'Deduct local trains automatically',
  'Barrierefreiheit': 'Accessibility',
  'Einfache Sprache': 'Plain language',
  'Störungshinweise in einfacheren Worten anzeigen':
      'Show disruption notices in simpler words',
  'Erweitert': 'Advanced',
  'API-Verzögerung': 'API delay',
  '{ms}ms zwischen Anfragen': '{ms}ms between requests',
  'Sicherung': 'Backup',
  'Verschlüsselte Sicherung erstellen': 'Create encrypted backup',
  'Bibliothek, Statistik und Einstellungen in eine Datei — mit Passwort, nur von dir lesbar. Ohne Konto, ohne Server.':
      'Library, stats and settings in one file, protected by a password, readable only by you. No account, no server.',
  'Sicherung einspielen': 'Restore backup',
  'Auf einem neuen Gerät: Datei wählen, Passwort eingeben. Zugänge zum DB-Konto sind nie Teil der Sicherung.':
      'On a new device: choose the file, enter the password. DB account logins are never part of the backup.',
  'Datenschutz': 'Privacy',
  'Keine Daten an Dritte': 'No data to third parties',
  'Kein Firebase, kein Google Analytics, kein Tracking. Alle Daten bleiben auf deinem Gerät.':
      'No Firebase, no Google Analytics, no tracking. All data stays on your device.',
  'Backend auf Hetzner Deutschland (DSGVO-konform)':
      'Backend at Hetzner Germany (GDPR compliant)',
  'Datenschutzerklärung': 'Privacy policy',
  'Über': 'About',
  'Quellcode auf GitHub': 'Source code on GitHub',
  'Nach Updates suchen': 'Check for updates',
  'Fragt einmal am Tag bei GitHub nach einer neueren Version. Es wird nichts über dich übertragen.':
      'Asks GitHub once a day for a newer version. Nothing about you is sent.',
  'Bugs melden oder Features vorschlagen': 'Report bugs or suggest features',
  'Entwickler': 'Developer',
  'Live-API-Aufrufe (vendo / bahn.de)': 'Live API calls (vendo / bahn.de)',
  'Update-Hinweis jetzt prüfen': 'Check update notice now',
  'Fragt GitHub sofort. Langes Drücken zeigt den Hinweis mit einer erfundenen Version, um ihn anzusehen.':
      'Asks GitHub now. A long press shows the notice with a made-up version so you can see it.',
  'Kein Update: {version} ist die neueste Version.':
      'No update: {version} is the latest version.',
  'Version {version} verfügbar.': 'Version {version} available.',
  'Die Bahn-App die nicht schnüffelt.': 'The train app that does not snoop.',
  'Wie schnell du umsteigst. Beeinflusst, ab wann die App einen Anschluss als knapp warnt — die Fahrplanzeiten selbst ändert es nicht. Bleibt auf dem Gerät.':
      'How fast you change trains. It sets when the app warns that a connection is tight. It does not change the timetable. Stays on the device.',
  'Offline-Reisepakete': 'Offline trip packages',
  'Nichts gespeichert. In „Reisen" pro Reise speichern.':
      'Nothing saved. Save per trip in "Trips".',
  '1 Reise': '1 trip',
  '{n} Reisen': '{n} trips',
  'Löschen': 'Delete',
  'Alle Offline-Pakete löschen?': 'Delete all offline packages?',
  '1 gespeicherte Reise wird entfernt. Die Reise selbst bleibt — nur die offline verfügbaren Daten sind dann weg.':
      '1 saved trip is removed. The trip itself stays. Only the offline data is gone.',
  '{n} gespeicherte Reisen werden entfernt. Die Reisen selbst bleiben — nur die offline verfügbaren Daten sind dann weg.':
      '{n} saved trips are removed. The trips themselves stay. Only the offline data is gone.',
  'Passwort festlegen': 'Set password',
  'Passwort der Sicherung': 'Backup password',
  'Passwort': 'Password',
  'Wiederholen': 'Repeat',
  'Ohne dieses Passwort lässt sich die Datei nicht mehr öffnen. Es gibt keinen Weg zurück.':
      'Without this password, the file cannot be opened. There is no way back.',
  'Bitte ein Passwort eingeben.': 'Please enter a password.',
  'Die beiden stimmen nicht überein.': 'The two do not match.',
  'Weiter': 'Continue',
  'Besser-Bahn Sicherung': 'Besser Bahn backup',
  'Sicherung fehlgeschlagen: {error}': 'Backup failed: {error}',
  '{n} Einträge wiederhergestellt — bitte die App neu starten, damit alles geladen wird.':
      '{n} entries restored. Please restart the app so that everything loads.',
  'Wiederherstellen fehlgeschlagen: {error}': 'Restore failed: {error}',
  'Konnte den Link nicht öffnen.': 'Could not open the link.',
  'Willkommen bei Besser Bahn': 'Welcome to Besser Bahn',
  'Deine schnellere, übersichtlichere Begleitung für Fahrten mit der Bahn — Verbindungen, Bahnhöfe und deine Reisen an einem Ort.':
      'Your faster, clearer companion for train travel: connections, stations and your journeys in one place.',
  'Inoffizielle App': 'Unofficial app',
  'Besser Bahn ist eine inoffizielle, unabhängige App und steht in keiner Verbindung zur Deutschen Bahn AG. Alle Marken- und Namensrechte gehören ihren jeweiligen Eigentümern.\n\nDie Nutzung erfolgt auf eigenes Risiko. Für Preise, Verbindungen, Verspätungen oder etwaige Schäden — etwa Geldverlust oder gesperrte Konten — wird keine Haftung übernommen. Buchungen schließt du direkt bei der Deutschen Bahn ab.':
      'Besser Bahn is an unofficial, independent app. It is not connected to Deutsche Bahn AG. All trademarks and names belong to their owners.\n\nUse it at your own risk. We accept no liability for prices, connections, delays or any damage, such as lost money or blocked accounts. You book directly with Deutsche Bahn.',
  'Suche': 'Search',
  'Finde Verbindungen, vergleiche Preise und sieh dir jede Reise im Detail an.':
      'Find connections, compare prices and see each journey in detail.',
  'Reisen': 'Trips',
  'Gespeicherte Fahrten, Live-Begleitung und deine persönliche Reisestatistik.':
      'Saved trips, live journey companion and your personal travel stats.',
  'Bahnhof': 'Station',
  'Zuglauf, Abfahrten und die detaillierte Bahnhofskarte mit deinem Gleis.':
      'Train route, departures and the detailed station map with your platform.',
  'Träwelling': 'Träwelling',
  'Optional: Check dich in deinen Zug ein und teile deine Fahrten mit Freund:innen.':
      'Optional: check in to your train and share your trips with friends.',
  'Für den Ankunfts-Wecker, Abfahrts-Erinnerungen und Hinweise zu Verspätungen und Anschlüssen. Du kannst das später jederzeit ändern.':
      'For the arrival alarm, departure reminders and alerts about delays and connections. You can change this at any time later.',
  'Benachrichtigungen erlauben': 'Allow notifications',
  'Standort': 'Location',
  'Zeigt dir auf der Bahnhofskarte, wo du bist und in welche Richtung dein Gleis liegt — und macht die Live-Begleitung deiner Reise genauer.':
      'Shows where you are on the station map and which way your platform is. It also makes the live journey companion more accurate.',
  'Standort erlauben': 'Allow location',
  'Alles bereit': 'All set',
  'Du kannst loslegen. Einstellungen und Berechtigungen findest du jederzeit im Menü.':
      'You can start now. You find settings and permissions in the menu at any time.',
  'Überspringen': 'Skip',
  'Ich akzeptiere, dass Besser Bahn eine inoffizielle App ohne Verbindung zur Deutschen Bahn ist und die Nutzung auf eigenes Risiko erfolgt.':
      'I accept that Besser Bahn is an unofficial app with no connection to Deutsche Bahn and that I use it at my own risk.',
  'Erlauben': 'Allow',
  "Los geht's": "Let's go",
  'Nicht jetzt': 'Not now',
  'Zeiten unvollständig — andere Fahrt wählen.':
      'Times incomplete. Choose a different trip.',
  'Eingecheckt! 🎉': 'Checked in! 🎉',
  'Überschneidung': 'Overlap',
  'Du bist bereits für eine überlappende Fahrt eingecheckt. Trotzdem einchecken?':
      'You are already checked in to an overlapping trip. Check in anyway?',
  'Trotzdem': 'Anyway',
  'Bahnhof / Haltestelle': 'Station / stop',
  'Eingabe löschen': 'Clear input',
  'Abfahrten': 'Departures',
  'Gleis {platform}': 'Platform {platform}',
  'Ausstieg wählen': 'Choose where you get off',
  'Statustext (optional)': 'Status text (optional)',
  'Feed': 'Feed',
  'Freunde': 'Friends',
  'Global': 'Global',
  'Meine': 'Mine',
  'Noch nichts im Feed.\nFolge Leuten oder schau dir „Global" an.':
      'Nothing in the feed yet.\nFollow people or look at "Global".',
  'Gerade keine Check-ins.': 'No check-ins right now.',
  'Noch keine eigenen Fahrten.\nChecke im Zug über das Träwelling-Symbol ein.':
      'No trips of your own yet.\nCheck in on a train with the Träwelling icon.',
  'Feed konnte nicht geladen werden.': 'Could not load the feed.',
  'Suchen': 'Search',
  'Following': 'Following',
  'Follower': 'Followers',
  'Anfragen': 'Requests',
  'Du folgst noch niemandem.': 'You do not follow anyone yet.',
  'Noch keine Follower.': 'No followers yet.',
  'Fehler: {error}': 'Error: {error}',
  'Keine offenen Anfragen.': 'No open requests.',
  'Annehmen': 'Accept',
  'Ablehnen': 'Decline',
  'Angefragt': 'Requested',
  'Entfolgen': 'Unfollow',
  'Folgen': 'Follow',
  'Nutzer:in suchen': 'Search users',
  'Suche leeren': 'Clear search',
  'Zurück': 'Back',
  'Mindestens 2 Zeichen eingeben.': 'Enter at least 2 characters.',
  'Keine Treffer.': 'No results.',
  'Mit Träwelling verbinden': 'Connect with Träwelling',
  'Checke in deine Züge ein, teile deine Fahrten mit Freund:innen und folge anderen. Träwelling ist ein kostenloser, gemeinnütziger Check-in-Dienst für den ÖPNV.':
      'Check in to your trains, share your trips with friends and follow others. Träwelling is a free, non-profit check-in service for public transport.',
  'Verbinde…': 'Connecting…',
  'Du wirst zu traewelling.de weitergeleitet.':
      'You are sent to traewelling.de.',
  'unterwegs': 'travelling',
  'Punkte': 'Points',
  'Fahrten von Leuten, denen du folgst': 'Trips of people you follow',
  'Follower, Following & Anfragen': 'Followers, following & requests',
  'Tippe in der Zugansicht auf das Träwelling-Symbol – die Fahrt wird automatisch übernommen.':
      'Tap the Träwelling icon in the train view – the trip is filled in automatically.',
  'Meine letzten Fahrten': 'My recent trips',
  'Fahrten konnten nicht geladen werden.': 'Could not load trips.',
  'Noch keine Fahrten.': 'No trips yet.',
  'Live-Update testen': 'Test Live Update',
  'BahnCard-HTML exportieren': 'Export BahnCard HTML',
  'Persönliche Daten ausgeblendet — antippen zum Einblenden':
      'Personal data hidden. Tap to show.',
  'Persönliche Daten ausblenden': 'Hide personal data',
  'Kopieren': 'Copy',
  'Log ohne persönliche Daten kopiert': 'Log copied without personal data',
  'Log kopiert (mit Stationen & Nummern)':
      'Log copied (with stations & numbers)',
  'Leeren': 'Clear',
  'Noch keine Log-Einträge.\nFühre eine Suche oder Abfrage aus.':
      'No log entries yet.\nRun a search or a query.',
  'Live-Update gepostet — schau in die Statusleiste.':
      'Live Update posted. Look in the status bar.',
  'Gerät unterstützt es, aber Post abgelehnt (Reise evtl. schon vorbei).':
      'The device supports it, but the post was refused (the trip may be over).',
  'Dein Gerät promotet es nicht: Android 16 QPR1+/17 nötig und „Live Updates" für die App in den Benachrichtigungseinstellungen aktivieren.':
      'Your device does not promote it: you need Android 16 QPR1+/17, and you must turn on "Live Updates" for the app in the notification settings.',
  'Keine BahnCard geladen — erst Profil öffnen.':
      'No BahnCard loaded. Open Profile first.',
  'Export fehlgeschlagen: {error}': 'Export failed: {error}',
  'Anmeldung': 'Sign in',
  'DB-Konto': 'DB account',
  'Öffentlich': 'Public',
  'Nicht gelistet': 'Unlisted',
  'Nur Follower': 'Followers only',
  'Privat': 'Private',
  'Angemeldete': 'Signed-in users',
  'Schnell': 'Fast',
  'Du kennst die Bahnhöfe und gehst zügig.':
      'You know the stations and walk fast.',
  'Normal': 'Normal',
  'Mit Gepäck': 'With luggage',
  'Kinderwagen, kleine Schritte, Aufzüge.': 'Pram, small steps, lifts.',
  'Aufzug oder Rampe statt Treppe.': 'Lift or ramp instead of stairs.',
  'Barrierearm': 'Step-free',
  'Mehr Zeit': 'More time',
  'Keine': 'None',
  'BahnCard 25 (2. Kl)': 'BahnCard 25 (2nd cl.)',
  'BahnCard 25 (1. Kl)': 'BahnCard 25 (1st cl.)',
  'BahnCard 50 (2. Kl)': 'BahnCard 50 (2nd cl.)',
  'BahnCard 50 (1. Kl)': 'BahnCard 50 (1st cl.)',
  'Blau': 'Blue',
  'Silber': 'Silver',
  'Platin': 'Platinum',
};
