import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../models/traewelling_models.dart';
import '../services/oauth_browser.dart';
import '../services/traewelling_service.dart';
import 'service_providers.dart';

/// Authentication state for the Träwelling integration.
class TraewellingAuthState {
  /// null while we haven't checked storage yet (splash/initial).
  final bool initialized;
  final TrwlUser? user;
  final bool isLoading;
  final String? error;

  const TraewellingAuthState({
    this.initialized = false,
    this.user,
    this.isLoading = false,
    this.error,
  });

  bool get isLoggedIn => user != null;

  TraewellingAuthState copyWith({
    bool? initialized,
    TrwlUser? user,
    bool? isLoading,
    String? error,
    bool clearUser = false,
    bool clearError = false,
  }) {
    return TraewellingAuthState(
      initialized: initialized ?? this.initialized,
      user: clearUser ? null : (user ?? this.user),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Shown when a session was dropped because Träwelling granted it no usable
/// permissions — the only fix is a fresh login that asks for the explicit
/// scopes (#101).
String get _kReconnect => tr(
  'Träwelling-Verbindung erneuern: die App braucht jetzt einzelne Berechtigungen. Bitte neu verbinden.',
);

class TraewellingAuthNotifier extends Notifier<TraewellingAuthState> {
  TraewellingService get _service => ref.read(traewellingServiceProvider);

  @override
  TraewellingAuthState build() {
    // The service throws the session away on its own when Träwelling rejects
    // the refresh token or hands out a grant without scopes (#101). Mirror
    // that here so the UI stops claiming a connection that no longer exists.
    _service.onSessionCleared = () {
      if (!state.isLoggedIn) return;
      state = state.copyWith(clearUser: true, error: _kReconnect);
    };
    ref.onDispose(() => _service.onSessionCleared = null);
    ready = _restore();
    return const TraewellingAuthState();
  }

  /// Completes once the stored session was restored (or found missing).
  /// Await it before deciding "logged in or not" on a cold provider.
  late Future<void> ready;

  /// On startup: if a token exists, keep the user logged in. We show the last
  /// cached profile immediately, then revalidate in the background. Only a
  /// genuine 401 (token rejected/expired) logs the user out — a transient
  /// network error must NOT drop a valid session (#39).
  Future<void> _restore() async {
    if (!await _service.hasSession()) {
      state = state.copyWith(initialized: true, clearUser: true);
      return;
    }

    // A session whose grant we recorded and that is missing a scope the app
    // needs can never work — `/auth/user` would still answer, so we'd look
    // connected while every check-in 403s (#101). Drop it up front.
    if (!await _service.hasRequiredScopes()) {
      await _service.logout();
      state = state.copyWith(
        initialized: true,
        clearUser: true,
        error: _kReconnect,
      );
      return;
    }

    // Show any cached profile right away so the account looks connected.
    final cached = await _service.cachedUser();
    state = state.copyWith(initialized: true, user: cached);

    try {
      final user = await _service.currentUser();
      state = state.copyWith(user: user ?? cached);
    } on TraewellingException catch (e) {
      if (e.status == 401) {
        // Token really is invalid — _send already cleared it.
        await _service.logout();
        state = state.copyWith(clearUser: true);
      }
      // Any other failure (timeout/offline/5xx): keep the session + cached user.
    } catch (_) {
      // Non-API error — keep the session; don't punish a flaky network.
    }
  }

  Future<void> login() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = await _service.login();
      state = state.copyWith(isLoading: false, user: user);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: _humanize(e),
        clearUser: true,
      );
    }
  }

  Future<void> logout() async {
    await _service.logout();
    state = const TraewellingAuthState(initialized: true);
    // Drop any cached feed/social data tied to the old session.
    ref.invalidate(trwlDashboardProvider);
    ref.invalidate(trwlFollowersProvider);
    ref.invalidate(trwlFollowingsProvider);
    ref.invalidate(trwlFollowRequestsProvider);
  }

  Future<void> refreshUser() async {
    try {
      final user = await _service.currentUser();
      state = state.copyWith(user: user);
    } catch (_) {
      /* keep current */
    }
  }

  String _humanize(Object e) {
    if (e is OAuthCanceled) return tr('Anmeldung abgebrochen');
    final msg = e is TraewellingException ? e.message : e.toString();
    if (msg.contains('CANCELED') || msg.contains('cancel')) {
      return tr('Anmeldung abgebrochen');
    }
    return msg;
  }
}

final traewellingAuthProvider =
    NotifierProvider<TraewellingAuthNotifier, TraewellingAuthState>(
      TraewellingAuthNotifier.new,
    );

// --- Read-only feeds (auto-disposed, refreshable via ref.invalidate) --------

final trwlDashboardProvider = FutureProvider.autoDispose<List<TrwlStatus>>((
  ref,
) async {
  return ref.watch(traewellingServiceProvider).dashboard();
});

/// Global feed — recent check-ins from everyone (Feed tab "Global").
final trwlGlobalFeedProvider = FutureProvider.autoDispose<List<TrwlStatus>>((
  ref,
) async {
  return ref.watch(traewellingServiceProvider).globalDashboard();
});

final trwlFollowersProvider = FutureProvider.autoDispose<List<TrwlUser>>((
  ref,
) async {
  return ref.watch(traewellingServiceProvider).followers();
});

final trwlFollowingsProvider = FutureProvider.autoDispose<List<TrwlUser>>((
  ref,
) async {
  return ref.watch(traewellingServiceProvider).followings();
});

final trwlFollowRequestsProvider = FutureProvider.autoDispose<List<TrwlUser>>((
  ref,
) async {
  return ref.watch(traewellingServiceProvider).followRequests();
});

/// Another user's public profile + statuses, keyed by username.
final trwlUserProfileProvider = FutureProvider.autoDispose
    .family<TrwlUser, String>((ref, username) async {
      return ref.watch(traewellingServiceProvider).userProfile(username);
    });

final trwlUserStatusesProvider = FutureProvider.autoDispose
    .family<List<TrwlStatus>, String>((ref, username) async {
      return ref.watch(traewellingServiceProvider).userStatuses(username);
    });
