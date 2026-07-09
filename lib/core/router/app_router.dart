import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/app_constants.dart';
import '../../features/auth/pages/auth_page.dart';
import '../../features/auth/pages/syncing_page.dart';
import '../../features/home/pages/home_page.dart';
import '../../features/onboarding/controllers/home_shell_controller.dart';
import '../../data/local/session_manager.dart';
import '../../data/services/sync_service.dart';

class AppRouter {
  AppRouter._();

  static final GoRouter router = GoRouter(
    initialLocation: AppConstants.routeLogin,
    redirect: _redirect,
    routes: [
      GoRoute(
        path: AppConstants.routeLogin,
        builder: (_, __) => const LoginPage(),
      ),
      GoRoute(
        path: AppConstants.routeRegister,
        builder: (_, __) => const RegisterPage(),
      ),
      GoRoute(
        path: AppConstants.routeHome,
        builder: (_, __) => HomePage(key: HomeShellController.instance.homeKey),
      ),
      GoRoute(
        path: AppConstants.routeSyncing,
        builder: (_, __) => const SyncingPage(),
      ),
    ],
  );

  static Future<String?> _redirect(
    BuildContext context,
    GoRouterState state,
  ) async {
    final user = Supabase.instance.client.auth.currentUser;
    final isLoggedIn = user != null;
    final goingToAuth = state.matchedLocation == AppConstants.routeLogin ||
        state.matchedLocation == AppConstants.routeRegister;

    if (isLoggedIn) {
      // Check for 30-day inactivity.
      final expired = await SessionManager.instance.isSessionExpired();
      if (expired) {
        await Supabase.instance.client.auth.signOut();
        await SessionManager.instance.clear();
        return AppConstants.routeLogin;
      }

      // Touch session on every navigation.
      await SessionManager.instance.touch();

      // Already logged in → skip auth pages, but route through SyncingPage
      // first rather than straight to Home. Home's IndexedStack builds
      // every tab immediately (TaxPage, group list, etc.), each doing a
      // one-shot read from local SQLite in initState() — if we land on
      // Home before the initial pull lands, those reads race an empty
      // local DB and render blank. SyncingPage awaits syncAll() itself and
      // only then navigates to Home, so this covers both post-login and
      // cold app-open-with-restored-session.
      if (goingToAuth) return AppConstants.routeSyncing;

      // Every navigation after that just tops up in the background —
      // SyncService.syncAll() dedupes against any sync already in flight
      // (e.g. the one SyncingPage kicked off), so this is a no-op cost if
      // one's already running, and a normal background refresh otherwise.
      SyncService.instance.syncAll();
    } else {
      // Not logged in → force to login.
      if (!goingToAuth) return AppConstants.routeLogin;
    }

    return null; // no redirect needed
  }
}
