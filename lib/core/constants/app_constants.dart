class AppConstants {
  // ── Supabase ──────────────────────────────────────────────────────────────
  // Replace these with your actual Supabase project values.
  static const supabaseUrl = 'https://csvefnpemohtskhvkmfo.supabase.co';
  static const supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNzdmVmbnBlbW9odHNraHZrbWZvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODEwMDg4NTMsImV4cCI6MjA5NjU4NDg1M30._QH54Ed_3WJ0kj3Do_Lzt__cW27ybgF8wrHVCorlbmM';

  // ── Session ───────────────────────────────────────────────────────────────
  /// Number of days of inactivity before the local session is cleared.
  static const sessionInactivityDays = 30;

  // ── SharedPreferences keys ────────────────────────────────────────────────
  static const prefLastActiveAt = 'last_active_at';
  static const prefCoachMarkSeenPrefix = 'coach_mark_seen_';

  // ── SQLite ────────────────────────────────────────────────────────────────
  static const localDbName = 'kongsilah.db';
  static const localDbVersion = 11;

  // ── Routes ────────────────────────────────────────────────────────────────
  static const routeLogin = '/login';
  static const routeRegister = '/register';
  static const routeHome = '/home';
}
