import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_constants.dart';

/// Manages the 30-day inactivity session rule.
///
/// Call [touch] on every meaningful user interaction (app foreground, page load).
/// Call [isSessionExpired] on cold start to decide whether to force re-login.
class SessionManager {
  SessionManager._();
  static final SessionManager instance = SessionManager._();

  /// Persist the current timestamp as the last active moment.
  Future<void> touch() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AppConstants.prefLastActiveAt,
      DateTime.now().toIso8601String(),
    );
  }

  /// Returns true if the stored last-active timestamp is older than
  /// [AppConstants.sessionInactivityDays] days — or if no timestamp exists.
  Future<bool> isSessionExpired() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.prefLastActiveAt);
    if (raw == null) return true;

    final lastActive = DateTime.tryParse(raw);
    if (lastActive == null) return true;

    final diff = DateTime.now().difference(lastActive);
    return diff.inDays >= AppConstants.sessionInactivityDays;
  }

  /// Clear the stored timestamp (e.g. on explicit logout).
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefLastActiveAt);
  }
}
