// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hams/app/app.dart';
import 'package:hams/core/persistence/app_preferences.dart';
import 'package:hams/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('theme change keeps Settings open', (t) async {
    SharedPreferences.setMockInitialValues({'onboardingDone': true});
    final p = await AppPreferences.load();
    await t.pumpWidget(HamsApp(preferences: p));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    GoRouter.of(t.element(find.byType(Scaffold).first)).push('/settings');
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(SettingsScreen), findsOneWidget);
    await t.tap(find.text('Dark'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(SettingsScreen), findsOneWidget);
  });
}
