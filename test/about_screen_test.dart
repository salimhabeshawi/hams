// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hams/core/l10n/app_localizations.dart';
import 'package:hams/features/about/about_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  const settingsChannel = MethodChannel('hams/settings');
  final methodCalls = <MethodCall>[];

  setUp(() {
    methodCalls.clear();
    PackageInfo.setMockInitialValues(
      appName: 'Hams',
      packageName: 'org.hams.app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(settingsChannel, (call) async {
          methodCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(settingsChannel, null);
  });

  testWidgets('shows accurate app details and opens the supplied links', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AboutScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Every voice, heard clearly.'), findsOneWidget);
    expect(find.text('Version 1.0.0 (build 1)'), findsOneWidget);
    expect(find.text('GPL-3.0-or-later'), findsOneWidget);
    expect(find.text('@salimhabeshawi'), findsOneWidget);
    expect(methodCalls, isEmpty);

    final source = find.text('github.com/salimhabeshawi/Hams');
    await tester.ensureVisible(source);
    await tester.tap(source);
    await tester.pump();

    final support = find.text('@salimhabeshawi');
    await tester.ensureVisible(support);
    await tester.tap(support);
    await tester.pump();

    expect(methodCalls, hasLength(2));
    expect(methodCalls[0].method, 'openExternalUrl');
    expect(
      (methodCalls[0].arguments as Map<Object?, Object?>)['url'],
      'https://github.com/salimhabeshawi/Hams',
    );
    expect(methodCalls[1].method, 'openExternalUrl');
    expect(
      (methodCalls[1].arguments as Map<Object?, Object?>)['url'],
      'https://t.me/salimhabeshawi',
    );
  });
}
