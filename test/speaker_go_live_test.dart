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
  String? lastPin;
  List<String> lastTrusted = const <String>[];
  final calls = <String>[];
  bool muted = false;
  List<ListenerInfo> listeners = <ListenerInfo>[];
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
    listeners: listeners,
    muted: muted,
    elapsedSeconds: 65,
  );

  @override
  Future<void> setMuted(bool value) async {
    calls.add('muted:$value');
    muted = value;
    state = value ? 'paused' : 'live';
  }

  @override
  Future<void> setTrusted(String deviceId, bool trusted) async =>
      calls.add('trusted:$deviceId:$trusted');

  @override
  Future<void> removeListener(String deviceId, bool block) async =>
      calls.add('remove:$deviceId:$block');

  @override
  Future<void> respondToRequest(
    String deviceId,
    bool accept,
    bool alwaysAllow,
  ) async => calls.add('respond:$deviceId:$accept:$alwaysAllow');

  @override
  Future<void> setKeepScreenOn(bool enabled) async =>
      calls.add('screen:$enabled');

  @override
  Future<ChatState> chat() async =>
      ChatState(revision: 0, online: true, enabled: true, items: <ChatItem>[]);

  @override
  Future<void> setQuestionAlerts({
    required bool sound,
    required bool vibration,
  }) async => calls.add('alerts:$sound:$vibration');

  @override
  Future<void> setQuestionsStopped(String deviceId, bool stopped) async =>
      calls.add('stopped:$deviceId:$stopped');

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
    List<String> trustedDeviceIds = const <String>[],
    bool questionsEnabled = true,
  }) async {
    calls.add('questions:$questionsEnabled');
    lastPin = pin;
    lastTrusted = trustedDeviceIds;
    startSpeakerCalls++;
    if (onStartSpeaker != null) {
      await onStartSpeaker!();
    }
    state = 'live';
    reason = null;
  }

  @override
  Future<void> stopSession() async {
    calls.add('stop');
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

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<(_FakeEngine, AppPreferences)> _openLive(
  WidgetTester tester, {
  void Function(_FakeEngine engine)? configure,
}) async {
  tester.view.physicalSize = const Size(500, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = await _prefs();
  final engine = _FakeEngine()..state = 'live';
  configure?.call(engine);
  addTearDown(engine.close);
  await tester.pumpWidget(
    _wrap(SpeakerScreen(preferences: prefs, engine: engine)),
  );
  await tester.pumpAndSettle();
  return (engine, prefs);
}

void main() {
  testWidgets('push to talk closes the microphone until the button is held', (
    tester,
  ) async {
    final (engine, _) = await _openLive(tester);
    await _tapVisible(tester, find.text('Push to talk'));
    expect(engine.muted, isTrue);

    final hold = await tester.startGesture(
      tester.getCenter(find.text('Hold to talk')),
    );
    await tester.pump();
    expect(engine.muted, isFalse);
    // Drifting while holding must not cut the voice off.
    await hold.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(engine.muted, isFalse);
    await hold.up();
    await tester.pumpAndSettle();
    expect(engine.muted, isTrue);

    await _tapVisible(tester, find.text('Push to talk'));
    expect(engine.muted, isFalse);
  });

  testWidgets('leaving while holding to talk closes the microphone', (
    tester,
  ) async {
    final (engine, _) = await _openLive(tester);
    await _tapVisible(tester, find.text('Push to talk'));
    await tester.startGesture(tester.getCenter(find.text('Hold to talk')));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(engine.muted, isTrue);
  });

  testWidgets('mute button follows the engine, not a local copy', (
    tester,
  ) async {
    final (engine, _) = await _openLive(tester);
    expect(find.text('Mute'), findsOneWidget);
    await engine.setMuted(true); // As the notification button does.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Unmute'), findsOneWidget);
    await _tapVisible(tester, find.text('Unmute'));
    expect(engine.muted, isFalse);
    expect(find.text('01:05'), findsOneWidget);
  });

  testWidgets('ending a session needs confirmation', (tester) async {
    final (engine, _) = await _openLive(tester);
    await _tapVisible(tester, find.text('End session'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(engine.calls, isNot(contains('stop')));
    await _tapVisible(tester, find.text('End session'));
    await tester.tap(find.widgetWithText(FilledButton, 'End session'));
    await tester.pumpAndSettle();
    expect(engine.calls, contains('stop'));
  });

  testWidgets('listener menu blocks and always allows', (tester) async {
    final (engine, prefs) = await _openLive(
      tester,
      configure: (engine) => engine.listeners = [
        ListenerInfo(
          deviceId: 'l1',
          name: 'Kind River',
          state: 'waiting_headphones',
          headphones: false,
        ),
      ],
    );
    expect(find.text('Waiting for headphones'), findsOneWidget);
    await _tapVisible(tester, find.byTooltip('Listener options'));
    await tester.tap(find.text('Always allow'));
    await tester.pumpAndSettle();
    expect(prefs.trustedListeners.single.name, 'Kind River');
    expect(engine.calls, contains('trusted:l1:true'));

    await _tapVisible(tester, find.byTooltip('Listener options'));
    await tester.tap(find.text('Stop their questions'));
    await tester.pumpAndSettle();
    expect(engine.calls, contains('stopped:l1:true'));

    await _tapVisible(tester, find.byTooltip('Listener options'));
    await tester.tap(find.text('Block for this session'));
    await tester.pumpAndSettle();
    expect(prefs.trustedListeners, isEmpty);
    expect(engine.calls, contains('remove:l1:true'));
  });

  testWidgets('Go live needs a PIN of 4 to 6 digits once PIN is on', (
    tester,
  ) async {
    final prefs = await _prefs();
    await prefs.trustListener('friend', 'Calm Fern');
    final engine = _FakeEngine();
    addTearDown(engine.close);
    Future<PermissionStatus> granted() async => PermissionStatus.granted;
    await tester.pumpWidget(
      _wrap(
        SpeakerScreen(
          preferences: prefs,
          engine: engine,
          checkMicrophone: granted,
          requestMicrophone: granted,
          checkNotification: granted,
          requestNotification: granted,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Use a PIN'));
    await _tapVisible(tester, find.text('Go live'));
    expect(engine.startSpeakerCalls, 0);

    final pin = find.widgetWithText(TextField, '4–6 digit PIN');
    await tester.enterText(pin, '12a');
    await tester.pumpAndSettle();
    expect(find.text('Use 4 to 6 digits.'), findsOneWidget);
    await tester.enterText(pin, '1234');
    await tester.pumpAndSettle();
    await prefs.setQuestionSound(false);
    await _tapVisible(tester, find.text('Allow questions'));
    await _tapVisible(tester, find.text('Go live'));
    expect(engine.startSpeakerCalls, 1);
    expect(engine.lastPin, '1234');
    expect(engine.lastTrusted, ['friend']);
    expect(engine.calls, containsAll(['questions:false', 'alerts:false:true']));
  });

  testWidgets('screen stays on during a session only when chosen', (
    tester,
  ) async {
    final prefs = await _prefs();
    await prefs.setKeepScreenOn(true);
    final engine = _FakeEngine()..state = 'live';
    addTearDown(engine.close);
    await tester.pumpWidget(
      _wrap(SpeakerScreen(preferences: prefs, engine: engine)),
    );
    await tester.pumpAndSettle();
    expect(engine.calls, contains('screen:true'));
    await tester.pumpWidget(const SizedBox());
    expect(engine.calls.last, 'screen:false');
  });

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
