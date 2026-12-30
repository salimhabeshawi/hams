// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hams/app/app.dart';
import 'package:hams/core/l10n/l10n.dart';
import 'package:hams/core/persistence/app_preferences.dart';
import 'package:hams/features/listener/listener_screen.dart';
import 'package:hams/features/questions/questions_controller.dart';
import 'package:hams/features/speaker/speaker_screen.dart';
import 'package:hams/platform/engine.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEngine extends Engine {
  _FakeEngine(this.state);
  String state;
  int revision = 0;
  int unread = 0;
  String? problem;
  final calls = <String>[];
  ChatState chatState = ChatState(
    online: true,
    enabled: true,
    canAsk: true,
    items: <ChatItem>[],
  );

  void show(List<ChatItem> items) {
    chatState.items = items;
    revision++;
  }

  String? _call(String value) {
    calls.add(value);
    return problem;
  }

  @override
  Stream<Map<Object?, Object?>> get eventStream => const Stream.empty();
  @override
  Future<NetworkStatus> networkStatus() async =>
      NetworkStatus(wifiConnected: true, localNetworkReady: true);
  @override
  Future<EngineSnapshot> snapshot() async => EngineSnapshot(
    state: state,
    headphonesConnected: true,
    chatRevision: revision,
    chatUnread: unread,
  );
  @override
  Future<ChatState> chat() async => ChatState(
    revision: revision,
    online: chatState.online,
    enabled: chatState.enabled,
    canAsk: chatState.canAsk,
    items: chatState.items,
  );
  @override
  Future<void> discover() async {}
  @override
  Future<List<SpeakerAnnouncement>> speakers() async => [];
  @override
  Future<void> setKeepScreenOn(bool enabled) async {}
  @override
  Future<void> setChatOpen(bool open) async => calls.add('open:$open');
  @override
  Future<void> setQuestionsEnabled(bool enabled) async =>
      calls.add('enabled:$enabled');
  @override
  Future<void> setQuestionsStopped(String deviceId, bool stopped) async =>
      calls.add('stopped:$deviceId:$stopped');
  @override
  Future<void> setTrusted(String deviceId, bool trusted) async =>
      calls.add('trusted:$deviceId:$trusted');
  @override
  Future<void> removeListener(String deviceId, bool block) async =>
      calls.add('remove:$deviceId:$block');
  @override
  Future<String?> askQuestion(String text) async => _call('ask:$text');
  @override
  Future<String?> withdrawQuestion(String id) async => _call('withdraw:$id');
  @override
  Future<String?> answerPoll(String id, {String? text, int? choice}) async =>
      _call('answer:$id:$text:$choice');
  @override
  Future<String?> replyToQuestion(String id, String text) async =>
      _call('reply:$id:$text');
  @override
  Future<String?> messageEveryone(String text) async => _call('message:$text');
  @override
  Future<String?> askEveryone(String text, List<String> choices) async =>
      _call('everyone:$text:${choices.join('|')}');
  @override
  Future<void> markAnswered(String id) async => calls.add('answered:$id');
  @override
  Future<void> shareItem(
    String id, {
    String? answerId,
    required bool shared,
  }) async => calls.add('share:$id:$answerId:$shared');
  @override
  Future<void> closePoll(String id) async => calls.add('close:$id');
}

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

Future<AppPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'deviceId': 'me',
    'deviceName': 'Gentle Mango',
    'onboardingDone': true,
  });
  return AppPreferences.load();
}

Future<void> _open(
  WidgetTester tester,
  _FakeEngine engine, {
  required bool speaker,
  Size size = const Size(500, 1600),
  Future<PermissionStatus> Function()? request,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = await _prefs();
  await tester.pumpWidget(
    _wrap(
      speaker
          ? SpeakerScreen(preferences: prefs, engine: engine)
          : ListenerScreen(
              preferences: prefs,
              engine: engine,
              checkNotification: () async => PermissionStatus.denied,
              requestNotification: request,
            ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byType(FloatingActionButton));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

ChatItem _question({String state = 'open', String? reply}) => ChatItem(
  id: 'q1',
  kind: 'question',
  text: 'Why?',
  name: 'Kind River',
  deviceId: 'd1',
  state: state,
  reply: reply,
);

void main() {
  tearDown(() => QuestionsController.openRequested = false);

  testWidgets('speaker sees the name and count, and replies', (tester) async {
    final engine = _FakeEngine('live')
      ..unread = 3
      ..show([_question()]);
    await _open(tester, engine, speaker: true);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Kind River'), findsOneWidget);
    expect(engine.calls, contains('open:true'));

    await _tap(tester, find.widgetWithText(FilledButton, 'Reply'));
    final send = find.widgetWithText(FilledButton, 'Send');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'Because');
    await tester.pump();
    // A failed reply keeps the dialog and what was typed.
    engine.problem = 'gone';
    await _tap(tester, send);
    expect(find.text('This question is no longer open.'), findsOneWidget);
    expect(find.text('Because'), findsOneWidget);
    engine.problem = null;
    await _tap(tester, send);
    expect(engine.calls.last, 'reply:q1:Because');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('speaker marks, shares, stops and blocks', (tester) async {
    final engine = _FakeEngine('live')..show([_question()]);
    await _open(tester, engine, speaker: true);
    expect(find.text('Share with everyone, without the name'), findsNothing);
    await _tap(tester, find.text('Mark as answered'));
    expect(engine.calls, contains('answered:q1'));

    await _tap(tester, find.byTooltip('Listener options'));
    await _tap(tester, find.text('Stop their questions'));
    expect(engine.calls, contains('stopped:d1:true'));
    await _tap(tester, find.byTooltip('Listener options'));
    await _tap(tester, find.text('Block for this session'));
    expect(engine.calls, contains('remove:d1:true'));

    engine.show([_question(state: 'answered', reply: 'Because')]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Share with everyone, without the name'));
    expect(engine.calls, contains('share:q1:null:true'));
    await _tap(tester, find.text('Allow questions').last);
    expect(engine.calls, contains('enabled:false'));
  });

  testWidgets('speaker asks everyone with choices', (tester) async {
    final engine = _FakeEngine('live');
    await _open(tester, engine, speaker: true);
    await _tap(tester, find.text('Ask everyone'));
    await tester.enterText(find.byType(TextField).last, 'Ready?');
    await _tap(tester, find.text('Choices'));
    final send = find.widgetWithText(FilledButton, 'Send');
    Finder choice(int n) => find.widgetWithText(TextField, 'Choice $n');
    await tester.enterText(choice(1), 'Yes');
    await tester.enterText(choice(2), 'Yes');
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(choice(2), 'No');
    await _tap(tester, find.text('Add a choice'));
    await _tap(tester, find.byTooltip('Remove this choice').last);
    await _tap(tester, send);
    expect(engine.calls, contains('everyone:Ready?:Yes|No'));
  });

  testWidgets('speaker sees answers and shares one', (tester) async {
    final engine = _FakeEngine('live')
      ..show([
        ChatItem(
          id: 'p1',
          kind: 'poll',
          text: 'What next?',
          state: 'open',
          choices: [],
          totals: [],
          answers: [ChatAnswer(id: 'a1', name: 'Calm Fern', text: 'A break')],
        ),
      ]);
    await _open(tester, engine, speaker: true);
    expect(find.text('1 answer'), findsOneWidget);
    expect(find.text('Calm Fern'), findsOneWidget);
    await _tap(tester, find.widgetWithText(FilterChip, 'Share'));
    expect(engine.calls, contains('share:p1:a1:true'));
    await _tap(tester, find.text('Stop accepting answers'));
    expect(engine.calls, contains('close:p1'));
  });

  testWidgets('listener asks, and is offered notifications once', (
    tester,
  ) async {
    var requests = 0;
    final engine = _FakeEngine('waiting_headphones');
    await _open(
      tester,
      engine,
      speaker: false,
      request: () async {
        requests++;
        return PermissionStatus.granted;
      },
    );
    engine.problem = 'too_fast';
    await tester.enterText(find.byType(TextField), 'Why?');
    await tester.pump();
    await _tap(tester, find.byTooltip('Send'));
    expect(find.text('Wait 15 seconds between questions.'), findsOneWidget);
    expect(find.text('Why?'), findsOneWidget);
    engine.problem = null;
    await _tap(tester, find.byTooltip('Send'));
    expect(engine.calls.last, 'ask:Why?');
    await _tap(tester, find.text('Allow'));
    expect(requests, 1);
    await tester.enterText(find.byType(TextField), 'Again?');
    await tester.pump();
    await _tap(tester, find.byTooltip('Send'));
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('listener withdraws, dismisses and sees shared answers', (
    tester,
  ) async {
    final engine = _FakeEngine('connected')
      ..show([
        ChatItem(
          id: 's1',
          kind: 'question',
          text: 'Shared one',
          state: 'answered',
          reply: 'For all',
          shared: true,
        ),
        ChatItem(
          id: 'q1',
          kind: 'question',
          text: 'Mine',
          state: 'open',
          mine: true,
        ),
        ChatItem(
          id: 'q2',
          kind: 'question',
          text: 'Refused',
          state: 'failed',
          problem: 'off',
          mine: true,
        ),
      ]);
    await _open(tester, engine, speaker: false);
    expect(find.text('Shared by the speaker'), findsOneWidget);
    expect(find.text('For all'), findsOneWidget);
    await _tap(tester, find.text('Withdraw'));
    expect(engine.calls, contains('withdraw:q1'));
    expect(find.text('The speaker has turned questions off.'), findsOneWidget);
    await _tap(tester, find.text('Dismiss'));
    expect(engine.calls, contains('withdraw:q2'));
  });

  testWidgets('listener answers a question with choices', (tester) async {
    final poll = ChatItem(
      id: 'p1',
      kind: 'poll',
      text: 'Ready?',
      state: 'open',
      choices: ['Yes', 'No'],
    );
    final engine = _FakeEngine('connected')..show([poll]);
    await _open(tester, engine, speaker: false);
    final send = find.widgetWithText(FilledButton, 'Send answer');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await _tap(tester, find.text('No'));
    await _tap(tester, send);
    expect(engine.calls, contains('answer:p1:null:1'));
    poll
      ..done = true
      ..myChoice = 1
      ..totals = [2, 5];
    engine.show([poll]);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('You answered: No'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('listener is told why asking is not possible', (tester) async {
    final engine = _FakeEngine('connected')
      ..chatState = ChatState(online: false, items: []);
    await _open(tester, engine, speaker: false);
    Future<void> shows(String text) async {
      engine.revision++;
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    }

    await shows(
      'Questions are not available. '
      'The speaker may need a newer version of Hams.',
    );
    engine.chatState = ChatState(online: true, enabled: false, items: []);
    await shows('The speaker has turned questions off.');
    engine.chatState = ChatState(
      online: true,
      enabled: true,
      canAsk: false,
      items: [],
    );
    await shows('You can’t send questions in this session.');
  });

  testWidgets('the sheet and its dialog close when the session ends', (
    tester,
  ) async {
    final engine = _FakeEngine('live');
    await _open(tester, engine, speaker: true);
    await _tap(tester, find.text('Message everyone'));
    engine.state = 'idle';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Go live'), findsOneWidget);
    expect(engine.calls.last, 'open:false');
  });

  testWidgets('a tapped notification opens the sheet', (tester) async {
    QuestionsController.openRequested = true;
    final engine = _FakeEngine('live')..show([_question()]);
    await tester.pumpWidget(
      _wrap(SpeakerScreen(preferences: await _prefs(), engine: engine)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kind River'), findsOneWidget);
    expect(QuestionsController.openRequested, isFalse);
  });

  testWidgets('a tapped notification leads to the right role', (tester) async {
    const channel = MethodChannel('hams/settings');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'takeOpenQuestions' ? 'speaker' : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.pumpWidget(HamsApp(preferences: await _prefs()));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(SpeakerScreen), findsOneWidget);
  });

  testWidgets('sheets fit a small phone with the keyboard open', (
    tester,
  ) async {
    for (final speaker in [true, false]) {
      final engine = _FakeEngine(speaker ? 'live' : 'connected')
        ..show([_question(state: 'answered', reply: 'Because ' * 40)]);
      await _open(tester, engine, speaker: speaker, size: const Size(360, 568));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
