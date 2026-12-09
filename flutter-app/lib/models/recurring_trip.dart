import 'journey.dart';

/// What a recurring trip tells the rider each day (#123).
enum RecurringNotifyMode {
  /// Only when something is wrong: delay, cancellation, platform change, or
  /// the connection is missing from today's timetable.
  disruptionsOnly,

  /// Every day, with platform and live delay ("dann einfach Gleis geben").
  always,
}

/// Which days a recurring trip runs on.
enum RecurringPattern { weekdays, daily, custom }

/// A connection the rider takes again and again ("jeden Werktag 7:12 Bus 7").
///
/// Stores the trip it was made from as [template]. Each day of the pattern
/// the app searches that day's run once (same stations, same lines, same
/// planned departure), saves it as a normal saved trip, and notifies from it.
/// Live tracking and the existing reminder channels then work as for any other
/// saved trip.
class RecurringTrip {
  /// Stable id: the template's saved-trip key at creation.
  final String id;
  final Journey template;

  /// Days of the week, [DateTime.monday] (1) … [DateTime.sunday] (7).
  final Set<int> weekdays;

  /// Minutes before the planned departure the daily ping fires.
  final int leadMinutes;
  final RecurringNotifyMode mode;

  /// Paused trips keep their settings but do nothing.
  final bool enabled;
  final int createdAtMs;

  /// The last definite daily lookup: which day (Berlin `yyyy-MM-dd`) it was
  /// for and whether that day's connection was found. [lookupAtMs] is the
  /// last attempt, also a failed one (throttles retries). One successful
  /// search per day is the whole network cost of a recurring trip.
  final String? lookupDate;
  final bool lookupFound;
  final int lookupAtMs;

  const RecurringTrip({
    required this.id,
    required this.template,
    required this.weekdays,
    this.leadMinutes = 15,
    this.mode = RecurringNotifyMode.always,
    this.enabled = true,
    this.createdAtMs = 0,
    this.lookupDate,
    this.lookupFound = false,
    this.lookupAtMs = 0,
  });

  static const Set<int> weekdaySet = {1, 2, 3, 4, 5};
  static const Set<int> everyDay = {1, 2, 3, 4, 5, 6, 7};

  RecurringPattern get pattern {
    if (weekdays.length == 7) return RecurringPattern.daily;
    if (weekdays.length == 5 && weekdays.containsAll(weekdaySet)) {
      return RecurringPattern.weekdays;
    }
    return RecurringPattern.custom;
  }

  RecurringTrip copyWith({
    Set<int>? weekdays,
    int? leadMinutes,
    RecurringNotifyMode? mode,
    bool? enabled,
    String? lookupDate,
    bool? lookupFound,
    int? lookupAtMs,
  }) => RecurringTrip(
    id: id,
    template: template,
    weekdays: weekdays ?? this.weekdays,
    leadMinutes: leadMinutes ?? this.leadMinutes,
    mode: mode ?? this.mode,
    enabled: enabled ?? this.enabled,
    createdAtMs: createdAtMs,
    lookupDate: lookupDate ?? this.lookupDate,
    lookupFound: lookupFound ?? this.lookupFound,
    lookupAtMs: lookupAtMs ?? this.lookupAtMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'template': template.toJson(),
    'weekdays': (weekdays.toList()..sort()),
    'leadMinutes': leadMinutes,
    'mode': mode.name,
    'enabled': enabled,
    'createdAtMs': createdAtMs,
    'lookupDate': lookupDate,
    'lookupFound': lookupFound,
    'lookupAtMs': lookupAtMs,
  };

  factory RecurringTrip.fromJson(Map<String, dynamic> json) => RecurringTrip(
    id: json['id'] as String? ?? '',
    template: Journey.fromJson(
      json['template'] as Map<String, dynamic>? ?? const {},
    ),
    weekdays: (json['weekdays'] as List<dynamic>? ?? const [])
        .whereType<num>()
        .map((n) => n.toInt())
        .where((d) => d >= 1 && d <= 7)
        .toSet(),
    leadMinutes: (json['leadMinutes'] as num?)?.toInt() ?? 15,
    mode: RecurringNotifyMode.values.firstWhere(
      (m) => m.name == json['mode'],
      orElse: () => RecurringNotifyMode.always,
    ),
    enabled: json['enabled'] as bool? ?? true,
    createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    lookupDate: json['lookupDate'] as String?,
    lookupFound: json['lookupFound'] as bool? ?? false,
    lookupAtMs: (json['lookupAtMs'] as num?)?.toInt() ?? 0,
  );
}
