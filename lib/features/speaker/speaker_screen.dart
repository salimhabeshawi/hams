// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/feedback/haptics_service.dart';
import '../../core/persistence/app_preferences.dart';
import '../../core/ui/expressive_widgets.dart';
import '../../core/utils/adaptive.dart';
import '../../platform/engine.dart';
import '../questions/questions_controller.dart';
import '../questions/questions_sheet.dart';

enum _ListenerAction { alwaysAllow, toggleQuestions, remove, block }

typedef PermissionReader = Future<PermissionStatus> Function();

class SpeakerScreen extends StatefulWidget {
  const SpeakerScreen({
    required this.preferences,
    this.engine,
    this.checkMicrophone,
    this.requestMicrophone,
    this.checkNotification,
    this.requestNotification,
    super.key,
  });

  final AppPreferences preferences;
  final Engine? engine;
  final PermissionReader? checkMicrophone;
  final PermissionReader? requestMicrophone;
  final PermissionReader? checkNotification;
  final PermissionReader? requestNotification;

  @override
  State<SpeakerScreen> createState() => _SpeakerScreenState();
}

class _SpeakerScreenState extends State<SpeakerScreen>
    with WidgetsBindingObserver {
  late final Engine _engine = widget.engine ?? Engine();
  final _title = TextEditingController();
  final _pin = TextEditingController();
  Timer? _timer;
  StreamSubscription<Map<Object?, Object?>>? _events;
  EngineSnapshot? _snapshot;
  double _audioLevel = 0;
  bool? _networkReady;
  bool _autoAccept = false;
  bool _questionsEnabled = true;
  bool _questionsOpen = false;
  late final _questions = QuestionsController(_engine);
  bool _pinEnabled = false;
  bool _pushToTalk = false;
  bool _pttPressed = false;
  bool _starting = false;
  bool _pendingGoLive = false;
  bool _networkDialogOpen = false;
  bool _notificationDenied = false;
  String? _localFailureReason;

  late final _haptics = HapticsService(enabled: widget.preferences.haptics);
  Set<String> _knownRequests = <String>{};
  bool _screenKeptOn = false;

  bool get _live => _snapshot?.state == 'live' || _snapshot?.state == 'paused';
  bool get _muted => _snapshot?.muted ?? false;
  bool get _pinValid =>
      !_pinEnabled || RegExp(r'^[0-9]{4,6}$').hasMatch(_pin.text);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    _events = _engine.eventStream.listen(
      (event) {
        if (event['eventType'] == 'error' && event['errorCode'] is String) {
          final code = event['errorCode'] as String;
          if (_snapshot?.state != 'live' && _snapshot?.state != 'paused') {
            _showEngineFailure(code);
          }
        }
        final level = event['level'];
        if (level is num && mounted) {
          setState(() => _audioLevel = level.toDouble().clamp(0, 1).toDouble());
        }
        if (event['eventType'] == 'level') return;
        _refresh();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Hams speaker event error: $error');
        _showEngineFailure('event_failed');
      },
    );
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _events?.cancel();
    // Leaving while holding the button must not leave the microphone open.
    if (_pttPressed) unawaited(_engine.setMuted(true));
    if (_screenKeptOn) unawaited(_setScreenKeptOn(false));
    _questions.dispose();
    _title.dispose();
    _pin.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onResumed();
  }

  Future<void> _onResumed() async {
    await _refresh();
    await _refreshNotificationBanner();
    if (!_pendingGoLive || _starting) return;
    if (await _checkNetwork()) {
      _pendingGoLive = false;
      if (_networkDialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop('resumed');
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      await _goLive();
    }
  }

  Future<void> _refreshNotificationBanner() async {
    if (!_notificationDenied) return;
    try {
      final status = await _checkNotificationStatus();
      if ((status.isGranted || status.isLimited) && mounted) {
        setState(() => _notificationDenied = false);
      }
    } on Object catch (error) {
      debugPrint('Hams notification check failed: $error');
    }
  }

  Future<void> _refresh() async {
    try {
      final value = await _engine.snapshot();
      final status = await _engine.networkStatus();
      if (mounted) {
        setState(() {
          if (value.state == 'live' ||
              value.state == 'paused' ||
              value.reason != null) {
            _localFailureReason = null;
          }
          _snapshot = value;
          _audioLevel = value.level ?? 0;
          _networkReady = status.localNetworkReady;
          if (!_live) {
            _pushToTalk = false;
            _pttPressed = false;
          }
        });
        _announceNewRequests(value.pendingRequests ?? const <RequestInfo>[]);
        final keepOn = _live && widget.preferences.keepScreenOn;
        if (keepOn != _screenKeptOn) await _setScreenKeptOn(keepOn);
        await _questions.update(value, active: _live);
        if (_live && QuestionsController.openRequested) await _openQuestions();
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Hams speaker refresh failed: $error\n$stackTrace');
      if (mounted && _snapshot == null) {
        setState(
          () => _snapshot = EngineSnapshot(
            state: 'error',
            reason: 'event_failed',
          ),
        );
      }
    }
  }

  Future<void> _openQuestions() async {
    QuestionsController.openRequested = false;
    if (_questionsOpen || !mounted) return;
    _questionsOpen = true;
    unawaited(
      showQuestions(
        context,
        _questions,
        speaker: true,
        onBlock: _block,
      ).whenComplete(() => _questionsOpen = false),
    );
  }

  Future<void> _block(String deviceId) async {
    await widget.preferences.untrustListener(deviceId);
    await _engine.setTrusted(deviceId, false);
    await _engine.removeListener(deviceId, true);
  }

  void _announceNewRequests(List<RequestInfo> requests) {
    final ids = requests.map((request) => request.deviceId ?? '').toSet();
    if (ids.difference(_knownRequests).isNotEmpty) _haptics.success();
    _knownRequests = ids;
  }

  Future<void> _setScreenKeptOn(bool enabled) async {
    _screenKeptOn = enabled;
    try {
      await _engine.setKeepScreenOn(enabled);
    } on Object catch (error) {
      debugPrint('Hams keep screen on failed: $error');
    }
  }

  Future<void> _setMuted(bool muted) async {
    await _engine.setMuted(muted);
    await _refresh();
  }

  Future<void> _setPushToTalk(bool enabled) async {
    // The microphone stays closed until the button is held.
    await _engine.setMuted(enabled);
    if (!mounted) return;
    setState(() {
      _pushToTalk = enabled;
      _pttPressed = false;
    });
    await _refresh();
  }

  Future<void> _holdToTalk(bool pressed) async {
    if (pressed == _pttPressed) return;
    setState(() => _pttPressed = pressed);
    _haptics.tap();
    await _engine.setMuted(!pressed);
  }

  Future<void> _endSession() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.endSessionTitle),
        content: Text(context.l10n.endSessionBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.endSession),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _engine.stopSession();
    _haptics.success();
    await _refresh();
  }

  Future<bool> _checkNetwork() async {
    try {
      final status = await _engine.networkStatus();
      if (mounted) setState(() => _networkReady = status.localNetworkReady);
      return status.localNetworkReady == true;
    } on Object catch (error, stackTrace) {
      debugPrint('Hams speaker network check failed: $error\n$stackTrace');
      return false;
    }
  }

  Future<void> _goLive() async {
    if (_starting || !_pinValid) return;
    setState(() {
      _starting = true;
      _localFailureReason = null;
    });
    try {
      if (!await _checkNetwork()) {
        _pendingGoLive = true;
        if (mounted) setState(() => _starting = false);
        await _showHotspotDialog();
        return;
      }
      _pendingGoLive = false;
      await _continueGoLive();
    } finally {
      if (mounted && _starting) {
        setState(() => _starting = false);
      }
    }
  }

  Future<void> _showHotspotDialog() async {
    if (_networkDialogOpen || !mounted) return;
    _networkDialogOpen = true;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.hotspotDialogTitle),
        content: Text(context.l10n.hotspotDialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'later'),
            child: Text(context.l10n.notNow),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: Text(context.l10n.openHotspotSettings),
          ),
        ],
      ),
    );
    _networkDialogOpen = false;
    if (action == 'later') {
      _pendingGoLive = false;
      _showEngineFailure('no_network');
    } else if (action == 'open') {
      await _engine.openHotspotSettings();
    }
  }

  Future<void> _continueGoLive() async {
    try {
      if (!await _ensureMicrophone()) {
        _showEngineFailure('microphone_permission');
        return;
      }
      await _ensureNotifications();
      await _engine.setNoiseReduction(widget.preferences.noiseReduction);
      await _engine.setQuestionAlerts(
        sound: widget.preferences.questionSound,
        vibration: widget.preferences.questionVibration,
      );
      await _engine.startSpeaker(
        deviceId: widget.preferences.deviceId,
        name: widget.preferences.deviceName,
        title: _title.text.trim().isEmpty ? null : _title.text.trim(),
        pin: _pinEnabled ? _pin.text : null,
        autoAccept: _autoAccept,
        trustedDeviceIds: [
          for (final item in widget.preferences.trustedListeners) item.deviceId,
        ],
        questionsEnabled: _questionsEnabled,
      );
      _haptics.success();
      await _refresh();
    } on Object catch (error, stackTrace) {
      debugPrint('Hams speaker start failed: $error\n$stackTrace');
      _showEngineFailure(_classifyError(error));
    }
  }

  String _classifyError(Object error) {
    if (error is PlatformException) {
      final text = '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
          .toLowerCase();
      if (text.contains('securityexception') ||
          text.contains('foregroundservice') ||
          text.contains('service_failed')) {
        return 'service_failed';
      }
      if (text.contains('unsatisfiedlinkerror') || text.contains('native')) {
        return 'native_error';
      }
      if (text.contains('record_audio') || text.contains('permission')) {
        return 'microphone_permission';
      }
      if (text.contains('port') || text.contains('bind')) {
        return 'server_failed';
      }
      if (error.code.isNotEmpty) return error.code;
    }
    return 'engine_error';
  }

  void _showEngineFailure(String reason) {
    if (!mounted) return;
    setState(() {
      _localFailureReason = reason;
      _snapshot = EngineSnapshot(state: 'error', reason: reason);
    });
  }

  String _failureMessage(String reason) {
    return switch (reason) {
      'microphone_busy' => context.l10n.micBusyMessage,
      'microphone_permission' => context.l10n.micPermissionDeniedMessage,
      'server_failed' ||
      'audio_port_failed' ||
      'port_problem' => context.l10n.portProblemMessage,
      'network_lost' || 'no_network' => context.l10n.noNetworkMessage,
      'service_failed' => context.l10n.serviceFailedMessage,
      'native_error' => context.l10n.nativeErrorMessage,
      'event_failed' => context.l10n.eventFailedMessage,
      _ => context.l10n.sessionStartFailed,
    };
  }

  Future<PermissionStatus> _checkMicStatus() =>
      widget.checkMicrophone?.call() ?? Permission.microphone.status;

  Future<PermissionStatus> _requestMicStatus() =>
      widget.requestMicrophone?.call() ?? Permission.microphone.request();

  Future<PermissionStatus> _checkNotificationStatus() =>
      widget.checkNotification?.call() ?? Permission.notification.status;

  Future<PermissionStatus> _requestNotificationStatus() =>
      widget.requestNotification?.call() ?? Permission.notification.request();

  Future<bool> _ensureMicrophone() async {
    final l10n = context.l10n;
    var status = await _checkMicStatus();
    if (status.isPermanentlyDenied) {
      await _showPermissionBlocked(optional: false);
      return false;
    }
    if (!status.isGranted) {
      if (!await _showRationale(
        l10n.microphoneRationaleTitle,
        l10n.microphoneRationaleBody,
      )) {
        _pendingGoLive = false;
        return false;
      }
      status = await _requestMicStatus();
    }
    if (status.isPermanentlyDenied) {
      await _showPermissionBlocked(optional: false);
      return false;
    }
    return status.isGranted;
  }

  Future<void> _ensureNotifications() async {
    final l10n = context.l10n;
    try {
      var status = await _checkNotificationStatus();
      if (status.isGranted || status.isLimited) {
        if (mounted && _notificationDenied) {
          setState(() => _notificationDenied = false);
        }
        return;
      }
      if (status.isPermanentlyDenied) {
        if (mounted) setState(() => _notificationDenied = true);
        await _showPermissionBlocked(optional: true);
        return;
      }
      if (!await _showRationale(
        l10n.notificationsRationaleTitle,
        l10n.notificationsRationaleBody,
      )) {
        if (mounted) setState(() => _notificationDenied = true);
        return;
      }
      status = await _requestNotificationStatus();
      if (status.isGranted || status.isLimited) {
        if (mounted) setState(() => _notificationDenied = false);
        return;
      }
      if (mounted) setState(() => _notificationDenied = true);
      if (status.isPermanentlyDenied) {
        await _showPermissionBlocked(optional: true);
      }
    } on Object catch (error) {
      debugPrint('Hams notification permission check failed: $error');
    }
  }

  Future<bool> _showRationale(String title, String body) async {
    if (!mounted) return false;
    final allowed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.notNow),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.allow),
          ),
        ],
      ),
    );
    return allowed == true;
  }

  Future<void> _showPermissionBlocked({required bool optional}) async {
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.permissionBlockedTitle),
        content: Text(context.l10n.permissionBlockedBody),
        actions: [
          if (optional)
            TextButton(
              onPressed: () => Navigator.pop(context, 'continue'),
              child: Text(context.l10n.continueAnyway),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'settings'),
            child: Text(context.l10n.openAppSettings),
          ),
        ],
      ),
    );
    if (action == 'settings') await _engine.openAppSettings();
  }

  String get _elapsed {
    final seconds = _snapshot?.elapsedSeconds ?? 0;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final compact = windowSizeClass(context) == WindowSizeClass.compact;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.speak)),
      floatingActionButton: live
          ? QuestionsButton(controller: _questions, onPressed: _openQuestions)
          : null,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AdaptiveTwoPane(
            primary: _buildMain(
              context,
              live,
              includeListeners: compact && live,
            ),
            secondary: live
                ? _buildListeners(context)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  Widget _buildFailureAction(String reason) {
    final retryButton = OutlinedButton(
      onPressed: _goLive,
      child: Text(context.l10n.retry),
    );
    if (reason == 'microphone_permission') {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton(
            onPressed: _engine.openAppSettings,
            child: Text(context.l10n.openAppSettings),
          ),
          retryButton,
        ],
      );
    }
    if (reason == 'no_network' || reason == 'network_lost') {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton(
            onPressed: _engine.openHotspotSettings,
            child: Text(context.l10n.openHotspotSettings),
          ),
          retryButton,
        ],
      );
    }
    return retryButton;
  }

  Widget _buildMain(
    BuildContext context,
    bool live, {
    bool includeListeners = false,
  }) {
    final failureReason = live
        ? null
        : (_snapshot?.reason ?? _localFailureReason);
    return ListView(
      // Keeps the last control clear of the Questions button.
      padding: EdgeInsets.only(bottom: live ? 88 : 0),
      children: [
        ColorBlockedCard(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Row(
            children: [
              AvatarBadge(
                name: widget.preferences.deviceName,
                seed: widget.preferences.deviceId.hashCode,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  live ? context.l10n.liveSession : context.l10n.readyToSpeak,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (live)
                StatusChip(
                  label:
                      '${_snapshot?.listenerCount ?? 0} / '
                      '${_snapshot?.maxListeners ?? 50}',
                  icon: Icons.people_alt_outlined,
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_notificationDenied)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ColorBlockedCard(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.notificationsDeniedBanner),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _engine.openAppSettings,
                    child: Text(context.l10n.openAppSettings),
                  ),
                ],
              ),
            ),
          ),
        if (failureReason != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ExpressiveEmptyState(
              title: context.l10n.sessionUnavailableTitle,
              message: _failureMessage(failureReason),
              icon: Icons.wifi_off_rounded,
              action: _buildFailureAction(failureReason),
            ),
          ),
        if (!live) _buildSetup(context) else _buildLiveControls(context),
        if (includeListeners) ...[
          const SizedBox(height: 24),
          ..._buildListenerChildren(context),
        ],
      ],
    );
  }

  Widget _buildSetup(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StatusChip(
        label: _networkReady == false
            ? context.l10n.networkNotReady
            : context.l10n.networkReady,
        icon: _networkReady == false ? Icons.wifi_off : Icons.wifi,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _title,
        maxLength: 24,
        decoration: InputDecoration(
          labelText: context.l10n.sessionTitleLabel,
          prefixIcon: Icon(Icons.title),
        ),
      ),
      SwitchListTile(
        title: Text(context.l10n.usePin),
        value: _pinEnabled,
        onChanged: (value) => setState(() => _pinEnabled = value),
      ),
      if (_pinEnabled)
        TextField(
          controller: _pin,
          keyboardType: TextInputType.number,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: context.l10n.pinLabel,
            errorText: _pin.text.isEmpty || _pinValid
                ? null
                : context.l10n.pinError,
          ),
        ),
      SwitchListTile(
        title: Text(context.l10n.autoAccept),
        value: _autoAccept,
        onChanged: (value) => setState(() => _autoAccept = value),
      ),
      SwitchListTile(
        title: Text(context.l10n.allowQuestions),
        value: _questionsEnabled,
        onChanged: (value) => setState(() => _questionsEnabled = value),
      ),
      const SizedBox(height: 12),
      Semantics(
        button: true,
        label: context.l10n.goLive,
        child: FilledButton.icon(
          onPressed: _starting || !_pinValid ? null : _goLive,
          icon: const Icon(Icons.mic),
          label: Text(_starting ? context.l10n.starting : context.l10n.goLive),
        ),
      ),
    ],
  );

  Widget _buildLiveControls(BuildContext context) => Column(
    children: [
      LevelBlob(level: _audioLevel, label: context.l10n.microphoneLevel),
      Text(
        _snapshot?.state == 'paused'
            ? context.l10n.paused
            : context.l10n.streamingLocally,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(_elapsed, semanticsLabel: context.l10n.sessionDuration(_elapsed)),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton.tonalIcon(
            onPressed: _pushToTalk
                ? null
                : () {
                    _haptics.tap();
                    _setMuted(!_muted);
                  },
            icon: Icon(_muted ? Icons.mic_off : Icons.mic),
            label: Text(_muted ? context.l10n.unmute : context.l10n.mute),
          ),
          FilterChip(
            label: Text(context.l10n.pushToTalk),
            selected: _pushToTalk,
            onSelected: _setPushToTalk,
          ),
        ],
      ),
      if (_pushToTalk) ...[
        const SizedBox(height: 12),
        Listener(
          onPointerDown: (_) => _holdToTalk(true),
          onPointerUp: (_) => _holdToTalk(false),
          onPointerCancel: (_) => _holdToTalk(false),
          child: Card(
            color: _pttPressed
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Center(
                child: Text(
                  _pttPressed ? context.l10n.talking : context.l10n.holdToTalk,
                ),
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: _endSession,
        icon: const Icon(Icons.stop_circle_outlined),
        label: Text(context.l10n.endSession),
      ),
    ],
  );

  Future<void> _respond(
    RequestInfo request,
    bool accept, {
    bool always = false,
  }) async {
    final deviceId = request.deviceId ?? '';
    _haptics.tap();
    if (always) {
      await widget.preferences.trustListener(
        deviceId,
        request.name ?? context.l10n.listenerFallbackName,
      );
    }
    await _engine.respondToRequest(deviceId, accept, always);
    await _refresh();
  }

  Future<void> _onListenerAction(
    ListenerInfo listener,
    _ListenerAction action,
  ) async {
    final deviceId = listener.deviceId ?? '';
    switch (action) {
      case _ListenerAction.alwaysAllow:
        await widget.preferences.trustListener(
          deviceId,
          listener.name ?? context.l10n.listenerFallbackName,
        );
        await _engine.setTrusted(deviceId, true);
      case _ListenerAction.toggleQuestions:
        await _engine.setQuestionsStopped(
          deviceId,
          listener.questionsStopped != true,
        );
      case _ListenerAction.remove:
        await _engine.removeListener(deviceId, false);
      case _ListenerAction.block:
        await _block(deviceId);
    }
    await _refresh();
  }

  (String, IconData) _listenerStatus(String? state) => switch (state) {
    'listening' => (context.l10n.statusListening, Icons.headphones),
    'waiting_headphones' => (
      context.l10n.waitingForHeadphones,
      Icons.headset_off,
    ),
    _ => (context.l10n.statusConnected, Icons.link),
  };

  Widget _buildListeners(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: _buildListenerChildren(context),
    );
  }

  List<Widget> _buildListenerChildren(BuildContext context) {
    final requests = _snapshot?.pendingRequests ?? const <RequestInfo>[];
    final listeners = _snapshot?.listeners ?? const <ListenerInfo>[];
    return [
      Text(
        context.l10n.requestsTitle,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      if (requests.isEmpty)
        ExpressiveEmptyState(
          title: context.l10n.noRequestsTitle,
          message: context.l10n.noRequestsBody,
          icon: Icons.inbox_outlined,
        )
      else
        ...requests.map(
          (request) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AvatarBadge(
                          name:
                              request.name ?? context.l10n.listenerFallbackName,
                          seed: (request.deviceId ?? '').hashCode,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            request.name ?? context.l10n.listenerFallbackName,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      overflowAlignment: OverflowBarAlignment.end,
                      spacing: 8,
                      overflowSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: () => _respond(request, false),
                          child: Text(context.l10n.decline),
                        ),
                        TextButton(
                          onPressed: () =>
                              _respond(request, true, always: true),
                          child: Text(context.l10n.alwaysAllow),
                        ),
                        FilledButton(
                          onPressed: () => _respond(request, true),
                          child: Text(context.l10n.accept),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: 20),
      Text(
        context.l10n.listenersTitle,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      if (listeners.isEmpty)
        ExpressiveEmptyState(
          title: context.l10n.noListenersTitle,
          message: context.l10n.noListenersBody,
          icon: Icons.people_outline,
        )
      else
        ...listeners.map(
          (listener) => Card(
            child: ListTile(
              leading: AvatarBadge(
                name: listener.name ?? context.l10n.listenerFallbackName,
                seed: (listener.deviceId ?? '').hashCode,
                size: 44,
              ),
              title: Text(listener.name ?? context.l10n.listenerFallbackName),
              subtitle: Row(
                children: [
                  Icon(_listenerStatus(listener.state).$2, size: 16),
                  const SizedBox(width: 6),
                  Flexible(child: Text(_listenerStatus(listener.state).$1)),
                ],
              ),
              trailing: PopupMenuButton<_ListenerAction>(
                tooltip: context.l10n.listenerOptions,
                onSelected: (action) => _onListenerAction(listener, action),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _ListenerAction.alwaysAllow,
                    child: Text(context.l10n.alwaysAllow),
                  ),
                  PopupMenuItem(
                    value: _ListenerAction.toggleQuestions,
                    child: Text(
                      listener.questionsStopped == true
                          ? context.l10n.allowTheirQuestions
                          : context.l10n.stopTheirQuestions,
                    ),
                  ),
                  PopupMenuItem(
                    value: _ListenerAction.remove,
                    child: Text(context.l10n.removeListener),
                  ),
                  PopupMenuItem(
                    value: _ListenerAction.block,
                    child: Text(context.l10n.blockListener),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
  }
}
