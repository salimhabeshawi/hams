// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hams/core/persistence/app_preferences.dart';
import 'package:hams/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('theme mode choices have visible gaps between them', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await AppPreferences.load();
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(preferences: preferences, onThemeChanged: () {}),
      ),
    );

    Rect buttonRect(String label) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byType(FilledButton),
      );
      return tester.getRect(button.first);
    }

    final light = buttonRect('Light');
    final system = buttonRect('System');
    final dark = buttonRect('Dark');
    expect(system.left - light.right, closeTo(8, 0.1));
    expect(dark.left - system.right, closeTo(8, 0.1));
  });
}
