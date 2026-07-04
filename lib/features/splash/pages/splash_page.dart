import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/sync_service.dart';

/// Shown once per session for a logged-in user, immediately after login or
/// on cold start once the session is restored. Blocks on a full syncAll()
/// — push whatever's pending, then pull fresh data for every group — so
/// every page after this reads local SQLite already caught up with
/// Supabase. Falls through to Home even if sync fails (e.g. no network);
/// in that case the app just runs on whatever was already cached locally.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    _runInitialSync();
  }

  Future<void> _runInitialSync() async {
    await SyncService.instance.syncAll();
    if (!mounted) return;
    context.go(AppConstants.routeHome);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: AppColors.primary,
              strokeWidth: 2,
            ),
            const SizedBox(height: 16),
            Text(
              'Syncing your groups…',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
