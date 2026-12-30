// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/services.dart';

import 'engine.g.dart';

export 'engine.g.dart'
    show
        ChatAnswer,
        ChatItem,
        ChatState,
        EngineSnapshot,
        ListenerInfo,
        NetworkStatus,
        RequestInfo,
        SpeakerAnnouncement;

class Engine {
  Engine({EngineApi? api}) : _api = api ?? EngineApi();

  final EngineApi _api;
  static const EventChannel events = EventChannel('hams/events');
  Stream<Map<Object?, Object?>> get eventStream => events
      .receiveBroadcastStream()
      .where((value) => value is Map)
      .cast<Map<Object?, Object?>>()
      .map((value) => value.cast<Object?, Object?>());

  Future<String> ping() async {
    final PingReply reply = await _api.ping(PingRequest(value: 'hello'));
    return reply.value ?? '';
  }

  Future<String> version() => _api.version();

  Future<NetworkStatus> networkStatus() => _api.networkStatus();

  Future<EngineSnapshot> snapshot() => _api.snapshot();

  Future<void> openHotspotSettings() =>
      const MethodChannel('hams/settings')
          .invokeMethod<void>('openHotspotSettings');

  Future<void> openWifiSettings() =>
      const MethodChannel('hams/settings')
          .invokeMethod<void>('openWifiSettings');

  Future<void> openAppSettings() =>
      const MethodChannel('hams/settings')
          .invokeMethod<void>('openAppSettings');

  Future<void> openExternalUrl(String url) =>
      const MethodChannel('hams/settings')
          .invokeMethod<void>('openExternalUrl', <String, Object>{'url': url});

  Future<void> startSpeaker({
    required String deviceId,
    required String name,
    String? title,
    String? pin,
    required bool autoAccept,
    List<String> trustedDeviceIds = const <String>[],
    bool questionsEnabled = true,
  }) => _api.startSpeaker(
    deviceId,
    name,
    title,
    pin,
    autoAccept,
    trustedDeviceIds,
    questionsEnabled,
  );

  Future<void> stopSession() => _api.stopSession();
  Future<void> discover() => _api.discover();
  Future<List<SpeakerAnnouncement>> speakers() => _api.speakers();

  Future<void> connect({
    required String address,
    required int port,
    String? pin,
    required String deviceId,
    required String name,
  }) => _api.connect(address, port, pin, deviceId, name);

  Future<void> cancelConnection() => _api.cancelConnection();
  Future<void> respondToRequest(
    String deviceId,
    bool accept,
    bool alwaysAllow,
  ) => _api.respondToRequest(deviceId, accept, alwaysAllow);
  Future<void> removeListener(String deviceId, bool block) =>
      _api.removeListener(deviceId, block);
  Future<void> setTrusted(String deviceId, bool trusted) =>
      _api.setTrusted(deviceId, trusted);

  /// Takes the audio output back after another app claimed it.
  Future<void> resumeAudio() => _api.resumeAudio();
  Future<void> setMuted(bool muted) => _api.setMuted(muted);
  Future<void> setBoost(double boost) => _api.setBoost(boost);

  Future<ChatState> chat() => _api.chat();

  /// While the list is on screen, new questions do not notify.
  Future<void> setChatOpen(bool open) => _api.setChatOpen(open);
  Future<void> setQuestionAlerts({
    required bool sound,
    required bool vibration,
  }) => _api.setQuestionAlerts(sound, vibration);
  Future<void> setQuestionsEnabled(bool enabled) =>
      _api.setQuestionsEnabled(enabled);
  Future<void> setQuestionsStopped(String deviceId, bool stopped) =>
      _api.setQuestionsStopped(deviceId, stopped);

  /// The calls below return a problem code, or null when they worked.
  Future<String?> askQuestion(String text) => _api.askQuestion(text);
  Future<String?> withdrawQuestion(String id) => _api.withdrawQuestion(id);
  Future<String?> answerPoll(String id, {String? text, int? choice}) =>
      _api.answerPoll(id, text, choice);
  Future<String?> replyToQuestion(String id, String text) =>
      _api.replyToQuestion(id, text);
  Future<String?> messageEveryone(String text) => _api.messageEveryone(text);
  Future<String?> askEveryone(String text, List<String> choices) =>
      _api.askEveryone(text, choices);

  Future<void> markAnswered(String id) => _api.markAnswered(id);
  Future<void> shareItem(String id, {String? answerId, required bool shared}) =>
      _api.shareItem(id, answerId, shared);
  Future<void> closePoll(String id) => _api.closePoll(id);

  /// True once after a question notification was tapped during a session.
  Future<String?> takeOpenQuestions() =>
      const MethodChannel('hams/settings')
          .invokeMethod<String>('takeOpenQuestions');

  Future<List<String>> logs() => _api.logs();
  Future<void> clearLogs() => _api.clearLogs();

  Future<void> setNoiseReduction(bool enabled) =>
      const MethodChannel('hams/settings').invokeMethod<void>(
        'setNoiseReduction',
        <String, Object>{'enabled': enabled},
      );

  Future<Map<Object?, Object?>?> diagnosticsReport() async {
    final result = await const MethodChannel('hams/diagnostics')
        .invokeMethod<Object?>('report');
    return result is Map ? result.cast<Object?, Object?>() : null;
  }

  Future<void> setKeepScreenOn(bool enabled) => const MethodChannel(
    'hams/settings',
  ).invokeMethod<void>('setKeepScreenOn', <String, Object>{'enabled': enabled});
}
