import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/app_constants.dart';
import '../../features/auth/pages/auth_page.dart';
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

      // Already logged in → skip auth pages.
      if (goingToAuth) return AppConstants.routeHome;

      // Session is valid — kick off a background sync so local SQLite is
      // populated on every app open, including when the session is restored
      // without the user needing to log in again.
      SyncService.instance.syncAll();
    } else {
      // Not logged in → force to login.
      if (!goingToAuth) return AppConstants.routeLogin;
    }

    return null; // no redirect needed
  }
}
