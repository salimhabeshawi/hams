// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/engine.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/org/hams/app/EngineApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'org.hams.app'),
  ),
)
class PingRequest {
  String? value;
}

class PingReply {
  String? value;
  String? version;
}

class RequestInfo {
  String? deviceId;
  String? name;
  int? receivedAtMs;
}

class ListenerInfo {
  String? deviceId;
  String? name;
  String? state;
  bool? headphones;
  bool? questionsStopped;
}

class EngineSnapshot {
  String? state;
  String? sessionId;
  String? title;
  String? speakerName;
  int? listenerCount;
  int? maxListeners;
  bool? networkReady;
  bool? headphonesConnected;
  double? level;
  String? reason;
  bool? muted;
  int? elapsedSeconds;
  List<RequestInfo>? pendingRequests;
  List<ListenerInfo>? listeners;
  int? chatRevision;
  int? chatUnread;
}

/// An answer to a question the speaker asked everyone.
class ChatAnswer {
  String? id;
  String? name;
  String? deviceId;
  String? text;
  int? choice;
  bool? shared;
}

/// One question, message or question to everyone. Fields that a role may not
/// see are null.
class ChatItem {
  String? id;
  String? kind;
  String? text;
  String? name;
  String? deviceId;
  String? state;
  String? reply;
  bool? shared;
  bool? mine;
  bool? stopped;
  String? problem;
  List<String>? choices;
  List<int>? totals;
  List<ChatAnswer>? answers;
  bool? done;
  String? myText;
  int? myChoice;
  String? sharedAnswer;
}

class ChatState {
  int? revision;
  bool? online;
  bool? enabled;
  bool? canAsk;
  List<ChatItem>? items;
}

class NetworkStatus {
  bool? wifiConnected;
  bool? localNetworkReady;
}

class SpeakerAnnouncement {
  String? sessionId;
  String? deviceId;
  String? name;
  String? title;
  bool? pinRequired;
  int? listeners;
  int? maxListeners;
  int? tcpPort;
  int? udpPort;
  String? state;
  String? address;
}

@HostApi()
abstract class EngineApi {
  PingReply ping(PingRequest request);
  String version();
  NetworkStatus networkStatus();
  EngineSnapshot snapshot();
  void startSpeaker(String deviceId, String name, String? title, String? pin, bool autoAccept, List<String> trustedDeviceIds, bool questionsEnabled);
  void stopSession();
  void discover();
  List<SpeakerAnnouncement> speakers();
  void connect(String address, int port, String? pin, String deviceId, String name);
  void cancelConnection();
  void respondToRequest(String deviceId, bool accept, bool alwaysAllow);
  void removeListener(String deviceId, bool block);
  void setTrusted(String deviceId, bool trusted);
  void resumeAudio();
  void setMuted(bool muted);
  void setBoost(double boost);
  ChatState chat();
  void setChatOpen(bool open);
  void setQuestionAlerts(bool sound, bool vibration);
  void setQuestionsEnabled(bool enabled);
  void setQuestionsStopped(String deviceId, bool stopped);
  // These return a problem code, or null when it worked.
  String? askQuestion(String text);
  String? withdrawQuestion(String id);
  String? answerPoll(String id, String? text, int? choice);
  String? replyToQuestion(String id, String text);
  String? messageEveryone(String text);
  String? askEveryone(String text, List<String> choices);
  void markAnswered(String id);
  void shareItem(String id, String? answerId, bool shared);
  void closePoll(String id);
  List<String> logs();
  void clearLogs();
}
