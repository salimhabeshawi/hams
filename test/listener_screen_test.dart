// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hams/core/l10n/l10n.dart';
import 'package:hams/core/persistence/app_preferences.dart';
import 'package:hams/features/diagnostics/diagnostics_screen.dart';
import 'package:hams/features/listener/listener_screen.dart';
import 'package:hams/platform/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEngine extends Engine {
  _FakeEngine(this.state);
  String state;
  Map<Object?, Object?> report = <Object?, Object?>{};
  bool resumed = false;
  final boosts = <double>[];

  @override
  Stream<Map<Object?, Object?>> get eventStream => const Stream.empty();
  @override
  Future<NetworkStatus> networkStatus() async =>
      NetworkStatus(wifiConnected: true, localNetworkReady: true);
  @override
  Future<EngineSnapshot> snapshot() async => EngineSnapshot(
    state: state,
    speakerName: 'Gentle Mango',
    headphonesConnected: true,
  );
  @override
  Future<ChatState> chat() async => ChatState(items: <ChatItem>[]);
  @override
  Future<void> discover() async {}
  @override
  Future<List<SpeakerAnnouncement>> speakers() async => [];
  @override
  Future<void> setBoost(double boost) async => boosts.add(boost);
  @override
  Future<void> resumeAudio() async {
    resumed = true;
    state = 'connected';
  }

  @override
  Future<List<String>> logs() async => [];
  @override
  Future<Map<Object?, Object?>?> diagnosticsReport() async => report;
}

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

Future<AppPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{'deviceId': 'me'});
  return AppPreferences.load();
}

void _tallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(500, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('boost is saved and the loud warning appears only once', (
    tester,
  ) async {
    _tallScreen(tester);
    final prefs = await _prefs();
    final engine = _FakeEngine('connected');
    await tester.pumpWidget(
      _wrap(ListenerScreen(preferences: prefs, engine: engine)),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('Protect your hearing'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Protect your hearing'), findsNothing);
    expect(engine.boosts.last, 4);
    expect((await AppPreferences.load()).boost, 4);
  });

  testWidgets('interrupted audio can be resumed by hand', (tester) async {
    _tallScreen(tester);
    final engine = _FakeEngine('interrupted');
    await tester.pumpWidget(
      _wrap(ListenerScreen(preferences: await _prefs(), engine: engine)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume now'));
    await tester.pumpAndSettle();
    expect(engine.resumed, isTrue);
    expect(find.text('Disconnect'), findsOneWidget);
  });

  testWidgets('diagnostics shows measurements or a dash, never defaults', (
    tester,
  ) async {
    _tallScreen(tester);
    final engine = _FakeEngine('connected');
    final prefs = await _prefs();
    await tester.pumpWidget(
      _wrap(DiagnosticsScreen(preferences: prefs, engine: engine)),
    );
    await tester.pumpAndSettle();
    expect(find.text('—'), findsNWidgets(4));
    engine.report = {
      'packetLossPercent': 1.25,
      'jitterMs': 6.4,
      'bufferDepthMs': 60,
      'estimatedLatencyMs': 85,
    };
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('85 ms'), findsOneWidget);
    expect(find.text('6 ms'), findsOneWidget);
    expect(find.text('—'), findsNothing);
  });
}
