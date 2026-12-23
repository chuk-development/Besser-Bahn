import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/platform_train.dart' show ExitSide;
import '../../core/train_dimensions.dart';
import '../../models/coach_sequence.dart';
import '../../models/station.dart';
import '../../models/station_map.dart';
import '../../models/walking_route.dart';
import '../../providers/service_providers.dart';
import '../../providers/station_map_provider.dart';
import '../../services/location_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_map.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/bay_departures_sheet.dart';
import '../../widgets/app_menu_button.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/bahnhof_search_bar.dart';
import '../../widgets/glass_switcher.dart';
import '../../widgets/station_search_field.dart';
import '../../l10n/l10n.dart';

/// Highlight colour for a journey role: Einstieg green, Ausstieg red, Umstieg
/// amber. Null = not a highlight. One source for markers + section bands.
Color? roleColor(GleisRole role) => switch (role) {
  GleisRole.board => const Color(0xFF2E9E5B),
  GleisRole.alight => Colors.red,
  GleisRole.transfer => Colors.amber.shade700,
  GleisRole.none => null,
};

/// Marker/legend colour per POI type, matching bahnhof.de: tracks red,
/// sectors dark, everything else DB blue.
Color _poiColor(String type) {
  switch (type) {
    case 'PLATFORM':
      return AppColors.dbRed;
    case 'PLATFORM_SECTOR_CUBE':
      return Colors.black54;
    default:
      return AppColors.dbBlue;
  }
}

/// Live indoor station map ("Bahnhofskarte"), scraped from bahnhof.de.
///
/// Pick a station, get its Gleise, lifts, stairs, exits etc. plotted on an
/// OpenStreetMap layer with a floor switcher — an open alternative to the
/// official DB app's station map.
class StationMapScreen extends ConsumerStatefulWidget {
  /// Opened for one specific station from a journey/stop (pushed full-screen):
  /// hide the station search field and the app overflow menu — the screen is
  /// just this station's map, not a place to browse other stations or settings.
  final bool dedicated;

  /// When embedded in the combined "Bahnhof" screen, drop our own AppBar — the
  /// parent screen's floating switcher is the chrome there.
  final bool embedded;

  const StationMapScreen({
    super.key,
    this.dedicated = false,
    this.embedded = false,
  });

  @override
  ConsumerState<StationMapScreen> createState() => _StationMapScreenState();
}

class _StationMapScreenState extends ConsumerState<StationMapScreen> {
  final _mapController = MapController();

  /// Which of the two map instances this screen drives: the Bahnhof tab's, or
  /// the one opened from a trip. Keeping them apart is the whole point — see
  /// [dedicatedStationMapProvider] (#54).
  NotifierProvider<StationMapNotifier, StationMapState> get _provider =>
      widget.dedicated ? dedicatedStationMapProvider : stationMapProvider;

  /// POI tapped on the map; shown as an inline card, not a bottom sheet.
  MapPoi? _selectedPoi;

  /// The user's last device fix (blue dot). Null until they tap "Mein Standort".
  UserFix? _userFix;

  /// True while a location request is in flight (spinner on the button).
  bool _locating = false;

  /// Whether the DB indoor floor-plan overlay is shown. Defaults to on (the
  /// existing behaviour); the rider can turn it off to compare against the bare
  /// OSM base map + our own Gleis/sector markers and to-scale train.
  bool _showIndoor = true;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  /// Open what the rider picked in the search field.
  ///
  /// The map is keyed by station name (bahnhof.de), so an address or POI has
  /// nothing to open — but it is exactly the case the rider needs: "here is the
  /// Arbeitsamt, which stop do I get off at?". Resolve the nearest stops to its
  /// coordinates and open the closest one, saying which address it belongs to.
  Future<void> _openLocation(
    Station picked,
    StationMapNotifier notifier,
  ) async {
    if (picked.isStop) {
      notifier.loadForStation(picked);
      return;
    }
    if (!picked.hasLocation) return;
    List<Station> near = const [];
    try {
      near = await ref
          .read(hafasServiceProvider)
          .nearbyStations(
            latitude: picked.latitude!,
            longitude: picked.longitude!,
            results: 5,
            distance: 2000,
          );
    } catch (_) {
      // handled as "nothing found" below
    }
    if (!mounted) return;
    if (near.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Keine Haltestelle im Umkreis von 2 km um „{place}" gefunden.', {
              'place': picked.name,
            }),
          ),
        ),
      );
      return;
    }
    notifier.loadForStation(near.first);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('Nächste Haltestelle zu „{place}": {stop}', {
            'place': picked.name,
            'stop': near.first.name,
          }),
        ),
      ),
    );
  }

  /// Where the rider needs to get to: the highlighted boarding Gleis if we
  /// came from a journey, otherwise the station centre.
  LatLng _targetFor(StationMap map) =>
      ref.read(_provider).highlightPoi?.latLng ?? map.center;

  /// DB's real walking route from the fix to the target (#21), once it lands.
  /// Null → the map keeps the dotted straight line.
  WalkingRoute? _walkingRoute;

  /// Ask DB how to actually walk there. Fire-and-forget on top of the fix: the
  /// blue dot and the direction line are already drawn, so this only ever
  /// upgrades them — a failure or a slow answer costs nothing.
  Future<void> _loadWalkingRoute(UserFix fix, LatLng target) async {
    try {
      final route = await ref
          .read(vendoServiceProvider)
          .calculateWalkingRoute(
            fromLat: fix.latLng.latitude,
            fromLon: fix.latLng.longitude,
            toLat: target.latitude,
            toLon: target.longitude,
          );
      // A newer fix may have landed while this was in flight; that one owns the
      // route now.
      if (!mounted || _userFix != fix) return;
      setState(() => _walkingRoute = route);
    } catch (_) {
      // The straight line is still on screen — nothing to say.
    }
  }

  /// Request the device location and frame it together with the target so the
  /// rider sees where they are and roughly which way to walk.
  Future<void> _locateMe(StationMap map) async {
    setState(() => _locating = true);
    try {
      final fix = await ref.read(locationServiceProvider).currentFix();
      if (!mounted) return;
      setState(() {
        _userFix = fix;
        // Belongs to the old fix — drop it before the new one lands, or the
        // map briefly draws a route from where the rider used to be.
        _walkingRoute = null;
      });
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([fix.latLng, _targetFor(map)]),
          padding: const EdgeInsets.all(72),
          maxZoom: 18.5,
        ),
      );
      unawaited(_loadWalkingRoute(fix, _targetFor(map)));
    } on LocationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Standort konnte nicht ermittelt werden.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// What the map should show for [map]: the Gleise and sections of the trip it
  /// was opened from, else the station. A null `fit` means `center` at `zoom`.
  ({CameraFit? fit, LatLng center, double zoom}) _view(StationMap map) {
    final s = ref.read(_provider);
    final hl = s.highlightPoi;
    // Transfer: frame both the Ausstieg and Einstieg Gleise together.
    // Boarding section known → frame the whole section range on the platform.
    final sec = s.secondaryHighlightPoi;
    final transfer = hl != null && sec != null;
    final points = [
      if (transfer)
        sec.latLng
      else
        for (final e in s.highlightSectionLine) e.pos,
    ];
    if (points.isNotEmpty) {
      return (
        fit: CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([...points, ?hl?.latLng]),
          padding: EdgeInsets.all(transfer ? 72 : 64),
          maxZoom: 18.5,
        ),
        center: map.center,
        zoom: 17.5,
      );
    }
    // Prefer the highlighted boarding Gleis (journey context) over the centre.
    return (
      fit: null,
      center: hl?.latLng ?? map.center,
      zoom: hl != null ? 18.5 : 17.5,
    );
  }

  void _recenter(StationMap map) {
    final view = _view(map);
    final fit = view.fit;
    fit != null
        ? _mapController.fitCamera(fit)
        : _mapController.move(view.center, view.zoom);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_provider);
    final notifier = ref.read(_provider.notifier);
    final map = state.map;

    // Re-centre whenever a new station finishes loading.
    ref.listen(_provider.select((s) => s.map), (prev, next) {
      if (next != null && next != prev) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _recenter(next));
      }
    });

    // Legend/banner shared by both layouts.
    Widget? overlayNotice() {
      if (state.secondaryGleis != null && map != null) {
        return _transferLegend(context, state);
      }
      if (state.highlightGleis != null && map != null) {
        return _BoardingBanner(
          gleis: state.highlightGleis!,
          section: state.highlightSection,
          role: state.highlightRole,
          note: state.transferNote,
          trainLabel: state.trainLabel,
          exitSide: state.highlightExitSide,
        );
      }
      return null;
    }

    // Out-of-service lifts/escalators (#73). When a boarding Gleis is
    // highlighted, warn only about the facilities serving it; otherwise list
    // the station's out-of-service ones.
    Widget? facilityNotice() {
      if (map == null) return null;
      final gleis = state.highlightGleis ?? state.secondaryGleis;
      final broken = gleis != null
          ? map.outOfServiceForGleise({gleis})
          : map.outOfServiceFacilities;
      if (broken.isEmpty) return null;
      return _FacilityWarning(facilities: broken);
    }

    // Embedded (Karte tab): the map fills the whole screen as a background and
    // the search + notices float on glass over it — the same "content runs
    // behind the chrome" idea as the connection search and the nav bar.
    if (widget.embedded) {
      final notice = overlayNotice();
      final facility = facilityNotice();
      return Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(child: _buildBody(context, state, notifier)),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              // Clear the floating switcher (which sits above this view).
              child: Padding(
                padding: EdgeInsets.only(top: GlassSwitcher.insetOf(context)),
                child: Column(
                  children: [
                    // The shared shell, not a hand-rolled panel: Zug and
                    // Abfahrten use the same one, so all three searches sit at
                    // the same height and have the same frame.
                    BahnhofSearchBar(
                      child: StationSearchField(
                        hint: tr('Bahnhof, Adresse oder Ort…'),
                        prefixIcon: Icons.location_city,
                        initialStation: state.station,
                        onSelected: (s) => _openLocation(s, notifier),
                        dense: true,
                        bare: true,
                      ),
                    ),
                    // Both notices get the search bar's own inner padding.
                    // Without it the text and the icon sat flush against the
                    // rounded edge and read as squeezed/cut off.
                    if (notice != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: GlassPanel(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: notice,
                          ),
                        ),
                      ),
                    if (facility != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: GlassPanel(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: facility,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Dedicated per-journey map: keeps its AppBar and the simple stacked layout.
    return Scaffold(
      appBar: AppBar(
        title: Text(state.station?.name ?? tr('Bahnhofskarte')),
        actions: [if (!widget.dedicated) const AppMenuButton()],
      ),
      body: Column(
        children: [
          if (!widget.dedicated)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: StationSearchField(
                hint: tr('Bahnhof, Adresse oder Ort…'),
                prefixIcon: Icons.location_city,
                initialStation: state.station,
                onSelected: (s) => _openLocation(s, notifier),
                dense: true,
              ),
            ),
          if (overlayNotice() != null) overlayNotice()!,
          if (facilityNotice() != null) facilityNotice()!,
          Expanded(child: _buildBody(context, state, notifier)),
        ],
      ),
    );
  }

  /// "Gleis 7 G-I" / "Gleis 14" label for a banner chip.
  String _gleisLabel(String? g, ({String start, String end})? s) {
    if (g == null) return '';
    return s == null
        ? tr('Gleis {platform}', {'platform': g})
        : tr('Gleis {platform} {from}-{to}', {
            'platform': g,
            'from': s.start,
            'to': s.end,
          });
  }

  /// Colour-matched transfer legend: red Ausstieg → green Einstieg, so the
  /// banner and the map markers read as the same thing.
  Widget _transferLegend(BuildContext context, StationMapState state) {
    Widget chip(IconData icon, String role, String gleis, Color color) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: Colors.white),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      role,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      gleis,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final legend = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          chip(
            Icons.logout,
            tr('Ausstieg'),
            _gleisLabel(state.secondaryGleis, state.secondarySection),
            roleColor(GleisRole.alight)!,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(Icons.arrow_forward, size: 18),
          ),
          chip(
            Icons.login,
            tr('Einstieg'),
            _gleisLabel(state.highlightGleis, state.highlightSection) +
                switch (state.highlightExitSide) {
                  ExitSide.right => tr('  ·  rechts'),
                  ExitSide.left => tr('  ·  links'),
                  ExitSide.unknown => '',
                },
            roleColor(GleisRole.board)!,
          ),
        ],
      ),
    );
    return legend;
  }

  Widget _buildBody(
    BuildContext context,
    StationMapState state,
    StationMapNotifier notifier,
  ) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null) {
      // No indoor station plan (typical for bus stops, tram halts and stations
      // bahnhof.de hides). If we at least know where the stop IS, don't dead-end
      // on an error — drop to a plain OSM map with a pin on its coordinates.
      final st = state.station;
      if (st != null && st.hasLocation) {
        return _FallbackLocationMap(
          station: st,
          note: state.highlightGleis != null
              ? tr('Gleis {platform}', {'platform': state.highlightGleis})
              : null,
        );
      }
      return _Message(
        icon: Icons.map_outlined,
        title: tr('Keine Karte'),
        subtitle: state.error!,
      );
    }
    final map = state.map;
    if (map == null) {
      return _Message(
        icon: Icons.location_city,
        title: tr('Bahnhof wählen'),
        subtitle: tr(
          'Suche einen Bahnhof, um seine Karte mit Gleisen, Aufzügen und Ausgängen zu sehen.',
        ),
      );
    }

    // The map itself runs full-bleed under the floating nav bar (that's the
    // point of the glass), but the controls anchored to the bottom edge would
    // sit under it forever — lift them by the bar's footprint.
    final navInset = AppNavBar.insetOf(context);
    // Only read when the map first appears: it opens right where it belongs
    // instead of loading the station centre first and then moving.
    final start = _view(map);

    return Stack(
      children: [
        AppMap(
          controller: _mapController,
          initialCenter: start.center,
          initialZoom: start.zoom,
          initialCameraFit: start.fit,
          minZoom: 13,
          maxZoom: 20,
          // Indoor floor plan for the selected floor (building outline, platform
          // halls, track geometry) — swapped in place when the floor changes.
          // Passing null hides it (the user toggle below), leaving the OSM base
          // map, our Gleis/sector markers and the to-scale train.
          indoorLevel: _showIndoor ? state.selectedLevel : null,
          dbAttribution: _showIndoor,
          // Tapping empty map dismisses the inline POI card.
          onTap: (_, _) {
            if (_selectedPoi != null) setState(() => _selectedPoi = null);
          },
          children: [
            // No Wagenreihung for this train → still draw a *train*: a single
            // curved body following the platform's sector cubes, NOT a bare
            // line. When the per-car train is drawn (below) these are empty.
            if (state.boardingGenericBody.length >= 3)
              PolygonLayer(
                polygons: [
                  _genericBodyPolygon(
                    state.boardingGenericBody,
                    roleColor(state.highlightRole) ?? Colors.amber.shade700,
                  ),
                ],
              ),
            if (state.secondaryGenericBody.length >= 3)
              PolygonLayer(
                polygons: [
                  _genericBodyPolygon(
                    state.secondaryGenericBody,
                    roleColor(state.secondaryRole) ?? Colors.red,
                  ),
                ],
              ),
            // The train(s) drawn to scale, top-down, on the platform — one
            // filled car per Wagen (class colour), the rider's portion bright
            // and the rest dimmed, end cars with a rounded snout. On a transfer
            // both the Ausstieg and Einstieg trains are shown on their Gleise.
            if (state.boardingTrainCars.isNotEmpty) ...[
              PolygonLayer(
                polygons: _trainCarPolygons(state.boardingTrainCars),
              ),
              MarkerLayer(
                markers: _trainNumberMarkers(state.boardingTrainCars),
              ),
            ],
            if (state.secondaryTrainCars.isNotEmpty) ...[
              PolygonLayer(
                polygons: _trainCarPolygons(state.secondaryTrainCars),
              ),
              MarkerLayer(
                markers: _trainNumberMarkers(state.secondaryTrainCars),
              ),
            ],
            MarkerLayer(
              markers: _markers(context, state.visiblePois, state.station),
            ),
            // "Ausstieg"/"Einstieg" labels floating above the two Gleise so
            // the map itself says which is which.
            if (state.secondaryGleis != null)
              MarkerLayer(markers: _roleTagMarkers(state)),
            // "Mein Standort": the direction line to the target, the GPS
            // accuracy circle, and the blue dot — drawn on top of the POIs.
            if (_userFix != null)
              ...mapLocateLayers(
                fix: _userFix!,
                target: _targetFor(map),
                walkingRoute: _walkingRoute?.points
                    .map((p) => LatLng(p.lat, p.lon))
                    .toList(),
              ),
          ],
        ),
        Positioned(
          left: 8,
          top: 8,
          bottom: 8 + navInset,
          // Centre vertically and let the switcher size to its floor count —
          // no full-height stretch.
          child: Align(
            alignment: Alignment.centerLeft,
            child: _LevelSwitcher(
              map: map,
              selected: state.selectedLevel,
              onSelect: notifier.selectLevel,
            ),
          ),
        ),
        Positioned(
          right: 8,
          bottom: 8 + navInset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              // "Mein Standort" — request GPS and frame you + your target. Sits
              // here with the other map controls (was pinned top-right, where it
              // rode too high and collided with the floating search/switcher).
              MapLocateButton(busy: _locating, onPressed: () => _locateMe(map)),
              const SizedBox(height: 8),
              // Frame the station (or the Gleis this map was opened for) again.
              //
              // Lives on the map, with the map's other controls, rather than in
              // a strip of chrome above it: it acts on the map, and the strip is
              // gone. Bottom-anchored *above the nav bar's footprint*
              // (`navInset`) — the glass pill floats over this map, so a control
              // pinned to the raw bottom edge would sit under it forever. Away
              // from the top edge as well, which is where the floating switcher
              // is now.
              GlassIconButton(
                tooltip: tr('Auf Karte zentrieren'),
                // A framing/centre glyph — distinct from the "Mein Standort" GPS
                // crosshair so the two buttons no longer look identical.
                icon: const Icon(Icons.center_focus_strong),
                onPressed: () => _recenter(map),
              ),
              const SizedBox(height: 8),
              // Toggle the DB indoor floor plan; the OSM base map, Gleis numbers
              // and A–I sectors stay regardless.
              _IndoorToggle(
                on: _showIndoor,
                onTap: () => setState(() => _showIndoor = !_showIndoor),
              ),
              const SizedBox(height: 8),
              _Legend(
                categories: map.categoriesOnLevel(state.selectedLevel ?? ''),
                hidden: state.hiddenCategories,
                onToggle: notifier.toggleCategory,
              ),
            ],
          ),
        ),
        // How far you still have to walk to the target.
        if (_userFix != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 16 + navInset,
            child: Center(child: _DistanceChip(metres: _distanceToTarget(map))),
          ),
        // Inline POI card — shown over the map (not a bottom sheet).
        if (_selectedPoi != null)
          Positioned(
            left: 60,
            right: 60,
            top: 8,
            child: _PoiCard(
              poi: _selectedPoi!,
              onClose: () => setState(() => _selectedPoi = null),
            ),
          ),
      ],
    );
  }

  List<Marker> _markers(
    BuildContext context,
    List<MapPoi> pois,
    Station? station,
  ) {
    final mapState = ref.read(_provider);
    // Transfer mode (two Gleise highlighted) → grey out the OTHER red platform
    // pills so the red Ausstieg highlight actually stands out.
    final transferMode = mapState.secondaryGleis != null;
    // Phones get smaller markers — the desktop sizes crowd a small screen.
    final compact = MediaQuery.of(context).size.shortestSide < 600;
    return [
      for (final poi in pois)
        Marker(
          point: poi.latLng,
          width: poi.isPlatform ? (compact ? 38 : 46) : (compact ? 27 : 34),
          height: compact ? 27 : 34,
          child: GestureDetector(
            // Gleise / transit bays open their live departures straight away;
            // everything else shows the small inline info card.
            onTap: () {
              if (station != null && kDepartureCategories.contains(poi.type)) {
                setState(() => _selectedPoi = null);
                _showBayDepartures(poi, station);
              } else {
                setState(() => _selectedPoi = poi);
              }
            },
            child: _PoiMarker(
              poi: poi,
              compact: compact,
              selected: identical(poi, _selectedPoi),
              highlightRole: mapState.roleForPoi(poi),
              dimmed:
                  transferMode &&
                  poi.isPlatform &&
                  mapState.roleForPoi(poi) == GleisRole.none,
            ),
          ),
        ),
    ];
  }

  /// A single filled, role-coloured train body for a Gleis we have no
  /// Wagenreihung for — same top-down look as the per-car train, one piece.
  Polygon _genericBodyPolygon(List<LatLng> outline, Color color) => Polygon(
    points: outline,
    color: color.withValues(alpha: 0.55),
    borderColor: Colors.white.withValues(alpha: 0.9),
    borderStrokeWidth: 1.2,
  );

  /// Filled, class-coloured car polygons for the to-scale platform train. The
  /// rider's portion (a wing train) is opaque; other portions are dimmed.
  List<Polygon> _trainCarPolygons(
    List<({List<LatLng> outline, Coach coach, bool boarding})> cars,
  ) {
    final anyOff = cars.any((c) => !c.boarding);
    return [
      for (final car in cars)
        Polygon(
          points: car.outline,
          color: coachColor(
            car.coach,
          ).withValues(alpha: (anyOff && !car.boarding) ? 0.35 : 0.92),
          borderColor: Colors.white.withValues(alpha: 0.9),
          borderStrokeWidth: 1,
        ),
    ];
  }

  /// Wagon-number labels centred on each car of the platform train, so the
  /// rider can see which Wagen stops where.
  List<Marker> _trainNumberMarkers(
    List<({List<LatLng> outline, Coach coach, bool boarding})> cars,
  ) {
    final out = <Marker>[];
    for (final car in cars) {
      if (car.coach.wagonNumber <= 0 || car.outline.isEmpty) continue;
      var lat = 0.0, lng = 0.0;
      for (final p in car.outline) {
        lat += p.latitude;
        lng += p.longitude;
      }
      final c = LatLng(lat / car.outline.length, lng / car.outline.length);
      out.add(
        Marker(
          point: c,
          width: 22,
          height: 16,
          child: Center(
            child: Text(
              '${car.coach.wagonNumber}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.onClass(
                  coachColor(car.coach),
                ).withValues(alpha: car.boarding ? 1 : 0.6),
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  /// Floating "Ausstieg" (red) / "Einstieg" (green) labels above the two
  /// highlighted Gleise, so the map is self-explanatory.
  List<Marker> _roleTagMarkers(StationMapState s) {
    final out = <Marker>[];
    void add(MapPoi? poi, GleisRole role, String text) {
      final c = roleColor(role);
      if (poi == null || c == null) return;
      out.add(
        Marker(
          point: poi.latLng,
          width: 100,
          height: 64,
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: [
                    BoxShadow(color: c.withAlpha(120), blurRadius: 6),
                  ],
                ),
                child: Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    add(s.secondaryHighlightPoi, s.secondaryRole, tr('Ausstieg'));
    add(s.highlightPoi, s.highlightRole, tr('Einstieg'));
    return out;
  }

  /// Straight-line distance (metres) from the user's fix to the target.
  double _distanceToTarget(StationMap map) =>
      const Distance().as(LengthUnit.Meter, _userFix!.latLng, _targetFor(map));

  /// The classic "blue dot" for the user's own position.
  void _showBayDepartures(MapPoi poi, Station station) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BayDeparturesSheet(stationEva: station.id, poi: poi),
    );
  }
}

/// Compact info card shown over the map when a POI is tapped.
class _PoiCard extends StatelessWidget {
  final MapPoi poi;
  final VoidCallback onClose;

  const _PoiCard({required this.poi, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final meta = _CategoryMeta.of(poi.type);
    final inactive = poi.status != null && poi.status != 'ACTIVE';
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _poiColor(poi.type),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(meta.icon, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        poi.isPlatform
                            ? tr('Gleis {platform}', {'platform': poi.name})
                            : poi.name,
                        style: Theme.of(context).textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        poi.detail?.isNotEmpty == true
                            ? poi.detail!
                            : meta.label,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (inactive)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.warning_amber,
                      color: AppColors.warning,
                      size: 18,
                    ),
                  ),
                IconButton(
                  tooltip: tr('Schließen'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onClose,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The pin drawn for a POI on the map.
class _PoiMarker extends StatelessWidget {
  final MapPoi poi;
  final bool selected;

  /// Phone-sized rendering (smaller glyphs/labels).
  final bool compact;

  /// How this Gleis is highlighted for the journey: Einstieg (green), Ausstieg
  /// (red), Umstieg (amber), or none.
  final GleisRole highlightRole;

  /// A non-highlighted platform during a transfer — drawn neutral grey so the
  /// red Ausstieg / green Einstieg pills pop.
  final bool dimmed;

  const _PoiMarker({
    required this.poi,
    this.compact = false,
    this.selected = false,
    this.highlightRole = GleisRole.none,
    this.dimmed = false,
  });

  /// Highlight colour per role — null when this POI isn't highlighted.
  Color? get _hlColor => roleColor(highlightRole);

  bool get _hl => _hlColor != null;

  Border get _border => Border.all(
    color: _hlColor ?? (selected ? Colors.amberAccent : Colors.white),
    width: _hl ? 3 : (selected ? 2.5 : 1.5),
  );

  List<BoxShadow>? get _glow => _hl
      ? [BoxShadow(color: _hlColor!, blurRadius: 12, spreadRadius: 2)]
      : null;

  @override
  Widget build(BuildContext context) {
    final meta = _CategoryMeta.of(poi.type);

    // Gleise get a labelled pill so the track number is readable at a glance.
    if (poi.isPlatform) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          // Highlighted Gleise fill fully with their role colour (green
          // Einstieg / red Ausstieg); others grey out in transfer mode.
          color: _hl
              ? _hlColor!
              : (dimmed ? Colors.blueGrey.shade300 : AppColors.dbRed),
          borderRadius: BorderRadius.circular(8),
          border: _border,
          boxShadow: _glow,
        ),
        child: Text(
          poi.name,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: compact ? 11 : 13,
          ),
        ),
      );
    }

    // Sector cubes are small, label-only chips. Boarding-range sectors are
    // filled amber to read as the highlighted band along the platform.
    if (poi.isPlatformSector) {
      return Container(
        width: compact ? 18 : 22,
        height: compact ? 18 : 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _hl ? _hlColor! : Colors.black54,
          shape: BoxShape.circle,
          border: _border,
          boxShadow: _glow,
        ),
        child: Text(
          poi.name,
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? 9 : 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }

    // Official bahnhof.de style: a blue rounded square with a white glyph.
    return Container(
      decoration: BoxDecoration(
        color: AppColors.dbBlue,
        borderRadius: BorderRadius.circular(7),
        border: _border,
      ),
      padding: EdgeInsets.all(compact ? 4 : 5),
      child: Icon(meta.icon, color: Colors.white, size: compact ? 13 : 16),
    );
  }
}

/// Vertical floor selector. Each floor shows what's on it (a train icon +
/// track range if it has Gleise, otherwise its dominant category icon), so it's
/// obvious which floor has the real trains — there's no single "main" floor
/// (e.g. Berlin Hbf has long-distance Gleise on both +2 and -2).
class _LevelSwitcher extends StatelessWidget {
  final StationMap map;
  final String? selected;
  final ValueChanged<String> onSelect;

  const _LevelSwitcher({
    required this.map,
    required this.selected,
    required this.onSelect,
  });

  /// Per-floor summary: representative icon + tooltip describing contents.
  ({IconData icon, String tooltip}) _summary(String level) {
    final pois = map.poisOnLevel(level);
    final tracks =
        pois
            .where((p) => p.isPlatform)
            .map((p) => int.tryParse(p.name))
            .whereType<int>()
            .toList()
          ..sort();
    if (tracks.isNotEmpty) {
      final range = tracks.first == tracks.last
          ? tr('Gleis {platform}', {'platform': tracks.first})
          : tr('Gleise {from}–{to}', {'from': tracks.first, 'to': tracks.last});
      return (icon: Icons.train, tooltip: range);
    }
    // No Gleise: pick the most common other category for a hint.
    if (pois.isEmpty) return (icon: Icons.layers_clear, tooltip: tr('leer'));
    final counts = <String, int>{};
    for (final p in pois) {
      counts[p.type] = (counts[p.type] ?? 0) + 1;
    }
    final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final meta = _CategoryMeta.of(top);
    return (icon: meta.icon, tooltip: meta.label);
  }

  @override
  Widget build(BuildContext context) {
    if (map.levels.length <= 1) return const SizedBox.shrink();
    // A compact vertical strip sized to the floor count — rounded ends, hugging
    // its content so it never stretches down the whole map edge.
    return GlassPanel(
      radius: 18,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final lvl in map.levels)
              _LevelButton(
                label: _levelLabel(lvl),
                summary: _summary(lvl),
                active: lvl == selected,
                onTap: () => onSelect(lvl),
              ),
          ],
        ),
      ),
    );
  }
}

class _LevelButton extends StatelessWidget {
  final String label;
  final ({IconData icon, String tooltip}) summary;
  final bool active;
  final VoidCallback onTap;

  const _LevelButton({
    required this.label,
    required this.summary,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? Colors.white : Theme.of(context).iconTheme.color;
    return Tooltip(
      message: '${_levelLong(label)} · ${summary.tooltip}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          width: 34,
          padding: const EdgeInsets.symmetric(vertical: 4),
          alignment: Alignment.center,
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: active ? AppColors.dbRed : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(summary.icon, size: 13, color: color),
              const SizedBox(height: 1),
              Text(
                label == 'EG' ? trIn('kurz', 'EG') : label,
                style: TextStyle(
                  color: color,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Human floor name for tooltips, e.g. "-2" -> "Ebene -2", "EG" -> "Erdgeschoss".
String _levelLong(String shortLabel) {
  if (shortLabel == 'EG') return tr('Erdgeschoss');
  return tr('Ebene {level}', {'level': shortLabel});
}

/// Compact pill that toggles the DB indoor floor-plan overlay on/off — styled
/// like the collapsed [_Legend]. Active = filled DB-red (overlay shown), off =
/// surface card (only OSM + our markers/train).
class _IndoorToggle extends StatelessWidget {
  final bool on;
  final VoidCallback onTap;

  const _IndoorToggle({required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => GlassPillButton(
    icon: on ? Icons.map : Icons.map_outlined,
    label: tr('Bahnsteigplan'),
    active: on,
    tooltip: on
        ? tr('DB-Bahnsteigplan ausblenden')
        : tr('DB-Bahnsteigplan einblenden'),
    onTap: onTap,
  );
}

/// Tappable category legend / filter. Collapsed to a small pill by default so
/// it doesn't cover the map on a phone; tap to expand the full list.
class _Legend extends StatefulWidget {
  final Set<String> categories;
  final Set<String> hidden;
  final ValueChanged<String> onToggle;

  const _Legend({
    required this.categories,
    required this.hidden,
    required this.onToggle,
  });

  @override
  State<_Legend> createState() => _LegendState();
}

class _LegendState extends State<_Legend> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final sorted = widget.categories.toList()
      ..sort(
        (a, b) =>
            _CategoryMeta.of(a).label.compareTo(_CategoryMeta.of(b).label),
      );
    if (sorted.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);

    if (!_expanded) {
      // Collapsed: a compact "Legende" pill — glass, like every other control
      // floating over the map.
      return GlassPillButton(
        icon: Icons.layers,
        label: tr('Legende'),
        onTap: () => setState(() => _expanded = true),
      );
    }

    return GlassPanel(
      radius: 16,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220, maxWidth: 168),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header doubles as the collapse control.
            InkWell(
              onTap: () => setState(() => _expanded = false),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 6, 2),
                child: Row(
                  children: [
                    Text(
                      tr('Legende'),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.close,
                      size: 15,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final cat in sorted)
                      _LegendRow(
                        meta: _CategoryMeta.of(cat),
                        color: _poiColor(cat),
                        active: !widget.hidden.contains(cat),
                        onTap: () => widget.onToggle(cat),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  final _CategoryMeta meta;
  final Color color;
  final bool active;
  final VoidCallback onTap;

  const _LegendRow({
    required this.meta,
    required this.color,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Opacity(
        opacity: active ? 1 : 0.35,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Match the on-map marker: small coloured square + white glyph.
              Container(
                width: 17,
                height: 17,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Icon(meta.icon, color: Colors.white, size: 11),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  meta.label,
                  style: const TextStyle(fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small pill showing how far the user still is from the target, drawn over
/// the map when "Mein Standort" is active.
class _DistanceChip extends StatelessWidget {
  final double metres;

  /// DB's real walking route, when it landed (#21). With it the chip stops
  /// hedging: "430 m · 6 min Fußweg" instead of "≈ 200 m bis zum Ziel", which
  /// was the straight line through whatever stands in the way.
  final WalkingRoute? route;

  const _DistanceChip({required this.metres, this.route});

  String get _label {
    final walk = route?.summary;
    if (walk != null) return walk;
    if (metres >= 1000) {
      final km = (metres / 1000).toStringAsFixed(1);
      return '≈ ${L10n.isEnglish ? km : km.replaceAll('.', ',')} km';
    }
    return '≈ ${metres.round()} m';
  }

  /// "bis zum Ziel" only for the air line — a routed walk is a walk, and
  /// saying "Fußweg" about a straight line over the tracks would be a claim we
  /// can't make.
  String get _suffix =>
      route?.summary != null ? tr(' Fußweg') : tr(' bis zum Ziel');

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.dbBlue,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 6, spreadRadius: 1),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.directions_walk, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(
            '$_label$_suffix',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _Message({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Colors.grey),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(subtitle, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// German floor label, e.g. GROUND_FLOOR -> "EG", BASEMENT_FLOOR_1 -> "-1".
String _levelLabel(String level) {
  if (level == 'GROUND_FLOOR') return 'EG';
  final upper = RegExp(r'UPPER_FLOOR_(\d+)').firstMatch(level);
  if (upper != null) return '${upper.group(1)}.';
  final base = RegExp(r'BASEMENT_FLOOR_(\d+)').firstMatch(level);
  if (base != null) return '-${base.group(1)}';
  return level;
}

/// Icon, colour and German label per bahnhof.de POI category.
class _CategoryMeta {
  final IconData icon;
  final Color color;
  final String _de;
  const _CategoryMeta(this.icon, this.color, this._de);

  /// The label in the app language (the table below holds the German key).
  String get label => switch (_de) {
    'Gleis' => tr('Gleis'),
    'Abschnitt' => tr('Abschnitt'),
    'Aufzug' => tr('Aufzug'),
    'Rolltreppe' => tr('Rolltreppe'),
    'Treppe' => tr('Treppe'),
    'Rampe' => tr('Rampe'),
    'WC' => tr('WC'),
    'Barrierefreies WC' => tr('Barrierefreies WC'),
    'Ein-/Ausgang' => tr('Ein-/Ausgang'),
    'Schließfach' => tr('Schließfach'),
    'U-Bahn' => tr('U-Bahn'),
    'Parkplatz' => tr('Parkplatz'),
    'Parkhaus' => tr('Parkhaus'),
    'Fahrradparken' => tr('Fahrradparken'),
    'SEV' => tr('SEV'),
    _ => _de,
  };

  static _CategoryMeta of(String type) =>
      _byType[type] ??
      _CategoryMeta(Icons.place, Colors.blueGrey, _humanize(type));

  static String _humanize(String type) => type
      .toLowerCase()
      .split('_')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');

  static const _byType = {
    'PLATFORM': _CategoryMeta(Icons.train, AppColors.dbRed, 'Gleis'),
    'PLATFORM_SECTOR_CUBE': _CategoryMeta(
      Icons.crop_square,
      Colors.black54,
      'Abschnitt',
    ),
    'ELEVATOR': _CategoryMeta(Icons.elevator, Color(0xFF2980B9), 'Aufzug'),
    'ESCALATOR': _CategoryMeta(
      Icons.escalator,
      Color(0xFF2980B9),
      'Rolltreppe',
    ),
    'STAIR': _CategoryMeta(Icons.stairs, Color(0xFF7F8C8D), 'Treppe'),
    'RAMP': _CategoryMeta(Icons.accessible_forward, Color(0xFF16A085), 'Rampe'),
    'TOILET': _CategoryMeta(Icons.wc, Color(0xFF8E44AD), 'WC'),
    'TOILET_HANDICAPPED': _CategoryMeta(
      Icons.accessible,
      Color(0xFF8E44AD),
      'Barrierefreies WC',
    ),
    'ENTRANCE_EXIT': _CategoryMeta(
      Icons.door_front_door,
      Color(0xFF27AE60),
      'Ein-/Ausgang',
    ),
    'LOCKER': _CategoryMeta(Icons.lock, Color(0xFFF39C12), 'Schließfach'),
    'BUS': _CategoryMeta(Icons.directions_bus, Color(0xFFD35400), 'Bus'),
    'SUBWAY': _CategoryMeta(Icons.subway, Color(0xFF2C3E50), 'U-Bahn'),
    'CITY_TRAIN': _CategoryMeta(Icons.tram, Color(0xFF27AE60), 'S-Bahn'),
    'PARKING_AREA': _CategoryMeta(
      Icons.local_parking,
      Color(0xFF34495E),
      'Parkplatz',
    ),
    'PARKING_DECK': _CategoryMeta(
      Icons.local_parking,
      Color(0xFF34495E),
      'Parkhaus',
    ),
    'BIKE_PARKING_AREA': _CategoryMeta(
      Icons.pedal_bike,
      Color(0xFF16A085),
      'Fahrradparken',
    ),
    'RAIL_REPLACEMENT_TRANSPORT': _CategoryMeta(
      Icons.directions_bus,
      Color(0xFFE67E22),
      'SEV',
    ),
  };
}

/// Banner shown when the map was opened from a journey: tells the user which
/// Gleis to board at (highlighted on the map below).
class _BoardingBanner extends StatelessWidget {
  final String gleis;
  final ({String start, String end})? section;
  final GleisRole role;
  final String? note;

  /// The train this map is for, e.g. "RE 7" — shown as a leading chip.
  final String? trainLabel;

  /// Which side the Einstieg is on, if computable (#exit) — shown up top so the
  /// rider doesn't have to read it off the map. Unknown → nothing shown.
  final ExitSide exitSide;

  const _BoardingBanner({
    required this.gleis,
    this.section,
    this.role = GleisRole.board,
    this.note,
    this.trainLabel,
    this.exitSide = ExitSide.unknown,
  });

  @override
  Widget build(BuildContext context) {
    final sec = section;
    final sectionText = sec == null
        ? ''
        : sec.start == sec.end
        ? tr(', Abschnitt {sector}', {'sector': sec.start})
        : tr(', Abschnitt {from}–{to}', {'from': sec.start, 'to': sec.end});

    // Wording, icon and colour follow what the Gleis is FOR — so the arrival
    // station reads "Ausstieg", not "Einstieg". The colour MUST match the
    // map marker (via roleColor): Einstieg green, Ausstieg red, Umstieg amber.
    // Previously the banner had these swapped (board red / alight green) so the
    // banner contradicted the highlighted track below it.
    final (String lead, IconData icon) = switch (role) {
      GleisRole.alight => (tr('Dein Ausstieg: '), Icons.logout),
      GleisRole.transfer => (tr('Umstieg: '), Icons.swap_calls),
      GleisRole.board => (tr('Dein Einstieg: '), Icons.login),
      GleisRole.none => ('', Icons.place),
    };
    final color = roleColor(role) ?? AppColors.dbRed;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color, width: 1),
      ),
      child: Row(
        children: [
          if (trainLabel != null && trainLabel!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                trainLabel!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (lead.isNotEmpty) TextSpan(text: lead),
                  TextSpan(
                    text:
                        tr('Gleis {platform}', {'platform': gleis}) +
                        sectionText,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: tr(' (auf der Karte markiert)')),
                  if (exitSide != ExitSide.unknown)
                    TextSpan(
                      text: exitSide == ExitSide.right
                          ? tr('  ·  rechts einsteigen →')
                          : tr('  ·  ← links einsteigen'),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  if (note != null && note!.isNotEmpty)
                    TextSpan(
                      text: '\n$note',
                      style: const TextStyle(fontSize: 12),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Warns about out-of-service lifts/escalators at the station (#73) — the piece
/// a step-free rider needs before committing to a change here.
class _FacilityWarning extends StatelessWidget {
  final List<StationFacility> facilities;

  const _FacilityWarning({required this.facilities});

  String _line(StationFacility f) {
    final lift = f.isElevator;
    if (f.gleise.isNotEmpty) {
      final args = {'platforms': (f.gleise.toList()..sort()).join('/')};
      return lift
          ? tr('Aufzug zu Gleis {platforms} außer Betrieb', args)
          : tr('Rolltreppe zu Gleis {platforms} außer Betrieb', args);
    }
    if (f.description.isNotEmpty) {
      final args = {'place': f.description};
      return lift
          ? tr('Aufzug ({place}) außer Betrieb', args)
          : tr('Rolltreppe ({place}) außer Betrieb', args);
    }
    return lift ? tr('Aufzug außer Betrieb') : tr('Rolltreppe außer Betrieb');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.elevator, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final f in facilities.take(3))
                Text(
                  _line(f),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (facilities.length > 3)
                Text(
                  tr('… und {n} weitere', {'n': facilities.length - 3}),
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Fallback for stations with no indoor plan (bus stops, tram halts, hidden
/// stations): a plain OpenStreetMap with a single pin on the stop's
/// coordinates, plus the same "Mein Standort" framing as the full map — so the
/// rider can still see where the stop is and walk to it.
class _FallbackLocationMap extends ConsumerStatefulWidget {
  final Station station;

  /// Optional hint shown in the info banner (e.g. the boarding Gleis).
  final String? note;

  const _FallbackLocationMap({required this.station, this.note});

  @override
  ConsumerState<_FallbackLocationMap> createState() =>
      _FallbackLocationMapState();
}

class _FallbackLocationMapState extends ConsumerState<_FallbackLocationMap> {
  final _mapController = MapController();
  UserFix? _userFix;
  bool _locating = false;

  /// DB's real walking route to the station (#21). Null → the straight line
  /// and its "≈" distance.
  WalkingRoute? _walkingRoute;

  LatLng get _target =>
      LatLng(widget.station.latitude!, widget.station.longitude!);

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _locateMe() async {
    setState(() => _locating = true);
    try {
      final fix = await ref.read(locationServiceProvider).currentFix();
      if (!mounted) return;
      setState(() {
        _userFix = fix;
        _walkingRoute = null; // belongs to the previous fix
      });
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([fix.latLng, _target]),
          padding: const EdgeInsets.all(72),
          maxZoom: 17.5,
        ),
      );
      unawaited(_loadWalkingRoute(fix));
    } on LocationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Standort konnte nicht ermittelt werden.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double get _distanceToTarget =>
      const Distance().as(LengthUnit.Meter, _userFix!.latLng, _target);

  /// Upgrade the straight line to DB's real route, best-effort — the map is
  /// already usable, so a failure just leaves the "≈" distance standing.
  Future<void> _loadWalkingRoute(UserFix fix) async {
    try {
      final route = await ref
          .read(vendoServiceProvider)
          .calculateWalkingRoute(
            fromLat: fix.latLng.latitude,
            fromLon: fix.latLng.longitude,
            toLat: _target.latitude,
            toLon: _target.longitude,
          );
      if (!mounted || _userFix != fix) return;
      setState(() => _walkingRoute = route);
    } catch (_) {
      // Straight line stays.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        AppMap(
          controller: _mapController,
          initialCenter: _target,
          initialZoom: 16.5,
          minZoom: 10,
          children: [
            MarkerLayer(
              markers: [
                // The stop itself — a labelled DB-red location pin.
                Marker(
                  point: _target,
                  width: 160,
                  height: 64,
                  alignment: Alignment.topCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.location_on,
                        color: AppColors.dbRed,
                        size: 40,
                      ),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                          child: Text(
                            widget.station.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_userFix != null)
              ...mapLocateLayers(
                fix: _userFix!,
                target: _target,
                walkingRoute: _walkingRoute?.points
                    .map((p) => LatLng(p.lat, p.lon))
                    .toList(),
              ),
          ],
        ),
        // Tell the rider this is a location fallback, not the full plan.
        Positioned(
          left: 12,
          right: 12,
          top: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.dbBlue.withAlpha(235),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.place, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.note != null
                        ? tr(
                            'Kein Bahnhofsplan · Lage der Haltestelle ({note})',
                            {'note': widget.note},
                          )
                        : tr('Kein Bahnhofsplan · Lage der Haltestelle'),

                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 8,
          top: 60,
          child: MapLocateButton(
            busy: _locating,
            onPressed: _locateMe,
            heroTag: 'locate-me-fallback',
          ),
        ),
        if (_userFix != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 16,
            child: Center(
              child: _DistanceChip(
                metres: _distanceToTarget,
                route: _walkingRoute,
              ),
            ),
          ),
      ],
    );
  }
}
