// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/l10n/l10n.dart';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/persistence/app_preferences.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/error_guard.dart';
import '../features/about/about_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/role_select/role_select_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/speaker/speaker_screen.dart';
import '../features/listener/listener_screen.dart';
import '../features/help/help_screen.dart';
import '../features/diagnostics/diagnostics_screen.dart';
import '../features/questions/questions_controller.dart';
import '../platform/engine.dart';

class HamsApp extends StatefulWidget {
  const HamsApp({super.key, this.preferences});
  final AppPreferences? preferences;
  @override
  State<HamsApp> createState() => _HamsAppState();
}

class _HamsAppState extends State<HamsApp> {
  late Future<AppPreferences> _preferences;
  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences == null
        ? AppPreferences.load()
        : Future<AppPreferences>.value(widget.preferences!);
    _registerFontLicense();
  }

  static bool _fontLicenseRegistered = false;

  static void _registerFontLicense() {
    if (_fontLicenseRegistered) return;
    _fontLicenseRegistered = true;
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(const [
        'Roboto Flex',
      ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppPreferences>(
    future: _preferences,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return MaterialApp(
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      context.l10n.unexpectedErrorTitle,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.l10n.preferencesFailed,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() {
                        _preferences = AppPreferences.load();
                      }),
                      child: Text(context.l10n.retry),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      if (!snapshot.hasData) {
        return const MaterialApp(
          home: Scaffold(body: Center(child: CircularProgressIndicator())),
        );
      }
      return _ThemedApp(preferences: snapshot.data!);
    },
  );
}

class _ThemedApp extends StatefulWidget {
  const _ThemedApp({required this.preferences});
  final AppPreferences preferences;
  @override
  State<_ThemedApp> createState() => _ThemedAppState();
}

class _ThemedAppState extends State<_ThemedApp> with WidgetsBindingObserver {
  late ThemeSeed seed = widget.preferences.themeSeed;
  late AppThemeMode mode = widget.preferences.themeMode;
  late bool amoled = widget.preferences.amoled;
  // Created once: a new router would drop the user back on the first screen.
  late final GoRouter _router = GoRouter(
    initialLocation: widget.preferences.onboardingDone ? '/' : '/onboarding',
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => RoleSelectScreen(preferences: widget.preferences),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => OnboardingScreen(preferences: widget.preferences),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => SettingsScreen(
          preferences: widget.preferences,
          onThemeChanged: _refreshTheme,
        ),
      ),
      GoRoute(path: '/about', builder: (_, _) => const AboutScreen()),
      GoRoute(path: '/help', builder: (_, _) => const HelpScreen()),
      GoRoute(
        path: '/diagnostics',
        builder: (_, _) => DiagnosticsScreen(preferences: widget.preferences),
      ),
      GoRoute(
        path: '/speak',
        builder: (_, _) => SpeakerScreen(preferences: widget.preferences),
      ),
      GoRoute(
        path: '/listen',
        builder: (_, _) => ListenerScreen(preferences: widget.preferences),
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openTappedQuestions());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _openTappedQuestions();
  }

  /// A tapped notification leads to the list, whatever screen is showing.
  Future<void> _openTappedQuestions() async {
    String? role;
    try {
      role = await Engine().takeOpenQuestions();
    } on Exception catch (error) {
      debugPrint('Hams notification tap check failed: $error');
    }
    if (role == null || !mounted) return;
    QuestionsController.openRequested = true;
    final path = role == 'speaker' ? '/speak' : '/listen';
    final matches = _router.routerDelegate.currentConfiguration;
    if (matches.isNotEmpty && matches.last.matchedLocation == path) return;
    _router.go('/');
    unawaited(_router.push(path));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.build(seed: seed, brightness: Brightness.light),
      darkTheme: AppTheme.build(
        seed: seed,
        brightness: Brightness.dark,
        amoled: amoled,
      ),
      themeMode: mode == AppThemeMode.system
          ? ThemeMode.system
          : mode == AppThemeMode.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      routerConfig: _router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: MediaQuery.textScalerOf(context)
              .clamp(minScaleFactor: 1, maxScaleFactor: 1.2),
        ),
        child: ValueListenableBuilder<String?>(
          valueListenable: AppErrorGuard.error,
          builder: (context, errorMessage, _) {
            if (errorMessage == null) return child!;
            final l10n = AppLocalizations.of(context);
            return Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, size: 48),
                        const SizedBox(height: 12),
                        Text(
                          context.l10n.unexpectedErrorTitle,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          l10n?.unexpectedErrorBody ??
                              context.l10n.unexpectedErrorBody,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: AppErrorGuard.clear,
                          child: Text(l10n?.retry ?? context.l10n.retry),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _refreshTheme() => setState(() {
    seed = widget.preferences.themeSeed;
    mode = widget.preferences.themeMode;
    amoled = widget.preferences.amoled;
  });
}
