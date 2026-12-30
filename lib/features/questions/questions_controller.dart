// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';

import '../../platform/engine.dart';

/// Limits shown while typing. The engine enforces the same ones.
abstract final class ChatLimits {
  static const question = 300;
  static const reply = 500;
  static const choice = 80;
  static const minChoices = 2;
  static const maxChoices = 6;

  /// Counted in code points, as the engine does.
  static int count(String text) => text.trim().runes.length;
  static bool fits(String text, int max) =>
      count(text) > 0 && count(text) <= max;
}

/// The text of a chosen answer, or null when there is none.
String? choiceText(List<String> choices, int? index) =>
    index == null || index < 0 || index >= choices.length
    ? null
    : choices[index];

/// Holds the questions of the current session for the screen and its sheet.
class QuestionsController extends ChangeNotifier {
  QuestionsController(this.engine);

  /// Set when a tapped notification asks for the list; the screen consumes it.
  static bool openRequested = false;

  final Engine engine;
  ChatState? _state;
  int _unread = 0;
  bool _reconnecting = false;
  bool _active = false;
  bool _disposed = false;

  /// Null while there is no session, so an open sheet knows when to close.
  ChatState? get state => _state;
  int get unread => _unread;
  bool get reconnecting => _reconnecting;

  Future<void> update(EngineSnapshot snapshot, {required bool active}) async {
    final reconnecting = snapshot.state == 'reconnecting';
    final unread = active ? snapshot.chatUnread ?? 0 : 0;
    final changed =
        active != _active || unread != _unread || reconnecting != _reconnecting;
    _active = active;
    _unread = unread;
    _reconnecting = reconnecting;
    if (!active) {
      _state = null;
    } else if (_state == null || _state?.revision != snapshot.chatRevision) {
      await refresh();
      return;
    }
    if (changed && !_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final next = await engine.chat();
      if (_active) _state = next;
    } on Object catch (error) {
      debugPrint('Hams questions refresh failed: $error');
    }
    if (!_disposed) notifyListeners();
  }

  /// Runs one engine call. Returns a problem code, or null when it worked.
  Future<String?> run(Future<String?> Function(Engine engine) action) async {
    String? problem;
    try {
      problem = await action(engine);
    } on Object catch (error) {
      debugPrint('Hams questions action failed: $error');
      problem = 'unavailable';
    }
    await refresh();
    return problem;
  }

  Future<void> setOpen(bool open) async {
    try {
      await engine.setChatOpen(open);
    } on Object catch (error) {
      debugPrint('Hams questions visibility failed: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
