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

class ListenerScreen extends StatefulWidget {
  const ListenerScreen({
    required this.preferences,
    this.engine,
    this.checkNotification,
    this.requestNotification,
    super.key,
  });
  final AppPreferences preferences;
  final Engine? engine;
  final Future<PermissionStatus> Function()? checkNotification;
  final Future<PermissionStatus> Function()? requestNotification;

  @override
  State<ListenerScreen> createState() => _ListenerScreenState();
}

class _ListenerScreenState extends State<ListenerScreen>
    with WidgetsBindingObserver {
  late final Engine _engine = widget.engine ?? Engine();
  late final _haptics = HapticsService(enabled: widget.preferences.haptics);
  Timer? _timer;
  StreamSubscription<Map<Object?, Object?>>? _events;
  List<SpeakerAnnouncement> _speakers = <SpeakerAnnouncement>[];
  EngineSnapshot? _snapshot;
  double _audioLevel = 0;
  late double _boost = widget.preferences.boost;
  bool _refreshing = false;
  bool _questionsOpen = false;
  late final _questions = QuestionsController(_engine);
  bool _safetyAcknowledged = false;
  bool _safetyDialogOpen = false;
  bool _screenKeptOn = false;
  bool _awaitingWifi = false;
  bool _wifiDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    _events = _engine.eventStream.listen(
      (event) {
        final level = event['level'];
        if (level is num && mounted) {
          setState(() => _audioLevel = level.toDouble().clamp(0, 1).toDouble());
        }
        if (event['eventType'] == 'level') return;
        _refresh();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Hams listener event error: $error');
        _showEngineFailure('event_failed');
      },
    );
    _refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureWifi());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _events?.cancel();
    if (_screenKeptOn) unawaited(_setScreenKeptOn(false));
    _questions.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onResumed();
  }

  Future<void> _onResumed() async {
    await _refresh();
    if (!_awaitingWifi) return;
    if (await _checkWifi()) {
      _awaitingWifi = false;
      if (_wifiDialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop('resumed');
      }
      await _refresh();
    } else if (!_wifiDialogOpen) {
      await _showWifiDialog();
    }
  }

  Future<bool> _checkWifi() async {
    try {
      final status = await _engine.networkStatus();
      return status.wifiConnected == true;
    } on Object catch (error, stackTrace) {
      debugPrint('Hams listener network check failed: $error\n$stackTrace');
      return false;
    }
  }

  Future<void> _ensureWifi() async {
    if (await _checkWifi()) return;
    _awaitingWifi = true;
    await _showWifiDialog();
  }

  Future<void> _showWifiDialog() async {
    if (_wifiDialogOpen || !mounted) return;
    _wifiDialogOpen = true;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.wifiDialogTitle),
        content: Text(context.l10n.wifiDialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'later'),
            child: Text(context.l10n.notNow),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: Text(context.l10n.openWifiSettings),
          ),
        ],
      ),
    );
    _wifiDialogOpen = false;
    if (action == 'later') {
      _awaitingWifi = false;
    } else if (action == 'open') {
      await _engine.openWifiSettings();
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final inSession = _inSession;
      if (!inSession) await _engine.discover();
      final speakers = await _engine.speakers();
      final snapshot = await _engine.snapshot();
      if (mounted) {
        setState(() {
          _speakers = speakers;
          _snapshot = snapshot;
          _audioLevel = snapshot.level ?? 0;
        });
        if (_inSession != inSession) _haptics.success();
        final keepOn = _inSession && widget.preferences.keepScreenOn;
        if (keepOn != _screenKeptOn) await _setScreenKeptOn(keepOn);
        await _questions.update(snapshot, active: _inSession);
        if (_inSession && QuestionsController.openRequested) _openQuestions();
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Hams listener refresh failed: $error\n$stackTrace');
      if (mounted) {
        setState(
          () => _snapshot = EngineSnapshot(
            state: 'error',
            reason: 'search_failed',
          ),
        );
      }
    } finally {
      _refreshing = false;
    }
  }

  void _openQuestions() {
    QuestionsController.openRequested = false;
    if (_questionsOpen || !mounted) return;
    _questionsOpen = true;
    unawaited(
      showQuestions(
        context,
        _questions,
        speaker: false,
        onAsked: _offerReplyNotifications,
      ).whenComplete(() => _questionsOpen = false),
    );
  }

  /// Asked once, after the first question, when a reply is worth waiting for.
  Future<void> _offerReplyNotifications() async {
    if (widget.preferences.replyNotificationsAsked) return;
    try {
      final status =
          await (widget.checkNotification?.call() ??
              Permission.notification.status);
      await widget.preferences.setReplyNotificationsAsked();
      if (!status.isDenied || !mounted) return;
      final allowed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.l10n.notificationsRationaleTitle),
          content: Text(context.l10n.listenerNotificationsBody),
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
      if (allowed != true) return;
      await (widget.requestNotification?.call() ??
          Permission.notification.request());
    } on Object catch (error) {
      debugPrint('Hams reply notification request failed: $error');
    }
  }

  Future<void> _setScreenKeptOn(bool enabled) async {
    _screenKeptOn = enabled;
    try {
      await _engine.setKeepScreenOn(enabled);
    } on Object catch (error) {
      debugPrint('Hams keep screen on failed: $error');
    }
  }

  Future<void> _connect(SpeakerAnnouncement speaker) async {
    final pin = speaker.pinRequired == true ? await _askPin() : null;
    if (speaker.pinRequired == true && pin == null) return;
    setState(() {
      _snapshot = EngineSnapshot(
        state: 'connecting',
        reason: speaker.name ?? context.l10n.speakerFallbackName,
      );
    });
    try {
      await _engine.setBoost(_boost);
      await _engine.connect(
        address: speaker.address ?? '',
        port: speaker.tcpPort ?? 41711,
        pin: pin,
        deviceId: widget.preferences.deviceId,
        name: widget.preferences.deviceName,
      );
      await _refresh();
    } on Object catch (error, stackTrace) {
      debugPrint('Hams listener connect failed: $error\n$stackTrace');
      _showEngineFailure('unreachable');
    }
  }

  void _showEngineFailure(String reason) {
    if (!mounted) return;
    setState(() => _snapshot = EngineSnapshot(state: 'error', reason: reason));
  }

  String _statusMessage(String? reason) => switch (reason) {
    'timeout' => context.l10n.reasonTimeout,
    'wrong_pin' => context.l10n.reasonWrongPin,
    'locked' => context.l10n.reasonLocked,
    'blocked' => context.l10n.reasonBlocked,
    'full' => context.l10n.reasonFull,
    'declined' || 'removed' => context.l10n.reasonDeclined,
    'ended' => context.l10n.reasonEnded,
    'unreachable' => context.l10n.reasonUnreachable,
    'network_lost' => context.l10n.reasonNetworkLost,
    'reconnect_timeout' => context.l10n.reasonReconnectTimeout,
    'decrypt_failed' => context.l10n.reasonDecryptFailed,
    'audio_failed' => context.l10n.reasonAudioFailed,
    'event_failed' => context.l10n.reasonEventFailed,
    'handshake_failed' => context.l10n.reasonHandshakeFailed,
    'search_failed' => context.l10n.reasonSearchFailed,
    'service_failed' => context.l10n.serviceFailedMessage,
    _ => context.l10n.reasonUnknown,
  };

  bool get _busy =>
      _snapshot?.state == 'connecting' || _snapshot?.state == 'pending';

  bool get _inSession =>
      _snapshot?.state == 'connected' ||
      _snapshot?.state == 'paused' ||
      _snapshot?.state == 'waiting_headphones' ||
      _snapshot?.state == 'interrupted' ||
      _snapshot?.state == 'reconnecting';

  Future<String?> _askPin() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.enterPin),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
          decoration: InputDecoration(labelText: context.l10n.sessionPin),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => FilledButton(
              onPressed: value.text.length < 4
                  ? null
                  : () => Navigator.pop(context, value.text),
              child: Text(context.l10n.continueAction),
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final connected = _inSession;
    return Scaffold(
      floatingActionButton: connected
          ? QuestionsButton(controller: _questions, onPressed: _openQuestions)
          : null,
      appBar: AppBar(
        title: Text(context.l10n.listen),
        actions: [
          IconButton(
            onPressed: _refresh,
            tooltip: context.l10n.refreshSpeakers,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AdaptiveTwoPane(
            primary: _buildDiscovery(context, connected),
            secondary: connected
                ? _buildSession(context)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  Widget _buildDiscovery(BuildContext context, bool connected) {
    if (connected) return _buildSession(context);
    final status = _snapshot?.state;
    final showStatus =
        _busy || status == 'denied' || status == 'error' || status == 'ended';
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          if (showStatus) ...[
            ColorBlockedCard(
              color: _busy
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : Theme.of(context).colorScheme.errorContainer,
              child: Column(
                children: [
                  if (_busy)
                    const SizedBox(
                      width: 36,
                      height: 36,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  else
                    const Icon(Icons.error_outline, size: 36),
                  const SizedBox(height: 12),
                  Text(
                    _busy
                        ? (status == 'pending'
                              ? context.l10n.waitingForSpeaker
                              : context.l10n.connecting)
                        : context.l10n.couldNotConnect,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _busy
                        ? (status == 'pending'
                              ? context.l10n.pendingBody
                              : context.l10n.connectingBody)
                        : _statusMessage(_snapshot?.reason),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    children: [
                      if (_busy)
                        OutlinedButton(
                          onPressed: () async {
                            await _engine.cancelConnection();
                            await _refresh();
                          },
                          child: Text(context.l10n.cancel),
                        )
                      else
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: Text(context.l10n.retry),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          Text(
            context.l10n.nearbySpeakers,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (_speakers.isEmpty)
            ExpressiveEmptyState(
              title: _snapshot?.state == 'error'
                  ? context.l10n.couldNotSearch
                  : context.l10n.noSpeakersTitle,
              message: context.l10n.noSpeakersBody,
              icon: Icons.wifi_find_rounded,
              action: FilledButton.tonalIcon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
                label: Text(context.l10n.tryAgain),
              ),
            ),
          ..._speakers.map(
            (speaker) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: AvatarBadge(
                    name: speaker.name ?? context.l10n.speakerFallbackName,
                    seed: (speaker.deviceId ?? '').hashCode,
                    size: 52,
                  ),
                  title: Text(speaker.name ?? context.l10n.speakerFallbackName),
                  subtitle: Text(speaker.title ?? context.l10n.liveSession),
                  trailing: Icon(
                    speaker.pinRequired == true
                        ? Icons.lock_outline
                        : Icons.arrow_forward,
                  ),
                  onTap: () => _connect(speaker),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSession(BuildContext context) {
    if (_snapshot?.state == 'reconnecting') {
      return Center(
        child: ColorBlockedCard(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(context.l10n.reconnectingTitle),
              SizedBox(height: 8),
              Text(context.l10n.reconnectingBody),
              SizedBox(height: 16),
              _disconnectButton(),
            ],
          ),
        ),
      );
    }
    final headphones = _snapshot?.headphonesConnected == true;
    if (!headphones) return _buildHeadphoneBlock(context);
    if (_snapshot?.state == 'interrupted') return _buildInterrupted(context);
    return ListView(
      // Keeps Disconnect clear of the Questions button.
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        ColorBlockedCard(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Column(
            children: [
              AvatarBadge(
                name:
                    _snapshot?.speakerName ?? context.l10n.speakerFallbackName,
                seed: (_snapshot?.sessionId ?? '').hashCode,
              ),
              const SizedBox(height: 12),
              Text(
                _snapshot?.speakerName ?? context.l10n.statusConnected,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(_snapshot?.title ?? context.l10n.liveSession),
              const SizedBox(height: 12),
              StatusChip(
                label: _snapshot?.state == 'paused'
                    ? context.l10n.speakerPaused
                    : context.l10n.live,
                icon: _snapshot?.state == 'paused'
                    ? Icons.pause_circle_outline
                    : Icons.graphic_eq,
              ),
              const SizedBox(height: 12),
              LevelBlob(level: _audioLevel, label: context.l10n.speakerLevel),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          context.l10n.boostPercent('${(_boost * 100).round()}'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 8,
            showValueIndicator: ShowValueIndicator.onDrag,
          ),
          child: Slider(
            value: _boost,
            min: 1,
            max: 4,
            divisions: 6,
            label: '${(_boost * 100).round()}%',
            onChanged: (value) async {
              setState(() => _boost = value);
              await _engine.setBoost(value);
              if (value > 3 && !_safetyAcknowledged) {
                await _showSafetyDialog();
              }
            },
            onChangeEnd: widget.preferences.setBoost,
          ),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text('100%'), Text('200%'), Text('300%'), Text('400%')],
        ),
        const SizedBox(height: 12),
        StatusChip(label: context.l10n.hearingSafety, icon: Icons.hearing),
        const SizedBox(height: 20),
        _disconnectButton(),
      ],
    );
  }

  Widget _disconnectButton() => FilledButton.tonalIcon(
    onPressed: () async {
      await _engine.cancelConnection();
      await _refresh();
    },
    icon: const Icon(Icons.link_off),
    label: Text(context.l10n.disconnect),
  );

  Future<void> _showSafetyDialog() async {
    if (_safetyDialogOpen || !mounted) return;
    _safetyDialogOpen = true;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.hearingTitle),
        content: Text(context.l10n.hearingBody),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.gotIt),
          ),
        ],
      ),
    );
    _safetyDialogOpen = false;
    if (accepted == true && mounted) {
      setState(() => _safetyAcknowledged = true);
    }
  }

  Widget _buildInterrupted(BuildContext context) => Center(
    child: ColorBlockedCard(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.pause_circle_outline, size: 64),
          const SizedBox(height: 16),
          Text(
            context.l10n.interruptedTitle,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(context.l10n.interruptedBody, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () async {
              await _engine.resumeAudio();
              await _refresh();
            },
            icon: const Icon(Icons.play_arrow),
            label: Text(context.l10n.resumeNow),
          ),
        ],
      ),
    ),
  );

  Widget _buildHeadphoneBlock(BuildContext context) => Center(
    child: ColorBlockedCard(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.headphones, size: 64),
          const SizedBox(height: 16),
          Text(
            context.l10n.connectHeadphones,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(context.l10n.connectHeadphonesBody, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          StatusChip(
            label: context.l10n.waitingForHeadphones,
            icon: Icons.volume_off_outlined,
          ),
        ],
      ),
    ),
  );
}
