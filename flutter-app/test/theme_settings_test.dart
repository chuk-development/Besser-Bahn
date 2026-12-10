import 'dart:math' as math;

import 'package:besser_bahn/app.dart';
import 'package:besser_bahn/models/travel_stats.dart';
import 'package:besser_bahn/providers/background_trip_provider.dart';
import 'package:besser_bahn/providers/live_trip_provider.dart';
import 'package:besser_bahn/providers/offline_package_provider.dart';
import 'package:besser_bahn/providers/reminder_provider.dart';
import 'package:besser_bahn/providers/settings_provider.dart';
import 'package:besser_bahn/providers/traewelling_provider.dart';
import 'package:besser_bahn/providers/travel_stats_provider.dart';
import 'package:besser_bahn/router/app_router.dart';
import 'package:besser_bahn/screens/settings/settings_screen.dart';
import 'package:besser_bahn/theme/app_colors.dart';
import 'package:besser_bahn/theme/app_theme.dart';
import 'package:besser_bahn/vendor/chuk_ui/chuk_glass.dart';
import 'package:besser_bahn/vendor/chuk_ui/chuk_nav_bar.dart';
import 'package:besser_bahn/widgets/app_nav_bar.dart';
import 'package:besser_bahn/widgets/glass_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// WCAG 2.1 contrast ratio between two opaque colors.
double _contrastRatio(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

class _FakeTraewellingAuth extends TraewellingAuthNotifier {
  @override
  TraewellingAuthState build() =>
      const TraewellingAuthState(initialized: true);
}

class _FakeOfflinePackages extends OfflinePackagesNotifier {
  @override
  Map<String, OfflinePackageStatus> build() => const {};
}

class _FakeTravelStats extends TravelStatsNotifier {
  @override
  TravelStats build() => const TravelStats();
}

class _FakeLiveTripTracker extends LiveTripTracker {
  @override
  LiveTripState build() => const LiveTripState();
}

class _FakeBackgroundTripController extends BackgroundTripController {
  @override
  bool build() => false;
}

class _FlakySharedPreferencesStore extends SharedPreferencesStorePlatform {
  _FlakySharedPreferencesStore(this._delegate, {required this.failGetAllCount});

  final SharedPreferencesStorePlatform _delegate;
  final int failGetAllCount;
  int getAllCalls = 0;
  int setCalls = 0;

  @override
  bool get isMock => true;

  @override
  Future<bool> clear() => _delegate.clear();

  @override
  Future<Map<String, Object>> getAll() {
    getAllCalls++;
    if (getAllCalls <= failGetAllCount) {
      return Future<Map<String, Object>>.error(
        StateError('transient preferences read failure'),
      );
    }
    return _delegate.getAll();
  }

  @override
  Future<bool> remove(String key) => _delegate.remove(key);

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    setCalls++;
    return _delegate.setValue(valueType, key, value);
  }
}

void main() {
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  group('AppThemeMode persistence and defaults', () {
    setUp(() {
      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues({'appLanguage': 'de'});
    });

    test('fromName round-trips valid values and falls back to system', () {
      for (final mode in AppThemeMode.values) {
        expect(AppThemeMode.fromName(mode.name), mode);
      }
      expect(AppThemeMode.fromName(null), AppThemeMode.system);
      expect(AppThemeMode.fromName(''), AppThemeMode.system);
      expect(AppThemeMode.fromName('invalid'), AppThemeMode.system);
    });

    test('missing or invalid stored preference defaults to system', () async {
      final c1 = ProviderContainer();
      addTearDown(c1.dispose);
      c1.read(settingsProvider);
      await settle();
      expect(c1.read(settingsProvider).themeMode, AppThemeMode.system);

      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues({'themeMode': 'oled_ultra'});
      final c2 = ProviderContainer();
      addTearDown(c2.dispose);
      c2.read(settingsProvider);
      await settle();
      expect(c2.read(settingsProvider).themeMode, AppThemeMode.system);

      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues({'themeMode': 99});
      final c3 = ProviderContainer();
      addTearDown(c3.dispose);
      c3.read(settingsProvider);
      await settle();
      expect(c3.read(settingsProvider).themeMode, AppThemeMode.system);
    });

    test('persists and reloads all theme modes', () async {
      for (final mode in AppThemeMode.values) {
        SharedPreferences.resetStatic();
        SharedPreferences.setMockInitialValues({});

        final writer = ProviderContainer();
        writer.read(settingsProvider);
        await settle();
        writer.read(settingsProvider.notifier).setThemeMode(mode);
        await settle();
        writer.dispose();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('themeMode'), mode.name);

        final reader = ProviderContainer();
        reader.read(settingsProvider);
        await settle();
        expect(reader.read(settingsProvider).themeMode, mode);
        reader.dispose();
      }
    });

    test(
      'saving another setting during initial load preserves stored themeMode',
      () async {
        SharedPreferences.resetStatic();
        SharedPreferences.setMockInitialValues({
          'themeMode': AppThemeMode.amoled.name,
          'plainLanguage': false,
        });

        final container = ProviderContainer();
        addTearDown(container.dispose);

        // Kick off _load() and immediately mutate an unrelated setting before
        // SharedPreferences hydration lands.
        container.read(settingsProvider);
        container.read(settingsProvider.notifier).setPlainLanguage(true);
        expect(container.read(settingsProvider).plainLanguage, isTrue);

        await settle();

        final state = container.read(settingsProvider);
        expect(state.plainLanguage, isTrue);
        expect(state.themeMode, AppThemeMode.amoled);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('plainLanguage'), isTrue);
        expect(prefs.getString('themeMode'), AppThemeMode.amoled.name);
      },
    );

    test(
      'setting themeMode during initial load survives hydration completion',
      () async {
        SharedPreferences.resetStatic();
        SharedPreferences.setMockInitialValues({
          'themeMode': AppThemeMode.dark.name,
        });

        final container = ProviderContainer();
        addTearDown(container.dispose);

        container.read(settingsProvider);
        container
            .read(settingsProvider.notifier)
            .setThemeMode(AppThemeMode.amoled);

        await settle();

        expect(container.read(settingsProvider).themeMode, AppThemeMode.amoled);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('themeMode'), AppThemeMode.amoled.name);
      },
    );

    test(
      'retries hydration after initial load failure and preserves pending edits',
      () async {
        SharedPreferences.resetStatic();
        final previousStore = SharedPreferencesStorePlatform.instance;
        final backingStore = InMemorySharedPreferencesStore.withData({
          'flutter.themeMode': AppThemeMode.amoled.name,
          'flutter.plainLanguage': false,
        });
        final flakyStore = _FlakySharedPreferencesStore(
          backingStore,
          failGetAllCount: 1,
        );
        SharedPreferencesStorePlatform.instance = flakyStore;
        addTearDown(() {
          SharedPreferencesStorePlatform.instance = previousStore;
        });

        final container = ProviderContainer();
        addTearDown(container.dispose);

        // Initial _load() fails transiently.
        container.read(settingsProvider);
        await settle();

        expect(flakyStore.getAllCalls, 1);
        expect(flakyStore.setCalls, 0);

        // Subsequent setter retries hydration, replays pending edits, and saves
        // without overwriting stored themeMode with defaults.
        container.read(settingsProvider.notifier).setPlainLanguage(true);
        await settle();

        expect(flakyStore.getAllCalls, 2);
        final state = container.read(settingsProvider);
        expect(state.plainLanguage, isTrue);
        expect(state.themeMode, AppThemeMode.amoled);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('plainLanguage'), isTrue);
        expect(prefs.getString('themeMode'), AppThemeMode.amoled.name);
      },
    );
  });

  group('AppTheme light, dark, and amoled', () {
    test('light() and dark() retain existing behavior', () {
      final light = AppTheme.light();
      final dark = AppTheme.dark();

      expect(light.brightness, Brightness.light);
      expect(light.colorScheme.brightness, Brightness.light);
      expect(light.cardTheme.color, isNull);
      expect(light.inputDecorationTheme.fillColor?.a, closeTo(80 / 255, 0.01));

      expect(dark.brightness, Brightness.dark);
      expect(dark.colorScheme.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, isNot(Colors.black));
      expect(dark.colorScheme.surface, isNot(Colors.black));
      expect(dark.cardTheme.color, isNull);
      expect(dark.inputDecorationTheme.fillColor?.a, closeTo(80 / 255, 0.01));
    });

    test('amoled() uses pure black base, stepped surfaces, and calm containers', () {
      final amoled = AppTheme.amoled();
      final cs = amoled.colorScheme;
      final baseDark = ColorScheme.fromSeed(
        seedColor: AppColors.dbRed,
        brightness: Brightness.dark,
      );

      expect(amoled.brightness, Brightness.dark);
      expect(amoled.scaffoldBackgroundColor, Colors.black);
      expect(cs.surface, Colors.black);
      expect(cs.surfaceContainerLowest, Colors.black);
      expect(cs.surfaceContainerLow, const Color(0xFF0D0D0D));
      expect(cs.surfaceContainer, const Color(0xFF121212));
      expect(cs.surfaceContainerHigh, const Color(0xFF1A1A1A));
      expect(cs.surfaceContainerHighest, const Color(0xFF2A2A2A));

      // Containers must blend toward pure black after surface is set to black.
      expect(
        cs.primaryContainer,
        Color.alphaBlend(baseDark.primaryContainer.withAlpha(158), Colors.black),
      );
      expect(
        cs.secondaryContainer,
        Color.alphaBlend(
          baseDark.secondaryContainer.withAlpha(158),
          Colors.black,
        ),
      );

      // Cards, inputs, bottom sheets, dialogs, and popup menus stay elevated.
      expect(amoled.cardTheme.color, const Color(0xFF121212));
      expect(amoled.bottomSheetTheme.backgroundColor, const Color(0xFF1A1A1A));
      expect(
        amoled.bottomSheetTheme.modalBackgroundColor,
        const Color(0xFF1A1A1A),
      );
      expect(amoled.dialogTheme.backgroundColor, const Color(0xFF1A1A1A));
      expect(amoled.popupMenuTheme.color, const Color(0xFF1A1A1A));

      final fillColor = amoled.inputDecorationTheme.fillColor!;
      final blendedInputOverCard = Color.alphaBlend(
        fillColor,
        amoled.cardTheme.color!,
      );
      expect(fillColor.a, greaterThan(0.65));
      expect(
        (blendedInputOverCard.r * 255).round(),
        greaterThan((amoled.cardTheme.color!.r * 255).round() + 10),
      );
    });

    test('amoled() preserves accessible WCAG AA text contrast', () {
      final cs = AppTheme.amoled().colorScheme;

      expect(_contrastRatio(cs.onSurface, cs.surface), greaterThanOrEqualTo(4.5));
      expect(
        _contrastRatio(cs.onSurface, cs.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(cs.onSurface, cs.surfaceContainerHighest),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(cs.onSurfaceVariant, cs.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(cs.onSurfaceVariant, cs.surfaceContainerHighest),
        greaterThanOrEqualTo(4.5),
      );
      expect(_contrastRatio(cs.primary, cs.surface), greaterThanOrEqualTo(4.5));
      expect(
        _contrastRatio(cs.onPrimaryContainer, cs.primaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(cs.onSecondaryContainer, cs.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(cs.onErrorContainer, cs.errorContainer),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('AMOLED glass surfaces and MaterialApp wiring', () {
    testWidgets('GlassPanel adds hairline rim on AMOLED only', (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark(), AppTheme.amoled()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: GlassPanel(child: SizedBox(width: 100, height: 40)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final glass = tester.widget<ChukGlass>(find.byType(ChukGlass));
        if (theme.colorScheme.surface == Colors.black) {
          expect(glass.highlight.a, greaterThan(0));
        } else if (theme.brightness == Brightness.dark) {
          expect(glass.highlight.a, 0);
        } else {
          expect(glass.highlight.a, greaterThan(0));
        }
      }
    });

    testWidgets('AppNavBar lifts translucent track tint on AMOLED', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.amoled(),
          home: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: AppNavBar(
              items: const [
                ChukNavItem(icon: Icons.search, label: 'Suche'),
                ChukNavItem(icon: Icons.bookmark, label: 'Reisen'),
              ],
              index: 0,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      final glass = tester.widget<ChukGlass>(find.byType(ChukGlass));
      expect(glass.fill.a, greaterThan(0.65));
      expect(glass.fill.a, lessThan(1.0));
      expect((glass.fill.r * 255).round(), greaterThan(0x1A));
    });

    testWidgets('BessereBahnApp wires themeMode and darkTheme dynamically', (
      tester,
    ) async {
      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues({'appLanguage': 'de'});
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Home')),
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          reminderSchedulerProvider.overrideWithValue(null),
          liveTripTrackerProvider.overrideWith(_FakeLiveTripTracker.new),
          backgroundTripControllerProvider.overrideWith(
            _FakeBackgroundTripController.new,
          ),
          travelStatsProvider.overrideWith(_FakeTravelStats.new),
          appRouterProvider.overrideWithValue(router),
        ],
      );
      addTearDown(() {
        router.dispose();
        container.dispose();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const BessereBahnApp(),
        ),
      );
      await tester.pump();
      await tester.runAsync(settle);
      await tester.pump();

      MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));

      expect(app().themeMode, ThemeMode.system);
      expect(app().darkTheme?.scaffoldBackgroundColor, isNot(Colors.black));

      container.read(settingsProvider.notifier).setThemeMode(AppThemeMode.light);
      await tester.pump();
      expect(app().themeMode, ThemeMode.light);

      container.read(settingsProvider.notifier).setThemeMode(AppThemeMode.dark);
      await tester.pump();
      expect(app().themeMode, ThemeMode.dark);
      expect(app().darkTheme?.scaffoldBackgroundColor, isNot(Colors.black));

      container.read(settingsProvider.notifier).setThemeMode(AppThemeMode.amoled);
      await tester.pump();
      expect(app().themeMode, ThemeMode.dark);
      expect(app().darkTheme?.scaffoldBackgroundColor, Colors.black);
      expect(app().darkTheme?.colorScheme.surface, Colors.black);
    });

    testWidgets('SettingsScreen shows Erscheinungsbild and updates themeMode', (
      tester,
    ) async {
      SharedPreferences.resetStatic();
      SharedPreferences.setMockInitialValues({'appLanguage': 'de'});

      final container = ProviderContainer(
        overrides: [
          traewellingAuthProvider.overrideWith(_FakeTraewellingAuth.new),
          offlinePackagesProvider.overrideWith(_FakeOfflinePackages.new),
          offlinePackagesSizeProvider.overrideWithValue(0),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.amoled(),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.runAsync(settle);
      await tester.pump();

      expect(find.text('Erscheinungsbild'), findsOneWidget);
      expect(find.text('Design'), findsOneWidget);
      expect(find.text('System'), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<AppThemeMode>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AMOLED').last);
      await tester.pumpAndSettle();
      await tester.runAsync(settle);

      expect(container.read(settingsProvider).themeMode, AppThemeMode.amoled);
      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      expect(prefs!.getString('themeMode'), AppThemeMode.amoled.name);
    });
  });
}
