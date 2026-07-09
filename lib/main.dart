import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/local/local_database.dart';
import 'data/services/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait orientation.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Initialise Supabase.
  await Supabase.initialize(
    url: AppConstants.supabaseUrl,
    publishableKey: AppConstants.supabasePublishableKey,
    // Supabase Flutter SDK persists session natively; our 30-day check is
    // applied on top of that via SessionManager in the router redirect.
  );

  // Warm up the local SQLite database (creates tables if first launch).
  await LocalDatabase.instance.database;

  // Start the sync engine — registers the connectivity listener so
  // mid-session reconnects automatically trigger a push+pull.
  // The actual first sync runs from app_router.dart once the session
  // is confirmed restored (the earliest point currentUser is non-null).
  SyncService.instance.init();

  runApp(const KongsiLahApp());
}

class KongsiLahApp extends StatelessWidget {
  const KongsiLahApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Kongsi-Lah',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: AppRouter.router,
    );
  }
}
