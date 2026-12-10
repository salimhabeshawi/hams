// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/persistence/app_preferences.dart';
import '../../core/ui/expressive_widgets.dart';
import '../../core/utils/adaptive.dart';
import '../../platform/engine.dart';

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
  bool _pinEnabled = false;
  bool _muted = false;
  bool _pushToTalk = false;
  bool _pttPressed = false;
  bool _starting = false;
  bool _pendingGoLive = false;
  bool _networkDialogOpen = false;
  bool _notificationDenied = false;
  String? _localFailureReason;
  DateTime? _startedAt;

  AppLocalizations? get _l10n => AppLocalizations.of(context);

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
        });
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
    if (_starting) return;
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
    final l10n = _l10n;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n?.hotspotDialogTitle ?? 'Turn on your hotspot'),
        content: Text(
          l10n?.hotspotDialogBody ??
              'Start your phone’s hotspot so listeners can join.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'later'),
            child: Text(l10n?.notNow ?? 'Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: Text(l10n?.openHotspotSettings ?? 'Open hotspot settings'),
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
      await _engine.startSpeaker(
        deviceId: widget.preferences.deviceId,
        name: widget.preferences.deviceName,
        title: _title.text.trim().isEmpty ? null : _title.text.trim(),
        pin: _pinEnabled ? _pin.text : null,
        autoAccept: _autoAccept,
      );
      _startedAt = DateTime.now();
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
    final l10n = _l10n;
    return switch (reason) {
      'microphone_busy' => l10n?.micBusyMessage ?? 'The microphone is busy or unavailable. Close other audio apps and retry.',
      'microphone_permission' => l10n?.micPermissionDeniedMessage ?? 'Microphone permission is required to stream your voice. Allow it in app settings, then retry.',
      'server_failed' ||
      'audio_port_failed' ||
      'port_problem' => l10n?.portProblemMessage ?? 'Local network ports could not be opened. Check your hotspot or Wi-Fi and retry.',
      'network_lost' || 'no_network' => l10n?.noNetworkMessage ?? 'No local network or hotspot is active. Turn on your hotspot and retry.',
      'service_failed' => l10n?.serviceFailedMessage ?? 'The background session service could not start. Retry while Hams is on screen.',
      'native_error' =>
        l10n?.nativeErrorMessage ??
            'The audio engine could not be initialized. Retry.',
      'event_failed' =>
        l10n?.eventFailedMessage ??
            'Session status could not be updated. Retry.',
      _ => 'The session could not start. Retry.',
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
    var status = await _checkMicStatus();
    if (status.isPermanentlyDenied) {
      await _showPermissionBlocked(optional: false);
      return false;
    }
    if (!status.isGranted) {
      final l10n = _l10n;
      if (!await _showRationale(
        l10n?.microphoneRationaleTitle ?? 'Allow the microphone',
        l10n?.microphoneRationaleBody ??
            'Hams needs the microphone to stream your voice.',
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
      final l10n = _l10n;
      if (!await _showRationale(
        l10n?.notificationsRationaleTitle ?? 'Allow notifications',
        l10n?.notificationsRationaleBody ?? 'A silent notification keeps your session running in the background.',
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
    final l10n = _l10n;
    final allowed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n?.notNow ?? 'Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n?.allow ?? 'Allow'),
          ),
        ],
      ),
    );
    return allowed == true;
  }

  Future<void> _showPermissionBlocked({required bool optional}) async {
    if (!mounted) return;
    final l10n = _l10n;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n?.permissionBlockedTitle ?? 'Permission blocked'),
        content: Text(
          l10n?.permissionBlockedBody ?? 'Microphone access is blocked. Open app settings to allow it, then try again.',
        ),
        actions: [
          if (optional)
            TextButton(
              onPressed: () => Navigator.pop(context, 'continue'),
              child: Text(l10n?.continueAnyway ?? 'Continue anyway'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'settings'),
            child: Text(l10n?.openAppSettings ?? 'Open app settings'),
          ),
        ],
      ),
    );
    if (action == 'settings') await _engine.openAppSettings();
  }

  String get _elapsed {
    final started = _startedAt;
    if (started == null) return '00:00';
    final seconds = DateTime.now().difference(started).inSeconds;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final live = _snapshot?.state == 'live' || _snapshot?.state == 'paused';
    final compact = windowSizeClass(context) == WindowSizeClass.compact;
    return Scaffold(
      appBar: AppBar(title: const Text('Speak')),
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
    final l10n = _l10n;
    final retryButton = OutlinedButton(
      onPressed: _goLive,
      child: Text(l10n?.retry ?? 'Retry'),
    );
    if (reason == 'microphone_permission') {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton(
            onPressed: _engine.openAppSettings,
            child: Text(l10n?.openAppSettings ?? 'Open app settings'),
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
            child: Text(l10n?.openHotspotSettings ?? 'Open hotspot settings'),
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
      padding: EdgeInsets.zero,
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
                  live ? 'Live session' : 'Ready to speak',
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
                  Text(
                    _l10n?.notificationsDeniedBanner ?? 'Notifications are off. Your session still runs, though background controls will not appear.',
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _engine.openAppSettings,
                    child: Text(_l10n?.openAppSettings ?? 'Open app settings'),
                  ),
                ],
              ),
            ),
          ),
        if (!live) _buildSetup(context) else _buildLiveControls(context),
        if (failureReason != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: ExpressiveEmptyState(
              title: _l10n?.sessionUnavailableTitle ?? 'Session unavailable',
              message: _failureMessage(failureReason),
              icon: Icons.wifi_off_rounded,
              action: _buildFailureAction(failureReason),
            ),
          ),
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
            ? 'Network not ready'
            : 'Local network ready',
        icon: _networkReady == false ? Icons.wifi_off : Icons.wifi,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _title,
        maxLength: 24,
        decoration: const InputDecoration(
          labelText: 'Session title',
          prefixIcon: Icon(Icons.title),
        ),
      ),
      SwitchListTile(
        title: const Text('Use a PIN'),
        value: _pinEnabled,
        onChanged: (value) => setState(() => _pinEnabled = value),
      ),
      if (_pinEnabled)
        TextField(
          controller: _pin,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(labelText: '4–6 digit PIN'),
        ),
      SwitchListTile(
        title: const Text('Auto-accept requests'),
        value: _autoAccept,
        onChanged: (value) => setState(() => _autoAccept = value),
      ),
      const SizedBox(height: 12),
      Semantics(
        button: true,
        label: 'Go live',
        child: FilledButton.icon(
          onPressed: _starting ? null : _goLive,
          icon: const Icon(Icons.mic),
          label: Text(_starting ? 'Starting…' : 'Go live'),
        ),
      ),
    ],
  );

  Widget _buildLiveControls(BuildContext context) => Column(
    children: [
      LevelBlob(level: _audioLevel, label: 'Microphone level'),
      Text(
        _snapshot?.state == 'paused' ? 'Paused' : 'Streaming locally',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(_elapsed, semanticsLabel: 'Session duration $_elapsed'),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton.tonalIcon(
            onPressed: () async {
              await _engine.setMuted(!_muted);
              if (mounted) setState(() => _muted = !_muted);
            },
            icon: Icon(_muted ? Icons.mic_off : Icons.mic),
            label: Text(_muted ? 'Unmute' : 'Mute'),
          ),
          FilterChip(
            label: const Text('Push to talk'),
            selected: _pushToTalk,
            onSelected: (value) => setState(() => _pushToTalk = value),
          ),
        ],
      ),
      if (_pushToTalk) ...[
        const SizedBox(height: 12),
        GestureDetector(
          onTapDown: (_) async {
            setState(() => _pttPressed = true);
            await _engine.setMuted(false);
          },
          onTapUp: (_) async {
            setState(() => _pttPressed = false);
            await _engine.setMuted(true);
          },
          onTapCancel: () async {
            setState(() => _pttPressed = false);
            await _engine.setMuted(true);
          },
          child: Card(
            color: _pttPressed
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Center(
                child: Text(_pttPressed ? 'Talking' : 'Hold to talk'),
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () async {
          await _engine.stopSession();
          _startedAt = null;
          await _refresh();
        },
        icon: const Icon(Icons.stop_circle_outlined),
        label: const Text('End session'),
      ),
    ],
  );

  Future<void> _respond(RequestInfo request, bool accept) async {
    await _engine.respondToRequest(request.deviceId ?? '', accept, false);
    await _refresh();
  }

  Widget _buildListeners(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: _buildListenerChildren(context),
    );
  }

  List<Widget> _buildListenerChildren(BuildContext context) {
    final requests = _snapshot?.pendingRequests ?? const <RequestInfo>[];
    final listeners = _snapshot?.listeners ?? const <ListenerInfo>[];
    return [
      Text(
        'Requests',
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      if (requests.isEmpty)
        const ExpressiveEmptyState(
          title: 'No requests yet',
          message: 'New connection requests will appear here.',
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
                          name: request.name ?? 'Listener',
                          seed: (request.deviceId ?? '').hashCode,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            request.name ?? 'Listener',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => _respond(request, false),
                          child: const Text('Decline'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => _respond(request, true),
                          child: const Text('Accept'),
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
        'Listeners',
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      if (listeners.isEmpty)
        const ExpressiveEmptyState(
          title: 'No listeners connected',
          message: 'When someone connects, their status will appear here.',
          icon: Icons.people_outline,
        )
      else
        ...listeners.map(
          (listener) => Card(
            child: ListTile(
              leading: AvatarBadge(
                name: listener.name ?? 'Listener',
                seed: (listener.deviceId ?? '').hashCode,
                size: 44,
              ),
              title: Text(listener.name ?? 'Listener'),
              subtitle: Text(listener.state ?? 'connected'),
              trailing: IconButton(
                tooltip: 'Remove listener',
                icon: const Icon(Icons.person_remove_outlined),
                onPressed: () async {
                  await _engine.removeListener(listener.deviceId ?? '', false);
                  await _refresh();
                },
              ),
            ),
          ),
        ),
    ];
  }
}
