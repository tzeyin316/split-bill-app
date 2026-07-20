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
    final loc = state.matchedLocation;
    final goingToAuth =
        loc == AppConstants.routeLogin || loc == AppConstants.routeRegister;

    if (isLoggedIn) {
      // Check for 30-day inactivity.
      final expired = await SessionManager.instance.isSessionExpired();
      if (expired) {
        await Supabase.instance.client.auth.signOut();
        await SessionManager.instance.clear();
        // Re-arm the gate — this is a logout, the next sign-in must sync
        // through SyncingPage again before Home builds.
        SyncService.instance.resetInitialSync();
        return AppConstants.routeLogin;
      }

      // Touch session on every navigation.
      await SessionManager.instance.touch();

      // Gate EVERY logged-in entry through SyncingPage until the initial
      // full sync has completed once this session.
      //
      // This used to fire only when arriving from an auth page
      // (goingToAuth), which covered cold-start-with-restored-session
      // (initialLocation is routeLogin, redirected here) but NOT a fresh
      // sign in/sign up: the auth page go()s straight to Home, where
      // goingToAuth is false, so the gate was skipped. Those landed on
      // Home while syncAll() was still running in the background, and
      // HomePage's IndexedStack builds GroupListPage immediately — its
      // one-shot initState read then hit an empty local DB and never
      // refreshed (an IndexedStack never re-runs initState). Gating on the
      // sync-done flag instead of the arrival route closes every entry
      // path uniformly.
      //
      // SyncingPage awaits syncAll() and only then flips the flag (see
      // syncing_page.dart / SyncService.markInitialSyncDone), so the very
      // next redirect for routeHome falls through past this block.
      if (!SyncService.instance.initialSyncDone) {
        return loc == AppConstants.routeSyncing
            ? null
            : AppConstants.routeSyncing;
      }

      // Initial sync already done this session. Keep the user off the auth
      // and syncing pages, then just top up in the background —
      // SyncService.syncAll() dedupes against any sync already in flight,
      // so this is a no-op cost if one's running and a normal background
      // refresh otherwise.
      if (goingToAuth || loc == AppConstants.routeSyncing) {
        return AppConstants.routeHome;
      }
      SyncService.instance.syncAll();
    } else {
      // Not logged in → force to login.
      if (!goingToAuth) return AppConstants.routeLogin;
    }

    return null; // no redirect needed
  }
}
