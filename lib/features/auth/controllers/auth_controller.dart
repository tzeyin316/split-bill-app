import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/local/local_database.dart';
import '../../../data/local/session_manager.dart';
import '../../../data/repositories/profile_repository.dart';
import '../../../data/services/sync_service.dart';

class AuthResult {
  final bool success;
  final String? errorMessage;

  const AuthResult.ok()
      : success = true,
        errorMessage = null;
  const AuthResult.fail(this.errorMessage) : success = false;
}

class AuthController {
  AuthController._();
  static final AuthController instance = AuthController._();

  SupabaseClient get _client => Supabase.instance.client;
  final _profileRepo = ProfileRepository.instance;

  User? get currentUser => _client.auth.currentUser;
  bool get isLoggedIn => currentUser != null;

  // ── Onboarding tour trigger ─────────────────────────────────────────────
  //
  // In-memory only, deliberately not persisted anywhere — the onboarding
  // tour should auto-start once, immediately after a successful signUp()
  // call in this same running app session. GroupListPage consumes it
  // (reads then clears) right after landing on Home, so it can only ever
  // fire once per sign-up: never again later in the session, never on
  // signIn(), and never after an app restart. This replaces an earlier
  // SharedPreferences "have I seen the tour" check for the auto-start
  // decision specifically — sign-up already tells us everything we need
  // to know, in the moment, with no need to infer it from stored state.
  bool _justSignedUp = false;

  bool consumeJustSignedUp() {
    final value = _justSignedUp;
    _justSignedUp = false;
    return value;
  }

  // ── Sign Up ───────────────────────────────────────────────────────────────

  Future<AuthResult> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      // 1. Create auth user — passing metadata to be read by the database trigger
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'username': name.trim()},
      );

      final user = response.user;
      if (user == null) {
        return const AuthResult.fail(
          'Sign-up failed. Please check your details and try again.',
        );
      }

      final createdAt = (user.createdAt.isNotEmpty)
          ? user.createdAt
          : DateTime.now().toUtc().toIso8601String();

      // 2. Supabase's own DB trigger already created the remote profile row
      //    from the metadata above — just mirror the same values locally.
      await _profileRepo.recordNewProfile(
        userId: user.id,
        username: name.trim(),
        email: email.trim(),
        createdAt: createdAt,
      );

      await SessionManager.instance.touch();
      // Pull the user's data into local SQLite right after registration.
      // Fire-and-forget — don't block the UI waiting for the full pull.
      SyncService.instance.syncAll();
      _justSignedUp = true;
      return const AuthResult.ok();
    } on AuthException catch (e) {
      return AuthResult.fail(_friendlyAuthError(e.message));
    } catch (e) {
      // Expose the raw error string to prevent silent failures
      return AuthResult.fail('Registration sync error: ${e.toString()}');
    }
  }

  // ── Sign In ───────────────────────────────────────────────────────────────

  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    try {
      // 1. Authenticate.
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final user = response.user;
      if (user == null) {
        return const AuthResult.fail('Login failed. Please try again.');
      }

      // 2. Settle the profile — fetch it if it already exists remotely
      //    (the normal case), or create a fallback row if it's genuinely
      //    missing (e.g. a legacy account). Awaited: the profile should be
      //    ready both remotely and locally before the caller proceeds to
      //    the home screen.
      await _profileRepo.ensureProfileExists(
        userId: user.id,
        defaultUsername:
            (user.userMetadata?['username'] as String?) ?? user.email ?? 'User',
        defaultEmail: user.email ?? '',
      );

      await SessionManager.instance.touch();
      // Pull the rest — groups, expenses, payments — into local SQLite.
      // Fire-and-forget — don't block the UI waiting for the full pull.
      SyncService.instance.syncAll();
      return const AuthResult.ok();
    } on AuthException catch (e) {
      return AuthResult.fail(_friendlyAuthError(e.message));
    } catch (_) {
      return const AuthResult.fail('Something went wrong. Please try again.');
    }
  }

  // ── Sign Out ──────────────────────────────────────────────────────────────

  /// Signs the user out locally, regardless of network availability.
  ///
  /// Supabase's signOut() clears the local session first, then makes a
  /// network call to revoke the refresh token on the server. If there's no
  /// internet connection, that network call throws — even though the local
  /// session is already gone. Without handling this, the user would see an
  /// error on their first attempt and only succeed on a second tap (since by
  /// then there's no session left to sign out of, so the network call is
  /// skipped). We treat the server-side revoke as best-effort so sign-out
  /// always completes locally on the first try, online or offline.
  Future<void> signOut() async {
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      // Local session is already cleared by the SDK at this point; the
      // failure here is just the server-side token revoke not going
      // through (e.g. no internet). Safe to ignore for local sign-out.
      debugPrint('signOut: server-side revoke failed, continuing locally: $e');
    }
    // Wipe all local SQLite data so the next user on this device
    // never sees another user's groups, expenses, or payments.
    await LocalDatabase.instance.clearAllLocalData();
    await SessionManager.instance.clear();
    // Re-arm the router's sync gate. Local data was just wiped, so the next
    // sign-in must route back through SyncingPage and repopulate before Home
    // builds — otherwise that next login would skip the gate (flag still
    // true from this session) and land on an empty local DB.
    SyncService.instance.resetInitialSync();
  }

  // ── User-friendly error messages ──────────────────────────────────────────

  String _friendlyAuthError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid login')) {
      return 'Incorrect email or password.';
    }
    if (lower.contains('email already registered') ||
        lower.contains('already been registered') ||
        lower.contains('user already registered')) {
      return 'This email is already registered. Try logging in instead.';
    }
    if (lower.contains('password should be at least') ||
        lower.contains('weak password')) {
      return 'Password must be at least 6 characters.';
    }
    if (lower.contains('rate limit') || lower.contains('too many requests')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    if (lower.contains('network') ||
        lower.contains('socket') ||
        lower.contains('host lookup') ||
        lower.contains('connection')) {
      return 'No internet connection. Please check your network.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Please confirm your email address before logging in.';
    }
    if (lower.contains('invalid email')) {
      return 'Please enter a valid email address.';
    }
    return 'Something went wrong. Please try again.';
  }
}
