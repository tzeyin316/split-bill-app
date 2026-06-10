import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/local/local_database.dart';
import '../../../data/local/session_manager.dart';

class AuthResult {
  final bool success;
  final String? errorMessage;

  const AuthResult.ok() : success = true, errorMessage = null;
  const AuthResult.fail(this.errorMessage) : success = false;
}

class AuthController {
  AuthController._();
  static final AuthController instance = AuthController._();

  SupabaseClient get _client => Supabase.instance.client;

  User? get currentUser => _client.auth.currentUser;
  bool get isLoggedIn => currentUser != null;

  // ── Sign Up ───────────────────────────────────────────────────────────────

  Future<AuthResult> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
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

      // Upsert profile row in Supabase (trigger may handle this, but we
      // do it explicitly to stay in sync).
      await _upsertSupabaseProfile(
        userId: user.id,
        username: name.trim(),
        email: email.trim(),
      );

      // Mirror to local SQLite.
      await LocalDatabase.instance.upsertProfile(
        userId: user.id,
        username: name.trim(),
        email: email.trim(),
      );

      await SessionManager.instance.touch();
      return const AuthResult.ok();
    } on AuthException catch (e) {
      return AuthResult.fail(_friendlyAuthError(e.message));
    } catch (e) {
      return AuthResult.fail('Unexpected error. Please try again.');
    }
  }

  // ── Sign In ───────────────────────────────────────────────────────────────

  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final user = response.user;
      if (user == null) {
        return const AuthResult.fail('Login failed. Please try again.');
      }

      // Refresh local SQLite profile from Supabase.
      await _syncProfileLocally(user);

      await SessionManager.instance.touch();
      return const AuthResult.ok();
    } on AuthException catch (e) {
      return AuthResult.fail(_friendlyAuthError(e.message));
    } catch (e) {
      return AuthResult.fail('Unexpected error. Please try again.');
    }
  }

  // ── Sign Out ──────────────────────────────────────────────────────────────

  Future<void> signOut() async {
    await _client.auth.signOut();
    await SessionManager.instance.clear();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Future<void> _upsertSupabaseProfile({
    required String userId,
    required String username,
    required String email,
  }) async {
    try {
      await _client.from('profile').upsert({
        'user_id': userId,
        'username': username,
        'email': email,
      });
    } catch (_) {
      // Non-fatal; the DB trigger may have already inserted the row.
    }
  }

  Future<void> _syncProfileLocally(User user) async {
    // Try fetching from Supabase first; fall back gracefully.
    try {
      final row = await _client
          .from('profile')
          .select()
          .eq('user_id', user.id)
          .maybeSingle();

      if (row != null) {
        await LocalDatabase.instance.upsertProfile(
          userId: user.id,
          username: row['username'] as String? ?? '',
          email: row['email'] as String?,
        );
        return;
      }
    } catch (_) {}

    // Fallback: write minimal data from auth metadata.
    final meta = user.userMetadata;
    await LocalDatabase.instance.upsertProfile(
      userId: user.id,
      username: (meta?['username'] as String?) ?? user.email ?? 'User',
      email: user.email,
    );
  }

  String _friendlyAuthError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login')) {
      return 'Incorrect email or password.';
    }
    if (lower.contains('email already registered') ||
        lower.contains('already been registered')) {
      return 'This email is already registered. Try logging in instead.';
    }
    if (lower.contains('password')) {
      return 'Password must be at least 6 characters.';
    }
    if (lower.contains('rate limit')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    return raw;
  }
}