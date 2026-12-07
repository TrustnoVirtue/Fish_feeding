import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:workmanager/workmanager.dart';

import 'app_theme.dart';
import 'home_page.dart';
import 'services/background_tasks.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (error) {
    runApp(FirebaseErrorApp(error: error.toString()));
    return;
  }

  // Keep startup light: on-device AI is initialized on first use instead.
  try {
    await NotificationService.instance.ensureInitialized();
  } catch (_) {}
  try {
    await Workmanager().initialize(backgroundCallbackDispatcher);
  } catch (_) {}

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppTheme.background,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(const MyApp());
}

/// Shown when Firebase fails to init (e.g. missing google-services.json).
class FirebaseErrorApp extends StatelessWidget {
  const FirebaseErrorApp({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppCard(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: const BoxDecoration(
                      color: AppTheme.dangerLight,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Symbols.warning,
                      size: 32,
                      color: AppTheme.danger,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Firebase init failed', style: AppTheme.title),
                  const SizedBox(height: 8),
                  Text(
                    error,
                    textAlign: TextAlign.center,
                    style: AppTheme.body2.copyWith(
                      color: AppTheme.lightText,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.notWhite,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Android: place google-services.json in android/app/ '
                      'and rebuild.',
                      textAlign: TextAlign.center,
                      style: AppTheme.caption,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AquaSmart',
      theme: AppTheme.theme,
      home: const HomePage(),
    );
  }
}
