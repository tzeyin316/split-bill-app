class AppConstants {
  // ── Supabase ──────────────────────────────────────────────────────────────
  // Replace these with your actual Supabase project values.
  static const supabaseUrl = 'https://csvefnpemohtskhvkmfo.supabase.co';
  static const supabasePublishableKey =
      'sb_publishable_hOlHYE9DQqzMc4loMDW28A_iJiYTG7_';
  // ── Session ───────────────────────────────────────────────────────────────
  /// Number of days of inactivity before the local session is cleared.
  static const sessionInactivityDays = 30;

  // ── SharedPreferences keys ────────────────────────────────────────────────
  static const prefLastActiveAt = 'last_active_at';
  static const prefCoachMarkSeenPrefix = 'coach_mark_seen_';

  // ── SQLite ────────────────────────────────────────────────────────────────
  static const localDbName = 'kongsilah.db';
  static const localDbVersion = 13;

  // ── Routes ────────────────────────────────────────────────────────────────
  static const routeLogin = '/login';
  static const routeRegister = '/register';
  static const routeHome = '/home';
  static const routeSyncing = '/syncing';
}
