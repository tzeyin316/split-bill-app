// lib/features/auth/pages/syncing_page.dart

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/sync_service.dart';

/// Sits between login/cold-start and Home. Awaits the initial full sync
/// (push + pull) before navigating on, so HomePage's IndexedStack — and
/// every one-shot local-SQLite read inside it (TaxController.load(),
/// group list, etc.) — never builds until local data is actually fresh.
///
/// SyncService.syncAll() already swallows its own errors and returns
/// normally (see sync_service.dart), including the offline case, so this
/// page can't get stuck waiting forever — worst case it proceeds to Home
/// with whatever local data already existed, same as before this change.
class SyncingPage extends StatefulWidget {
  const SyncingPage({super.key});

  @override
  State<SyncingPage> createState() => _SyncingPageState();
}

class _SyncingPageState extends State<SyncingPage> {
  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    await SyncService.instance.syncAll();
    // Open the router's gate before navigating on. syncAll() swallows its
    // own errors and returns normally (offline included), so we mark the
    // initial sync done unconditionally — worst case Home shows whatever
    // local data already existed, which is the intended behaviour. Set it
    // before the go() below so the redirect for routeHome sees it true and
    // lets us through instead of bouncing us back here.
    SyncService.instance.markInitialSyncDone();
    if (!mounted) return;
    context.go(AppConstants.routeHome);
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: AppColors.primary,
        ),
      ),
    );
  }
}
