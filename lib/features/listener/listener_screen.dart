// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/persistence/app_preferences.dart';
import '../../core/ui/expressive_widgets.dart';
import '../../core/utils/adaptive.dart';
import '../../platform/engine.dart';

class ListenerScreen extends StatefulWidget {
  const ListenerScreen({required this.preferences, super.key});
  final AppPreferences preferences;

  @override
  State<ListenerScreen> createState() => _ListenerScreenState();
}

class _ListenerScreenState extends State<ListenerScreen>
    with WidgetsBindingObserver {
  final _engine = Engine();
  Timer? _timer;
  StreamSubscription<Map<Object?, Object?>>? _events;
  List<SpeakerAnnouncement> _speakers = <SpeakerAnnouncement>[];
  EngineSnapshot? _snapshot;
  double _audioLevel = 0;
  double _boost = 2;
  bool _refreshing = false;
  bool _safetyAcknowledged = false;
  bool _awaitingWifi = false;
  bool _wifiDialogOpen = false;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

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
        title: Text(_l10n.wifiDialogTitle),
        content: Text(_l10n.wifiDialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'later'),
            child: Text(_l10n.notNow),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: Text(_l10n.openWifiSettings),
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
      final inSession =
          _snapshot?.state == 'connected' ||
          _snapshot?.state == 'paused' ||
          _snapshot?.state == 'waiting_headphones' ||
          _snapshot?.state == 'reconnecting';
      if (!inSession) await _engine.discover();
      final speakers = await _engine.speakers();
      final snapshot = await _engine.snapshot();
      if (mounted) {
        setState(() {
          _speakers = speakers;
          _snapshot = snapshot;
          _audioLevel = snapshot.level ?? 0;
        });
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Hams listener refresh failed: $error\n$stackTrace');
      if (mounted) {
        setState(
          () => _snapshot = EngineSnapshot(
            state: 'error',
            reason: 'Nearby speakers are unavailable',
          ),
        );
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _connect(SpeakerAnnouncement speaker) async {
    final pin = speaker.pinRequired == true ? await _askPin() : null;
    if (speaker.pinRequired == true && pin == null) return;
    setState(() {
      _snapshot = EngineSnapshot(
        state: 'connecting',
        reason: speaker.name ?? 'Speaker',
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
    'timeout' => 'The speaker did not answer in time.',
    'wrong_pin' => 'That PIN was not correct.',
    'locked' => 'Too many attempts. Wait a minute and try again.',
    'blocked' => 'This speaker is not accepting your request.',
    'full' => 'This session is full.',
    'declined' || 'removed' => 'The speaker declined the request.',
    'ended' => 'The speaker ended the session.',
    'unreachable' => 'The speaker could not be reached.',
    'network_lost' => 'Wi-Fi was lost. Reconnecting when it returns.',
    'reconnect_timeout' =>
      'Reconnection timed out. Choose the speaker and retry.',
    'decrypt_failed' =>
      'An audio packet could not be verified and was dropped.',
    'audio_failed' => 'Audio could not start. Reconnect and try again.',
    'event_failed' => 'The session status could not be updated. Retry.',
    'handshake_failed' => 'The connection could not be verified. Retry.',
    'microphone_permission' => 'Microphone permission is required.',
    _ => 'Something went wrong. Please try again.',
  };

  bool get _busy =>
      _snapshot?.state == 'connecting' || _snapshot?.state == 'pending';

  bool get _inSession =>
      _snapshot?.state == 'connected' ||
      _snapshot?.state == 'paused' ||
      _snapshot?.state == 'waiting_headphones' ||
      _snapshot?.state == 'reconnecting';

  Future<String?> _askPin() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enter PIN'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 6,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Session PIN'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Continue'),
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
      appBar: AppBar(
        title: const Text('Listen'),
        actions: [
          IconButton(
            onPressed: _refresh,
            tooltip: 'Refresh speakers',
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
                              ? 'Waiting for the speaker'
                              : 'Connecting')
                        : 'Could not connect',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _busy
                        ? (status == 'pending'
                              ? 'The speaker will accept or decline shortly.'
                              : 'Reaching the speaker…')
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
                          child: const Text('Cancel'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          Text(
            'Nearby speakers',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (_speakers.isEmpty)
            ExpressiveEmptyState(
              title: _snapshot?.state == 'error'
                  ? 'Could not search'
                  : 'No speakers found',
              message:
                  _snapshot?.reason ??
                  'Make sure you are on the speaker’s hotspot.',
              icon: Icons.wifi_find_rounded,
              action: FilledButton.tonalIcon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ),
          ..._speakers.map(
            (speaker) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: AvatarBadge(
                    name: speaker.name ?? 'Speaker',
                    seed: (speaker.deviceId ?? '').hashCode,
                    size: 52,
                  ),
                  title: Text(speaker.name ?? 'Speaker'),
                  subtitle: Text(speaker.title ?? 'Live session'),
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
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Reconnecting to the speaker'),
              SizedBox(height: 8),
              Text('Keep Wi-Fi connected. Hams will retry automatically.'),
            ],
          ),
        ),
      );
    }
    final headphones = _snapshot?.headphonesConnected == true;
    if (!headphones) return _buildHeadphoneBlock(context);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        ColorBlockedCard(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Column(
            children: [
              AvatarBadge(
                name: _snapshot?.speakerName ?? 'Speaker',
                seed: (_snapshot?.sessionId ?? '').hashCode,
              ),
              const SizedBox(height: 12),
              Text(
                _snapshot?.speakerName ?? 'Connected',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(_snapshot?.title ?? 'Live session'),
              const SizedBox(height: 12),
              StatusChip(
                label: _snapshot?.state == 'paused' ? 'Speaker paused' : 'Live',
                icon: _snapshot?.state == 'paused'
                    ? Icons.pause_circle_outline
                    : Icons.graphic_eq,
              ),
              const SizedBox(height: 12),
              LevelBlob(level: _audioLevel, label: 'Speaker audio level'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Boost ${(_boost * 100).round()}%',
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
                _showSafetyDialog();
              }
            },
          ),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text('100%'), Text('200%'), Text('300%'), Text('400%')],
        ),
        const SizedBox(height: 12),
        const StatusChip(
          label: 'Hearing safety: boost carefully',
          icon: Icons.hearing,
        ),
        const SizedBox(height: 20),
        FilledButton.tonalIcon(
          onPressed: () async {
            await _engine.cancelConnection();
            await _refresh();
          },
          icon: const Icon(Icons.link_off),
          label: const Text('Disconnect'),
        ),
      ],
    );
  }

  Future<void> _showSafetyDialog() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Protect your hearing'),
        content: const Text(
          'Boost above 300% can be very loud. Keep the volume comfortable '
          'and lower it if it feels harsh.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      setState(() => _safetyAcknowledged = true);
    }
  }

  Widget _buildHeadphoneBlock(BuildContext context) => Center(
    child: ColorBlockedCard(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.headphones, size: 64),
          const SizedBox(height: 16),
          Text(
            'Connect headphones',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Audio is silenced until allowed headphones are connected.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          const StatusChip(
            label: 'Waiting for headphones',
            icon: Icons.volume_off_outlined,
          ),
        ],
      ),
    ),
  );
}
