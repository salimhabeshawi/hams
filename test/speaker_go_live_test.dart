// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hams/core/l10n/app_localizations.dart';
import 'package:hams/core/persistence/app_preferences.dart';
import 'package:hams/features/speaker/speaker_screen.dart';
import 'package:hams/platform/engine.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEngine extends Engine {
  _FakeEngine({this.onStartSpeaker});

  final Future<void> Function()? onStartSpeaker;
  int startSpeakerCalls = 0;
  int openAppSettingsCalls = 0;
  String state = 'idle';
  String? reason;
  List<RequestInfo> pendingRequests = <RequestInfo>[];
  final _events = StreamController<Map<Object?, Object?>>.broadcast();

  @override
  Stream<Map<Object?, Object?>> get eventStream => _events.stream;

  @override
  Future<NetworkStatus> networkStatus() async =>
      NetworkStatus(wifiConnected: false, localNetworkReady: true);

  @override
  Future<EngineSnapshot> snapshot() async => EngineSnapshot(
    state: state,
    reason: reason,
    networkReady: true,
    listenerCount: 0,
    maxListeners: 50,
    pendingRequests: pendingRequests,
  );

  @override
  Future<void> setNoiseReduction(bool enabled) async {}

  @override
  Future<void> openAppSettings() async {
    openAppSettingsCalls++;
  }

  @override
  Future<void> openHotspotSettings() async {}

  @override
  Future<void> startSpeaker({
    required String deviceId,
    required String name,
    String? title,
    String? pin,
    required bool autoAccept,
  }) async {
    startSpeakerCalls++;
    if (onStartSpeaker != null) {
      await onStartSpeaker!();
    }
    state = 'live';
    reason = null;
  }

  @override
  Future<void> stopSession() async {
    state = 'idle';
    reason = null;
  }

  Future<void> close() => _events.close();
}

Future<AppPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'deviceId': 'test-device-id',
    'deviceName': 'Gentle Mango',
    'onboardingDone': true,
  });
  return AppPreferences.load();
}

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  testWidgets('shows approval requests in the compact speaker layout', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await _prefs();
    final engine = _FakeEngine()
      ..state = 'live'
      ..pendingRequests = <RequestInfo>[
        RequestInfo(deviceId: 'listener-id', name: 'Kind River'),
      ];
    addTearDown(engine.close);

    await tester.pumpWidget(
      _wrap(SpeakerScreen(preferences: prefs, engine: engine)),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(find.text('Requests'), findsOneWidget);
    expect(find.text('Kind River'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Go live with microphone permission denied shows error and never starts service',
    (WidgetTester tester) async {
      final prefs = await _prefs();
      final engine = _FakeEngine();
      addTearDown(engine.close);

      await tester.pumpWidget(
        _wrap(
          SpeakerScreen(
            preferences: prefs,
            engine: engine,
            checkMicrophone: () async => PermissionStatus.denied,
            requestMicrophone: () async => PermissionStatus.denied,
            checkNotification: () async => PermissionStatus.granted,
            requestNotification: () async => PermissionStatus.granted,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go live'));
      await tester.pumpAndSettle();

      // Rationale dialog appears; tap Allow -> request returns denied.
      expect(find.text('Allow the microphone'), findsOneWidget);
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();

      expect(engine.startSpeakerCalls, 0);
      expect(find.text('Session unavailable'), findsOneWidget);
      expect(find.text('Open app settings'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Go live with notification permission denied still starts session and informs user',
    (WidgetTester tester) async {
      final prefs = await _prefs();
      final engine = _FakeEngine();
      addTearDown(engine.close);

      await tester.pumpWidget(
        _wrap(
          SpeakerScreen(
            preferences: prefs,
            engine: engine,
            checkMicrophone: () async => PermissionStatus.granted,
            requestMicrophone: () async => PermissionStatus.granted,
            checkNotification: () async => PermissionStatus.denied,
            requestNotification: () async => PermissionStatus.denied,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go live'));
      await tester.pumpAndSettle();

      expect(find.text('Allow notifications'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(engine.startSpeakerCalls, 1);
      expect(find.text('Live session'), findsOneWidget);
      expect(
        find.text(
          'Notifications are off. Your session still runs, though background controls will not appear.',
        ),
        findsOneWidget,
      );
      expect(find.text('Open app settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Go live tapped 5 times in a row creates one session without crashing',
    (WidgetTester tester) async {
      final prefs = await _prefs();
      final completer = Completer<void>();
      final engine = _FakeEngine(onStartSpeaker: () => completer.future);
      addTearDown(engine.close);

      await tester.pumpWidget(
        _wrap(
          SpeakerScreen(
            preferences: prefs,
            engine: engine,
            checkMicrophone: () async => PermissionStatus.granted,
            requestMicrophone: () async => PermissionStatus.granted,
            checkNotification: () async => PermissionStatus.granted,
            requestNotification: () async => PermissionStatus.granted,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Go live 5 times rapidly.
      for (var i = 0; i < 5; i++) {
        final goLive = find.byWidgetPredicate(
          (w) => w is Text && (w.data == 'Go live' || w.data == 'Starting…'),
        );
        await tester.tap(goLive, warnIfMissed: false);
        await tester.pump();
      }

      expect(engine.startSpeakerCalls, 1);
      completer.complete();
      await tester.pumpAndSettle();

      expect(engine.startSpeakerCalls, 1);
      expect(find.text('Live session'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('service start failure shows specific message and Retry button', (
    WidgetTester tester,
  ) async {
    final prefs = await _prefs();
    final engine = _FakeEngine(
      onStartSpeaker: () async {
        throw PlatformException(
          code: 'service_failed',
          message: 'ForegroundServiceStartNotAllowedException',
        );
      },
    );
    addTearDown(engine.close);

    await tester.pumpWidget(
      _wrap(
        SpeakerScreen(
          preferences: prefs,
          engine: engine,
          checkMicrophone: () async => PermissionStatus.granted,
          requestMicrophone: () async => PermissionStatus.granted,
          checkNotification: () async => PermissionStatus.granted,
          requestNotification: () async => PermissionStatus.granted,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Go live'));
    await tester.pumpAndSettle();

    expect(find.text('Session unavailable'), findsOneWidget);
    expect(
      find.text(
        'The background session service could not start. Retry while Hams is on screen.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
