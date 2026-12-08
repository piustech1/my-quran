import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'screens/splash_screen.dart';
import 'services/admob_service.dart';
import 'services/firebase_sync_service.dart';
import 'services/storage_service.dart';
import 'services/theme_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.piustech.my_quran.channel.audio',
    androidNotificationChannelName: 'Quran Recitation',
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: false,
  );

  final themeService = ThemeService();
  await themeService.init();

  // Initialize Firebase Realtime Database & Auth sync (local-first fallback if config is deferred)
  try {
    await FirebaseSyncService().init();
  } catch (e) {
    debugPrint('Firebase init handled: $e');
  }

  // Hydrate reactive storage notifiers & initialize AdMob (non-blocking)
  unawaited(StorageService().refreshNotifiers());
  unawaited(AdMobService().init());

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const MyQuranApp());
}

class MyQuranApp extends StatelessWidget {
  const MyQuranApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeService = ThemeService();

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'My Quran',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme, // Light theme is default priority
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: const SplashScreen(),
        );
      },
    );
  }
}
