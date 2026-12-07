import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/theme/app_theme.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/settings/welcome_screen.dart';

class WaSendDeskApp extends ConsumerWidget {
  const WaSendDeskApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsControllerProvider);
    final themeMode = settingsAsync.valueOrNull?.themeMode ?? ThemeMode.system;

    return MaterialApp(
      title: 'WA Send Desk',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: settingsAsync.when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (e, _) =>
            Scaffold(body: Center(child: Text('Startup error: $e'))),
        data: (settings) {
          if (!settings.hasCompletedOnboarding) {
            return const WelcomeScreen();
          }
          return const HomeShell();
        },
      ),
    );
  }
}
