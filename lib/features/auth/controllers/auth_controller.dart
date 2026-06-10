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

      // 2. Mirror the exact same row into local SQLite database
      await LocalDatabase.instance.insertProfile(
        userId: user.id,
        username: name.trim(),
        email: email.trim(),
        createdAt: createdAt,
      );

      await SessionManager.instance.touch();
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

      // 2. Fetch the existing profile row from Supabase.
      await _syncProfileOnLogin(user);

      await SessionManager.instance.touch();
      return const AuthResult.ok();
    } on AuthException catch (e) {
      return AuthResult.fail(_friendlyAuthError(e.message));
    } catch (_) {
      return const AuthResult.fail('Something went wrong. Please try again.');
    }
  }

  // ── Sign Out ──────────────────────────────────────────────────────────────

  Future<void> signOut() async {
    await _client.auth.signOut();
    await SessionManager.instance.clear();
  }

  // ── Profile sync on login ─────────────────────────────────────────────────

  /// Reads the profile row from Supabase public.profile and writes it to
  /// local SQLite, preserving the original created_at from the database.
  Future<void> _syncProfileOnLogin(User user) async {
    try {
      final row = await _client
          .from('profile')
          .select('user_id, username, email, created_at')
          .eq('user_id', user.id)
          .single(); // throws if row missing

      final username = (row['username'] as String?) ?? '';
      final email = (row['email'] as String?) ?? user.email ?? '';
      final createdAt =
          (row['created_at'] as String?) ??
          DateTime.now().toUtc().toIso8601String();

      // Write to local SQLite — preserves the original created_at.
      await LocalDatabase.instance.updateProfile(
        userId: user.id,
        username: username,
        email: email,
        createdAt: createdAt,
      );
    } catch (_) {
      // Profile row missing (e.g. created before this schema) — write a
      // best-effort row so the app doesn't break locally.
      final meta = user.userMetadata;
      final username = (meta?['username'] as String?) ?? user.email ?? 'User';
      final createdAt = user.createdAt.isNotEmpty
          ? user.createdAt
          : DateTime.now().toUtc().toIso8601String();

      // Also push to Supabase so the gap is filled.
      try {
        await _client.from('profile').upsert({
          'user_id': user.id,
          'username': username,
          'email': user.email ?? '',
          'created_at': createdAt,
        });
      } catch (_) {}

      await LocalDatabase.instance.updateProfile(
        userId: user.id,
        username: username,
        email: user.email ?? '',
        createdAt: createdAt,
      );
    }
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
