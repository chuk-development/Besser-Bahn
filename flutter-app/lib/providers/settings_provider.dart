import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/reisende.dart';
import '../models/split_ticket.dart';
import '../models/transfer_profile.dart';
import '../services/update_check_service.dart';

/// User-selected app appearance preference.
enum AppThemeMode {
  system('System'),
  light('Light'),
  dark('Dark'),
  amoled('AMOLED');

  const AppThemeMode(this.label);

  /// German display label shown in Settings.
  final String label;

  /// Parses a persisted [AppThemeMode.name], falling back to [system] on null
  /// or unknown values.
  static AppThemeMode fromName(String? name) => AppThemeMode.values.firstWhere(
    (m) => m.name == name,
    orElse: () => AppThemeMode.system,
  );
}

class AppSettings {
  final BahnCardType bahnCard;
  final bool hasDeutschlandTicket;
  final int age;
  final int apiDelayMs;

  /// The "Reisende & Klasse" selection driving the connection search
  /// (passengers, ages, bike/dog, class, BahnCards, Schwerbehindertenausweis).
  /// Seeded from [bahnCard]/[hasDeutschlandTicket] on first run, then edited
  /// per trip from the search form and persisted.
  final SearchParty searchParty;

  /// True once the rider has explicitly edited the party (the advanced
  /// "Reisende" sheet). After that, nothing auto-re-seeds it — a DB-account
  /// restore or a BahnCard change must never wipe "1 Erwachsener + 1 Kind" back
  /// to a lone adult (#43).
  final bool partyCustomized;

  /// When true, the in-train Träwelling check-in button checks in immediately
  /// (origin → destination, [trwlVisibility]) without the confirm sheet.
  final bool trwlAutoCheckin;

  /// Default visibility for app check-ins (TrwlVisibility.value: 0=öffentlich,
  /// 1=nicht gelistet, 2=nur Follower, 3=privat, 4=angemeldete). Defaults to
  /// private — check-ins stay between you and Träwelling unless you opt out.
  final int trwlVisibility;

  /// Whether to schedule offline trip reminders ("In 30 Min fährt dein Zug",
  /// boarding & Umstieg pings) for saved upcoming trips.
  final bool remindersEnabled;

  /// Lead time in minutes for the "mach dich bereit" reminder before departure.
  final int reminderLeadMinutes;

  /// Whether to also ping shortly before each connecting train departs.
  final bool transferAlerts;

  /// "Ankunfts-Wecker": ping ~10 Min and ~5 Min before reaching the final
  /// destination so a dozing rider doesn't miss the stop. Scheduled offline
  /// from the saved arrival time, like the departure reminders.
  final bool arrivalAlertEnabled;

  /// Upgrade the 5-Min arrival ping to a loud, looping alarm (alarm volume,
  /// full-screen) that keeps ringing until stopped. Off by default — opt-in,
  /// since it's deliberately hard to sleep through.
  final bool arrivalAlarmSound;

  /// GPS journey companion: tracks a watched journey in the background, warns
  /// near the destination and can infer a likely not-yet-reported delay from
  /// timetable + position. [arrivalAlarmSound] separately decides whether the
  /// destination warning becomes a real ringing alarm.
  final bool exitAlarmEnabled;

  /// How fast this rider changes trains. Scales how tight a transfer is judged
  /// to be, everywhere the app judges one (#11, point 7). Local-only.
  final TransferProfile transferProfile;

  /// Rephrase DB's disruption/running notes into plainer German (#74). Off by
  /// default — the original wording stays unless the rider asks for simpler.
  final bool plainLanguage;

  /// The live status-bar / Now-Bar chip shows the number of stops to the exit
  /// instead of the minutes (#76). Off by default → minutes.
  final bool liveChipStops;

  /// Ping 5 minutes before the first departure, with the platform.
  final bool boardingReminder;

  /// The early "In 10 Minuten bist du da" ping, besides the one right before
  /// getting off.
  final bool arrivalNotice;

  /// Ping when something changes on the running trip: a delay, another
  /// platform, a change at risk.
  final bool liveAlerts;

  /// The ongoing notification of the running trip with its status-bar chip.
  /// Everything else keeps working without it (#139).
  final bool liveUpdateEnabled;

  /// Ask GitHub once a day whether a newer release exists. On by default for
  /// direct installs, and silently skipped for store installs (an F-Droid
  /// client updates the app itself). Nothing about the device or the rider is
  /// sent — it is the same request the releases page makes.
  final bool updateCheckEnabled;

  /// Appearance mode (`system`, `light`, `dark`, or `amoled`).
  final AppThemeMode themeMode;

  const AppSettings({
    this.bahnCard = BahnCardType.none,
    this.hasDeutschlandTicket = false,
    this.age = 30,
    this.apiDelayMs = 400,
    this.trwlAutoCheckin = false,
    this.trwlVisibility = 3,
    this.remindersEnabled = true,
    this.reminderLeadMinutes = 30,
    this.transferAlerts = true,
    this.arrivalAlertEnabled = true,
    this.arrivalAlarmSound = false,
    this.exitAlarmEnabled = false,
    this.transferProfile = TransferProfile.normal,
    this.searchParty = const SearchParty(),
    this.partyCustomized = false,
    this.plainLanguage = false,
    this.liveChipStops = false,
    this.boardingReminder = true,
    this.arrivalNotice = true,
    this.liveAlerts = true,
    this.liveUpdateEnabled = true,
    this.updateCheckEnabled = true,
    this.themeMode = AppThemeMode.system,
  });

  AppSettings copyWith({
    BahnCardType? bahnCard,
    bool? hasDeutschlandTicket,
    int? age,
    int? apiDelayMs,
    bool? trwlAutoCheckin,
    int? trwlVisibility,
    bool? remindersEnabled,
    int? reminderLeadMinutes,
    bool? transferAlerts,
    bool? arrivalAlertEnabled,
    bool? arrivalAlarmSound,
    bool? exitAlarmEnabled,
    TransferProfile? transferProfile,
    SearchParty? searchParty,
    bool? partyCustomized,
    bool? plainLanguage,
    bool? liveChipStops,
    bool? boardingReminder,
    bool? arrivalNotice,
    bool? liveAlerts,
    bool? liveUpdateEnabled,
    bool? updateCheckEnabled,
    AppThemeMode? themeMode,
  }) {
    return AppSettings(
      bahnCard: bahnCard ?? this.bahnCard,
      hasDeutschlandTicket: hasDeutschlandTicket ?? this.hasDeutschlandTicket,
      age: age ?? this.age,
      apiDelayMs: apiDelayMs ?? this.apiDelayMs,
      trwlAutoCheckin: trwlAutoCheckin ?? this.trwlAutoCheckin,
      trwlVisibility: trwlVisibility ?? this.trwlVisibility,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      reminderLeadMinutes: reminderLeadMinutes ?? this.reminderLeadMinutes,
      transferAlerts: transferAlerts ?? this.transferAlerts,
      arrivalAlertEnabled: arrivalAlertEnabled ?? this.arrivalAlertEnabled,
      arrivalAlarmSound: arrivalAlarmSound ?? this.arrivalAlarmSound,
      exitAlarmEnabled: exitAlarmEnabled ?? this.exitAlarmEnabled,
      transferProfile: transferProfile ?? this.transferProfile,
      searchParty: searchParty ?? this.searchParty,
      partyCustomized: partyCustomized ?? this.partyCustomized,
      plainLanguage: plainLanguage ?? this.plainLanguage,
      liveChipStops: liveChipStops ?? this.liveChipStops,
      boardingReminder: boardingReminder ?? this.boardingReminder,
      arrivalNotice: arrivalNotice ?? this.arrivalNotice,
      liveAlerts: liveAlerts ?? this.liveAlerts,
      liveUpdateEnabled: liveUpdateEnabled ?? this.liveUpdateEnabled,
      updateCheckEnabled: updateCheckEnabled ?? this.updateCheckEnabled,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  Future<void>? _loading;
  Future<void> _saveQueue = Future<void>.value();
  bool _loaded = false;
  final List<AppSettings Function(AppSettings)> _pendingEdits = [];

  @override
  AppSettings build() {
    _loaded = false;
    _pendingEdits.clear();
    _loading = _load()..catchError((Object error, StackTrace stack) {});
    return const AppSettings();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final bahnCardIdx = prefs.getInt('bahnCard') ?? 0;
      final bahnCard =
          (bahnCardIdx >= 0 && bahnCardIdx < BahnCardType.values.length)
          ? BahnCardType.values[bahnCardIdx]
          : BahnCardType.none;
      final dTicket = prefs.getBool('deutschlandTicket') ?? false;
      final rawThemeMode = prefs.get('themeMode');
      var loaded = AppSettings(
        bahnCard: bahnCard,
        hasDeutschlandTicket: dTicket,
        age: prefs.getInt('age') ?? 30,
        apiDelayMs: prefs.getInt('apiDelayMs') ?? 400,
        trwlAutoCheckin: prefs.getBool('trwlAutoCheckin') ?? false,
        trwlVisibility: prefs.getInt('trwlVisibility') ?? 3,
        remindersEnabled: prefs.getBool('remindersEnabled') ?? true,
        reminderLeadMinutes: prefs.getInt('reminderLeadMinutes') ?? 30,
        transferAlerts: prefs.getBool('transferAlerts') ?? true,
        arrivalAlertEnabled: prefs.getBool('arrivalAlertEnabled') ?? true,
        arrivalAlarmSound: prefs.getBool('arrivalAlarmSound') ?? false,
        exitAlarmEnabled: prefs.getBool('exitAlarmEnabled') ?? false,
        transferProfile: TransferProfile.fromName(
          prefs.getString('transferProfile'),
        ),
        // First run (no stored party): seed from the single-card settings so the
        // search behaves exactly as before until the user customises the party.
        searchParty:
            SearchParty.tryDecode(prefs.getString('searchParty')) ??
            SearchParty.fromSettings(bahnCard, dTicket),
        partyCustomized: prefs.getBool('partyCustomized') ?? false,
        plainLanguage: prefs.getBool('plainLanguage') ?? false,
        liveChipStops: prefs.getBool('liveChipStops') ?? false,
        boardingReminder: prefs.getBool('boardingReminder') ?? true,
        arrivalNotice: prefs.getBool('arrivalNotice') ?? true,
        liveAlerts: prefs.getBool('liveAlerts') ?? true,
        liveUpdateEnabled: prefs.getBool('liveUpdateEnabled') ?? true,
        updateCheckEnabled: prefs.getBool('updateCheckEnabled') ?? true,
        themeMode: AppThemeMode.fromName(
          rawThemeMode is String ? rawThemeMode : null,
        ),
      );
      // Replay mutations made while the initial read was in flight so early
      // edits are neither wiped by _load() nor clobbered by unhydrated saves.
      for (final edit in _pendingEdits) {
        loaded = edit(loaded);
      }
      _pendingEdits.clear();
      _loaded = true;
      state = loaded;
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<void> _save() {
    _saveQueue = _saveQueue
        .catchError((Object error, StackTrace stack) {})
        .then((_) async {
      if (!_loaded) {
        await (_loading ??= _load());
      }
      if (!ref.mounted) return;
      final snapshot = state;
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      await prefs.setInt('bahnCard', snapshot.bahnCard.index);
      await prefs.setBool('deutschlandTicket', snapshot.hasDeutschlandTicket);
      await prefs.setInt('age', snapshot.age);
      await prefs.setInt('apiDelayMs', snapshot.apiDelayMs);
      await prefs.setBool('trwlAutoCheckin', snapshot.trwlAutoCheckin);
      await prefs.setInt('trwlVisibility', snapshot.trwlVisibility);
      await prefs.setBool('remindersEnabled', snapshot.remindersEnabled);
      await prefs.setInt('reminderLeadMinutes', snapshot.reminderLeadMinutes);
      await prefs.setBool('transferAlerts', snapshot.transferAlerts);
      await prefs.setBool('arrivalAlertEnabled', snapshot.arrivalAlertEnabled);
      await prefs.setBool('arrivalAlarmSound', snapshot.arrivalAlarmSound);
      await prefs.setBool('exitAlarmEnabled', snapshot.exitAlarmEnabled);
      await prefs.setString('transferProfile', snapshot.transferProfile.name);
      await prefs.setString('searchParty', snapshot.searchParty.encode());
      await prefs.setBool('partyCustomized', snapshot.partyCustomized);
      await prefs.setBool('plainLanguage', snapshot.plainLanguage);
      await prefs.setBool('liveChipStops', snapshot.liveChipStops);
      await prefs.setBool('boardingReminder', snapshot.boardingReminder);
      await prefs.setBool('arrivalNotice', snapshot.arrivalNotice);
      await prefs.setBool('liveAlerts', snapshot.liveAlerts);
      await prefs.setBool('liveUpdateEnabled', snapshot.liveUpdateEnabled);
      await prefs.setBool('updateCheckEnabled', snapshot.updateCheckEnabled);
      await prefs.setString('themeMode', snapshot.themeMode.name);
    });
    return _saveQueue;
  }

  void _update(AppSettings Function(AppSettings s) transform) {
    state = transform(state);
    if (!_loaded) {
      _pendingEdits.add(transform);
    }
    _save();
  }

  void setThemeMode(AppThemeMode mode) =>
      _update((s) => s.copyWith(themeMode: mode));

  void setPlainLanguage(bool value) =>
      _update((s) => s.copyWith(plainLanguage: value));

  void setLiveChipStops(bool value) =>
      _update((s) => s.copyWith(liveChipStops: value));

  void setBoardingReminder(bool value) =>
      _update((s) => s.copyWith(boardingReminder: value));

  void setArrivalNotice(bool value) =>
      _update((s) => s.copyWith(arrivalNotice: value));

  void setLiveAlerts(bool value) =>
      _update((s) => s.copyWith(liveAlerts: value));

  void setLiveUpdateEnabled(bool value) =>
      _update((s) => s.copyWith(liveUpdateEnabled: value));

  void setUpdateCheckEnabled(bool value) {
    if (!value) UpdateCheckService.available.value = null;
    _update((s) => s.copyWith(updateCheckEnabled: value));
  }

  /// "My BahnCard" from the simple settings path: carried into the party
  /// in place (#75), so a Halbtax, an SBA or a second traveller set in the
  /// advanced sheet survives changing the card — re-seeding the whole party
  /// used to wipe them.
  void setBahnCard(BahnCardType card) {
    final cardReduction = Reduction.byKey(card.vendoErmaessigung);
    _update((s) {
      final travelers = s.searchParty.travelers.map((t) {
        if (t.typ.isPerson) {
          return t.copyWith(bahnCard: cardReduction);
        }
        return t;
      }).toList();

      return s.copyWith(
        bahnCard: card,
        searchParty: s.searchParty.copyWith(
          // A 1st-class card implies 1st class; a 2nd-class one must NOT demote a
          // rider who deliberately chose 1st in the party sheet. Class is the
          // party's answer, and switching cards is not a statement about it.
          firstClass: card.isFirstClass || s.searchParty.firstClass,
          travelers: travelers,
        ),
      );
    });
  }

  void setDeutschlandTicket(bool value) {
    _update(
      (s) => s.copyWith(
        hasDeutschlandTicket: value,
        searchParty: s.searchParty.copyWith(deutschlandTicket: value),
      ),
    );
  }

  void setWeitereReduction(Reduction reduction) {
    _update((s) {
      final travelers = s.searchParty.travelers.map((t) {
        if (t.typ.isPerson) {
          return t.copyWith(weitere: reduction);
        }
        return t;
      }).toList();

      return s.copyWith(
        searchParty: s.searchParty.copyWith(travelers: travelers),
      );
    });
  }

  void setSearchParty(SearchParty party) {
    // An explicit edit — from now on nothing auto-re-seeds the party (#43).
    _update((s) => s.copyWith(searchParty: party, partyCustomized: true));
  }

  /// Seed search defaults from the signed-in DB account. Called from the auth
  /// notifier on successful profile load so the user doesn't have to re-enter
  /// what DB already knows (age, BahnCard, Deutschland-Ticket). Manual changes
  /// after this stick because the apply happens at most once per login.
  void applyFromDbAccount({
    int? age,
    BahnCardType? card,
    bool? hasDeutschlandTicket,
  }) {
    _update((s) {
      final newCard = card ?? s.bahnCard;
      final newDTicket = hasDeutschlandTicket ?? s.hasDeutschlandTicket;
      return s.copyWith(
        age: age ?? s.age,
        bahnCard: newCard,
        hasDeutschlandTicket: newDTicket,
        // Seed the party from the account only if the rider hasn't set their own.
        // This runs on every DB restore, so clobbering here reset a customised
        // party on every app start (#43).
        searchParty: s.partyCustomized
            ? s.searchParty.copyWith(deutschlandTicket: newDTicket)
            : SearchParty.fromSettings(newCard, newDTicket),
      );
    });
  }

  void setAge(int age) => _update((s) => s.copyWith(age: age));

  void setApiDelay(int ms) => _update((s) => s.copyWith(apiDelayMs: ms));

  void setTrwlAutoCheckin(bool value) =>
      _update((s) => s.copyWith(trwlAutoCheckin: value));

  void setTrwlVisibility(int value) =>
      _update((s) => s.copyWith(trwlVisibility: value));

  void setRemindersEnabled(bool value) =>
      _update((s) => s.copyWith(remindersEnabled: value));

  void setReminderLeadMinutes(int value) =>
      _update((s) => s.copyWith(reminderLeadMinutes: value));

  void setTransferAlerts(bool value) =>
      _update((s) => s.copyWith(transferAlerts: value));

  void setArrivalAlertEnabled(bool value) =>
      _update((s) => s.copyWith(arrivalAlertEnabled: value));

  void setArrivalAlarmSound(bool value) =>
      _update((s) => s.copyWith(arrivalAlarmSound: value));

  void setExitAlarmEnabled(bool value) =>
      _update((s) => s.copyWith(exitAlarmEnabled: value));

  void setTransferProfile(TransferProfile profile) =>
      _update((s) => s.copyWith(transferProfile: profile));
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
