import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/recurring_trips_provider.dart';

/// Invisible: runs the daily lookup of recurring trips (#123) on app open, on
/// every resume and every few minutes while the app is in the foreground.
///
/// [RecurringTripsNotifier.runDue] decides whether anything is due (no
/// network when not), so frequent ticks cost nothing. The timer keeps ticking
/// while the GPS companion holds the process alive in the background.
class RecurringTripRunner extends ConsumerStatefulWidget {
  const RecurringTripRunner({super.key});

  @override
  ConsumerState<RecurringTripRunner> createState() =>
      _RecurringTripRunnerState();
}

class _RecurringTripRunnerState extends ConsumerState<RecurringTripRunner>
    with WidgetsBindingObserver {
  static const _tick = Duration(minutes: 5);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    _timer = Timer.periodic(_tick, (_) => _run());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _run();
  }

  void _run() {
    if (!mounted) return;
    unawaited(ref.read(recurringTripsProvider.notifier).runDue());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
