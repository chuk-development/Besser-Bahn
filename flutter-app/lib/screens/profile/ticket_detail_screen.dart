import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform, Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart'
    show AndroidWebViewController;

import '../../models/db_ticket.dart';
import '../../models/journey.dart';
import '../../providers/account_provider.dart';
import '../../providers/service_providers.dart';
import '../connection_search/connection_detail_screen.dart';
import 'widgets/bahncard_view.dart' show openFirstBahnCardControl;
import 'widgets/kci_bar.dart';
import '../../widgets/add_ticket_dialog.dart';
import '../../widgets/app_nav_bar.dart';
import '../../core/extensions.dart';
import '../../l10n/l10n.dart';

/// Entry point for a booked ticket from the Reisen tab. Loads the ticket,
/// parses its `verbindung` into a [Journey], then defers to
/// [ConnectionDetailScreen] — so a bought ticket reads the *same* Reiseplan
/// view as a search result. From there, the AppBar's Ticket icon opens
/// [TicketViewScreen] (the official Handyticket WebView).
class TicketDetailScreen extends ConsumerWidget {
  final String auftragsnummer;
  final String kundenwunschId;

  const TicketDetailScreen({
    super.key,
    required this.auftragsnummer,
    required this.kundenwunschId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = '$auftragsnummer/$kundenwunschId';
    final ticket = ref.watch(ticketProvider(key));
    return ticket.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(tr('Reiseplan'))),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: Text(tr('Reiseplan'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  tr('Ticket konnte nicht geladen werden.\n{error}', {
                    'error': e,
                  }),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(ticketProvider(key)),
                  child: Text(tr('Erneut versuchen')),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (t) {
        Journey? j;
        final v = t.verbindungJson;
        if (v != null) {
          try {
            j = ref.read(vendoServiceProvider).parseConnection(v);
          } catch (_) {
            /* fall through */
          }
        }
        if (j == null) {
          // No usable Reiseplan in this ticket — go straight to the official
          // Handyticket view so the user can at least show it.
          return TicketViewScreen(
            ticketRef: (
              auftragsnummer: auftragsnummer,
              kundenwunschId: kundenwunschId,
            ),
          );
        }
        return ConnectionDetailScreen(
          journey: j,
          ticketRef: (
            auftragsnummer: auftragsnummer,
            kundenwunschId: kundenwunschId,
          ),
        );
      },
    );
  }
}

// ===========================================================================
// TicketViewScreen — the official Handyticket WebView, opened from the
// AppBar "Ticket" action on a booked Reiseplan.
// ===========================================================================

class TicketViewScreen extends ConsumerWidget {
  final TicketRef ticketRef;
  const TicketViewScreen({super.key, required this.ticketRef});

  static bool get _webViewSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = '${ticketRef.auftragsnummer}/${ticketRef.kundenwunschId}';
    final ticket = ref.watch(ticketProvider(key));
    final reservations = ticket.asData?.value.reservierungen ?? const [];
    final loggedIn = ref.watch(dbAuthProvider).isLoggedIn;
    final manual = (ref.watch(manualOrdersProvider).asData?.value ?? const [])
        .any((o) => o.auftragsnummer == ticketRef.auftragsnummer);

    return Scaffold(
      // Theme background (the dark/brown app surface) shows between the two
      // white cards below — matches the DB Navigator's structure where the
      // ticket sits visually separate from the validity header.
      appBar: AppBar(
        title: const Text('Ticket'),
        actions: [
          // Conductors usually want BOTH the ticket and the BahnCard during
          // inspection. The action is always visible when signed in so the
          // user never has to hunt for it; the tap path handles loading /
          // empty / error states with explicit snackbars.
          if (loggedIn)
            IconButton(
              icon: const Icon(Icons.credit_card),
              tooltip: tr('BahnCard · Kontrolle'),
              onPressed: () => openFirstBahnCardControl(context, ref),
            ),
          if (reservations.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.event_seat_outlined),
              tooltip: tr('Reservierte Sitzplätze'),
              onPressed: () => _showReservations(context, reservations),
            ),
          // Added by order number + surname: only this device knows it, so
          // only here can it be dropped again.
          if (manual)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: tr('Von diesem Gerät entfernen'),
              onPressed: () async {
                final router = GoRouter.of(context);
                final removed = await confirmRemoveManualTicket(
                  context,
                  ref,
                  ticketRef.auftragsnummer,
                );
                if (removed) router.go('/journeys');
              },
            ),
        ],
      ),
      body: ticket.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr('Ticket konnte nicht geladen werden.\n{error}', {'error': e}),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (t) => _body(context, t),
      ),
    );
  }

  Widget _body(BuildContext context, DbTicket t) {
    return Column(
      children: [
        // White status block, edge-to-edge, square corners — the only "brown"
        // surface visible is the AppBar at the top and the horizontal stripe
        // between this block and the ticket. Matches the official app.
        ColoredBox(
          color: Colors.white,
          child: _TicketStatusBlock(ticket: t),
        ),
        // Komfort-Check-in — renders nothing when the ticket has none.
        KomfortCheckinBar(
          ticketKey: '${ticketRef.auftragsnummer}/${ticketRef.kundenwunschId}',
          ticket: t,
        ),
        // Themed horizontal divider stripe ("die kleine Lücke mit dem braunen
        // wieder, so 1 cm") — only the gap is themed; sides stay white.
        const SizedBox(height: 16),
        // White ticket card, also edge-to-edge + square, with comfortable
        // inner padding so the Aztec/QR has breathing room on all sides.
        Expanded(
          child: ColoredBox(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: (_webViewSupported && t.ticketHtml != null)
                  ? _OfficialTicketWebView(html: t.ticketHtml!)
                  : _FallbackTicket(ticket: t),
            ),
          ),
        ),
      ],
    );
  }

  void _showReservations(
    BuildContext context,
    List<DbReservierung> reservations,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Deine Reservierung'),
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  for (final r in reservations)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.train,
                                  size: 20,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  r.trainLabel,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ],
                            ),
                            if (r.vonName != null || r.nachName != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${r.vonName ?? ''} → ${r.nachName ?? ''}',
                                semanticsLabel: tr('von {from} nach {to}', {
                                  'from': r.vonName ?? '',
                                  'to': r.nachName ?? '',
                                }),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.outline,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  Icons.event_seat,
                                  size: 20,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    r.plaetze.isEmpty
                                        ? tr('{n} Platz reserviert', {
                                            'n': r.anzahlPlaetze,
                                          })
                                        : r.seatLabel,
                                    style: theme.textTheme.bodyLarge,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// --- Ticket status header (matches DB Navigator's dark block) --------------

/// White validity card above the ticket, mirroring the DB Navigator layout:
/// top row is gültig-ab date (left) + Auftrags-Nr (right, tabular), big
/// tariff line, route line small/secondary, and a status line at the bottom
/// (red "Ticket nicht mehr gültig" / "Ticket storniert", or green "Ticket
/// gültig" with a pulsing dot) — all on white with dark text so it sits
/// cleanly on top of the app's themed background.
class _TicketStatusBlock extends StatelessWidget {
  final DbTicket ticket;
  const _TicketStatusBlock({required this.ticket});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final expired =
        ticket.gueltigBis != null && now.isAfter(ticket.gueltigBis!);
    final stornoed = ticket.status.toUpperCase() == 'STORNIERT';
    final valid = !expired && !stornoed;

    final statusColor = stornoed || expired
        ? const Color(0xFFD32011) // red
        : const Color(0xFF0E7A2C); // green
    final res = ticket.isReservationOnly;
    final statusText = stornoed
        ? (res ? tr('Reservierung storniert') : tr('Ticket storniert'))
        : expired
        ? (res
              ? tr('Reservierung nicht mehr gültig')
              : tr('Ticket nicht mehr gültig'))
        : (res ? tr('Reservierung gültig') : tr('Ticket gültig'));

    final date = ticket.gueltigAb != null
        ? DateFormat('dd.MM.yyyy').format(ticket.gueltigAb!.berlin)
        : '';
    // The class is only appended when the order actually states one — a
    // ticket whose payload carries no class must not be labelled "2.Kl" (#99).
    final klasse = ticket.hasClass
        ? (ticket.firstClass ? tr('1.Kl') : tr('2.Kl'))
        : null;
    final name = ticket.angebotsname?.trim().isNotEmpty == true
        ? ticket.angebotsname!
        : ticket.isReservationOnly
        ? tr('Sitzplatzreservierung')
        : tr('Einzelkarte');
    final tariff = klasse == null ? name : '$name $klasse';
    // Prefer the station name + Haltestellen-Nummer printed on the ticket
    // ("Raisdorf (5120) → Kaltenkirchen (617)"), with the bare JSON names
    // ("Raisdorf · Kaltenkirchen") as a fallback when the HTML isn't there.
    final from = ticket.routeFrom;
    final to = ticket.routeTo;
    String formatStop(({String name, String? id})? r, String? fallback) {
      if (r == null) return fallback ?? '—';
      return r.id != null ? '${r.name} (${r.id})' : r.name;
    }

    final route =
        (from == null &&
            to == null &&
            ticket.vonName == null &&
            ticket.nachName == null)
        ? ''
        : '${formatStop(from, ticket.vonName)} → '
              '${formatStop(to, ticket.nachName)}';

    // One sentence for TalkBack, status first — that is what a conductor
    // check is about. On screen the status is also a colour and a pulsing dot;
    // "2.Kl" and "→" would be read as abbreviations and symbol names (#74).
    final spokenRoute =
        (from == null &&
            to == null &&
            ticket.vonName == null &&
            ticket.nachName == null)
        ? null
        : tr('von {from} nach {to}', {
            'from': from?.name ?? ticket.vonName ?? tr('unbekannt'),
            'to': to?.name ?? ticket.nachName ?? tr('unbekannt'),
          });
    final spoken = [
      statusText,
      name,
      if (ticket.hasClass)
        ticket.firstClass ? tr('1. Klasse') : tr('2. Klasse'),
      if (date.isNotEmpty) tr('gültig ab {date}', {'date': date}),
      ?spokenRoute,
      tr('Auftrag {number}', {'number': ticket.auftragsnummer}),
    ].join(', ');

    return Semantics(
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Date · Auftrags-Nr (small, two-up).
            Row(
              children: [
                Text(
                  date,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  ticket.auftragsnummer,
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Tariff (the headline).
            Text(
              tariff,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (route.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                route,
                style: const TextStyle(color: Colors.black54, fontSize: 12),
              ),
            ],
            const SizedBox(height: 8),
            // Status text — red when expired/storniert, green when valid; a
            // small pulsing dot rides next to the valid state as a cheap "live"
            // proof a screenshot can't fake.
            Row(
              children: [
                if (valid) ...[
                  const _LiveDot(),
                  const SizedBox(width: 6),
                ] else ...[
                  Icon(
                    stornoed ? Icons.info : Icons.cancel,
                    color: statusColor,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Pulsing dot — only animation in the new status block. Cheap proof of life
/// (a screenshot can't pulse) without the noisy moving banner.
class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.35, end: 1.0).animate(_ctrl),
    child: Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(
        color: Color(0xFF6CE07A),
        shape: BoxShape.circle,
      ),
    ),
  );
}

// --- WebView ----------------------------------------------------------------

class _OfficialTicketWebView extends StatefulWidget {
  final String html;
  const _OfficialTicketWebView({required this.html});

  @override
  State<_OfficialTicketWebView> createState() => _OfficialTicketWebViewState();
}

class _OfficialTicketWebViewState extends State<_OfficialTicketWebView> {
  late final WebViewController _controller;

  /// Hides the Android WebView's overlay scrollbar AND the WebKit scroll
  /// gutter (the thin grey strip the user sees on the right). Scrolling
  /// itself stays on — only the chrome goes away.
  static const _hideScrollbarsCss =
      '<style>'
      'html,body{scrollbar-width:none;-ms-overflow-style:none;}'
      'html::-webkit-scrollbar,body::-webkit-scrollbar{display:none;width:0;}'
      '</style>';

  @override
  void initState() {
    super.initState();
    final html = widget.html.contains('</head>')
        ? widget.html.replaceFirst('</head>', '$_hideScrollbarsCss</head>')
        : '$_hideScrollbarsCss${widget.html}';
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(Colors.white)
      ..loadHtmlString(html);
    // The Android system WebView draws its OWN overlay scrollbar during a
    // scroll gesture — CSS alone can't kill that, the platform view has to.
    // Cast to the platform-specific controller and disable the scroll chrome
    // on both axes. No-op on iOS / desktop / web.
    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setVerticalScrollBarEnabled(false);
      platform.setHorizontalScrollBarEnabled(false);
    }
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(
    controller: _controller,
    // Claim vertical drag so the WebView's internal scroll always wins —
    // without this any ancestor scrollable could steal the gesture and the
    // ticket appears stuck (the bug the user reported).
    gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
      Factory<VerticalDragGestureRecognizer>(
        () => VerticalDragGestureRecognizer(),
      ),
    },
  );
}

// --- Native fallback (desktop/web) -----------------------------------------

class _FallbackTicket extends StatelessWidget {
  final DbTicket ticket;
  const _FallbackTicket({required this.ticket});

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 32 + AppNavBar.insetOf(context)),
      children: [
        Card(
          margin: EdgeInsets.zero,
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                if (t.barcode != null)
                  Image.memory(
                    t.barcode!,
                    semanticLabel: tr('Ticket-Barcode zum Vorzeigen'),
                    width: 220,
                    height: 220,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      // A reservation alone is no ticket, so there is nothing
                      // to scan — say so instead of looking broken (#105).
                      t.isReservationOnly
                          ? tr(
                              'Reine Sitzplatzreservierung – kein Fahrschein, daher kein Barcode.',
                            )
                          : tr('Kein Barcode in diesem Ticket.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  tr('Auftrag {number}', {'number': t.auftragsnummer}),
                  style: const TextStyle(color: Colors.black87),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              if (t.angebotsname != null)
                _row(
                  theme,
                  Icons.local_offer_outlined,
                  tr('Tarif'),
                  t.angebotsname!,
                ),
              if (t.hasClass)
                _row(
                  theme,
                  Icons.event_seat_outlined,
                  tr('Klasse'),
                  t.firstClass ? tr('1. Klasse') : tr('2. Klasse'),
                ),
              _row(theme, Icons.group_outlined, tr('Reisende'), t.reisendeText),
              if (t.gueltigAb != null)
                _row(
                  theme,
                  Icons.schedule,
                  tr('Gültig ab'),
                  DateFormat('dd.MM.yyyy, HH:mm').format(t.gueltigAb!.berlin),
                ),
              if (t.gueltigBis != null)
                _row(
                  theme,
                  Icons.event_busy_outlined,
                  tr('Gültig bis'),
                  DateFormat('dd.MM.yyyy, HH:mm').format(t.gueltigBis!.berlin),
                ),
              _row(theme, Icons.verified_outlined, tr('Status'), t.status),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(ThemeData theme, IconData icon, String label, String value) =>
      ListTile(
        leading: Icon(icon, color: theme.colorScheme.primary),
        title: Text(label, style: theme.textTheme.bodySmall),
        subtitle: Text(value, style: theme.textTheme.bodyLarge),
      );
}
