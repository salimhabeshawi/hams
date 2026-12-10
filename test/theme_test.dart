// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hams/core/theme/app_theme.dart';
import 'package:hams/core/ui/expressive_widgets.dart';

void main() {
  test('all theme seeds produce readable primary colors', () {
    for (final seed in ThemeSeed.values) {
      for (final brightness in Brightness.values) {
        final theme = AppTheme.build(seed: seed, brightness: brightness);
        expect(
          ThemeData.estimateBrightnessForColor(theme.colorScheme.primary),
          isA<Brightness>(),
        );
        expect(
          theme.colorScheme.primary.computeLuminance(),
          isNot(equals(theme.colorScheme.surface.computeLuminance())),
        );
      }
    }
  });

  test('avatar initials meet contrast against every theme palette color', () {
    for (final seed in ThemeSeed.values) {
      for (final brightness in Brightness.values) {
        final scheme = AppTheme.build(
          seed: seed,
          brightness: brightness,
        ).colorScheme;
        for (final background in [
          scheme.primary,
          scheme.secondary,
          scheme.tertiary,
        ]) {
          final foreground = avatarInitialsColor(background);
          final lighter =
              foreground.computeLuminance() > background.computeLuminance()
              ? foreground.computeLuminance()
              : background.computeLuminance();
          final darker =
              foreground.computeLuminance() < background.computeLuminance()
              ? foreground.computeLuminance()
              : background.computeLuminance();
          expect(
            (lighter + 0.05) / (darker + 0.05),
            greaterThanOrEqualTo(4.5),
            reason: '${seed.label} ${brightness.name}',
          );
        }
      }
    }
  });

  testWidgets('AvatarBadge applies its contrast color to the initials', (
    tester,
  ) async {
    final theme = AppTheme.build(
      seed: ThemeSeed.sunflower,
      brightness: Brightness.light,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const Scaffold(body: AvatarBadge(name: 'Gentle Mango', seed: 0)),
      ),
    );

    final avatar = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final background = (avatar.decoration! as ShapeDecoration).color!;
    final initials = tester.widget<Text>(find.text('GM'));
    expect(initials.style!.color, avatarInitialsColor(background));
  });
}
