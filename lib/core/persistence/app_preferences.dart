// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../theme/app_theme.dart';
import '../identity/name_generator.dart';

/// A listener the speaker chose to always allow.
class TrustedListener {
  const TrustedListener({required this.deviceId, required this.name});
  final String deviceId;
  final String name;
}

class AppPreferences {
  AppPreferences(this._prefs);
  final SharedPreferences _prefs;
  static Future<AppPreferences> load() async =>
      AppPreferences(await SharedPreferences.getInstance());
  String get deviceId => _prefs.getString('deviceId') ?? _newDeviceId();
  String _newDeviceId() {
    final id = const Uuid().v4();
    _prefs.setString('deviceId', id);
    return id;
  }

  String get deviceName => _prefs.getString('deviceName') ?? _newName();
  String _newName() {
    final name = NameGenerator().generate();
    _prefs.setString('deviceName', name);
    return name;
  }

  Future<void> setDeviceName(String name) async =>
      _prefs.setString('deviceName', NameValidator.normalize(name));
  ThemeSeed get themeSeed => ThemeSeed.values.firstWhere(
    (s) => s.name == _prefs.getString('themeSeed'),
    orElse: () => ThemeSeed.blueberry,
  );
  Future<void> setThemeSeed(ThemeSeed value) async =>
      _prefs.setString('themeSeed', value.name);
  AppThemeMode get themeMode => AppThemeMode.values.firstWhere(
    (m) => m.name == _prefs.getString('themeMode'),
    orElse: () => AppThemeMode.system,
  );
  Future<void> setThemeMode(AppThemeMode value) async =>
      _prefs.setString('themeMode', value.name);
  bool get amoled => _prefs.getBool('amoled') ?? false;
  Future<void> setAmoled(bool value) async => _prefs.setBool('amoled', value);
  bool get haptics => _prefs.getBool('haptics') ?? true;
  Future<void> setHaptics(bool value) async => _prefs.setBool('haptics', value);
  bool get keepScreenOn => _prefs.getBool('keepScreenOn') ?? false;
  Future<void> setKeepScreenOn(bool value) async =>
      _prefs.setBool('keepScreenOn', value);
  bool get noiseReduction => _prefs.getBool('noiseReduction') ?? false;
  Future<void> setNoiseReduction(bool value) async =>
      _prefs.setBool('noiseReduction', value);
  bool get questionSound => _prefs.getBool('questionSound') ?? true;
  Future<void> setQuestionSound(bool value) async =>
      _prefs.setBool('questionSound', value);
  bool get questionVibration => _prefs.getBool('questionVibration') ?? true;
  Future<void> setQuestionVibration(bool value) async =>
      _prefs.setBool('questionVibration', value);

  /// The listener was already asked whether replies may notify.
  bool get replyNotificationsAsked =>
      _prefs.getBool('replyNotificationsAsked') ?? false;
  Future<void> setReplyNotificationsAsked() async =>
      _prefs.setBool('replyNotificationsAsked', true);
  double get boost => (_prefs.getDouble('boost') ?? 2).clamp(1, 4).toDouble();
  Future<void> setBoost(double value) async => _prefs.setDouble('boost', value);

  List<TrustedListener> get trustedListeners {
    final result = <TrustedListener>[];
    for (final entry
        in _prefs.getStringList('trustedListeners') ?? <String>[]) {
      try {
        final value = jsonDecode(entry);
        if (value case {
          'deviceId': final String deviceId,
          'name': final String name,
        }) {
          result.add(TrustedListener(deviceId: deviceId, name: name));
        }
      } on FormatException {
        continue;
      }
    }
    return result;
  }

  Future<void> trustListener(String deviceId, String name) => _saveTrusted([
    ...trustedListeners.where((item) => item.deviceId != deviceId),
    TrustedListener(deviceId: deviceId, name: name),
  ]);

  Future<void> untrustListener(String deviceId) => _saveTrusted(
    trustedListeners.where((item) => item.deviceId != deviceId).toList(),
  );

  Future<void> _saveTrusted(List<TrustedListener> values) =>
      _prefs.setStringList('trustedListeners', [
        for (final item in values)
          jsonEncode(<String, String>{
            'deviceId': item.deviceId,
            'name': item.name,
          }),
      ]);

  bool get onboardingDone => _prefs.getBool('onboardingDone') ?? false;
  Future<void> setOnboardingDone() async =>
      _prefs.setBool('onboardingDone', true);
}
