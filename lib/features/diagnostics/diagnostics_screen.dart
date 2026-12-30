// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';

import 'package:flutter/services.dart';

import '../../core/persistence/app_preferences.dart';
import '../../platform/engine.dart';

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({required this.preferences, this.engine, super.key});
  final AppPreferences preferences;
  final Engine? engine;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  late final Engine _engine = widget.engine ?? Engine();
  EngineSnapshot? _snapshot;
  Map<Object?, Object?>? _nativeReport;
  List<String> _logs = const <String>[];
  StreamSubscription<Map<Object?, Object?>>? _events;
  Timer? _timer;
  String? _copyStatus;

  @override
  void initState() {
    super.initState();
    _events = _engine.eventStream.listen(
      (event) {
        // Level events arrive 20 times a second and change nothing here.
        if (event['eventType'] != 'level') _refresh();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Hams diagnostics event error: $error\n$stackTrace');
      },
    );
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    _events?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final snapshot = await _engine.snapshot();
      final report = await _engine.diagnosticsReport();
      final logs = await _engine.logs();
      if (mounted) {
        setState(() {
          _snapshot = snapshot;
          _nativeReport = report;
          _logs = logs;
        });
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Hams diagnostics refresh failed: $error\n$stackTrace');
      // The previously captured report remains useful while the engine is unavailable.
    }
  }

  Map<String, Object?> _report() => <String, Object?>{
    'state': _snapshot?.state ?? 'unavailable',
    'session': _snapshot?.sessionId ?? 'none',
    'listenerCount':
        _nativeReport?['listenerCount'] ?? _snapshot?.listenerCount ?? 0,
    'maxListeners':
        _nativeReport?['maxListeners'] ?? _snapshot?.maxListeners ?? 50,
    'networkReady':
        _nativeReport?['networkReady'] ?? _snapshot?.networkReady ?? false,
    'headphonesConnected':
        _nativeReport?['headphonesConnected'] ??
        _snapshot?.headphonesConnected ??
        false,
    'bufferDepthMs': _nativeReport?['bufferDepthMs'],
    'estimatedLatencyMs': _nativeReport?['estimatedLatencyMs'],
    'packetLossPercent': _nativeReport?['packetLossPercent'],
    'jitterMs': _nativeReport?['jitterMs'],
    'codec':
        _nativeReport?['codec'] ?? 'Opus 48 kHz mono, 32 kbps constrained VBR',
    'noiseReduction': widget.preferences.noiseReduction,
    'recentLog': _logs.length > 40 ? _logs.sublist(_logs.length - 40) : _logs,
  };

  Future<void> _copyReport() async {
    await Clipboard.setData(
      ClipboardData(
        text: const JsonEncoder.withIndent('  ').convert(_report()),
      ),
    );
    if (mounted) {
      setState(() => _copyStatus = context.l10n.reportCopied);
    }
  }

  /// Playback figures exist only while this phone is listening.
  String _metric(String key, String unit, {int digits = 0}) {
    final value = _nativeReport?[key];
    return value is num ? '${value.toStringAsFixed(digits)} $unit' : '—';
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.diagnosticsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _MetricCard(
            label: context.l10n.sessionLabel,
            value: snapshot?.state ?? context.l10n.unavailable,
          ),
          _MetricCard(
            label: context.l10n.listenersTitle,
            value:
                '${snapshot?.listenerCount ?? 0} / ${snapshot?.maxListeners ?? 50}',
          ),
          _MetricCard(
            label: context.l10n.packetLoss,
            value: _metric('packetLossPercent', '%', digits: 1),
          ),
          _MetricCard(
            label: context.l10n.jitter,
            value: _metric('jitterMs', 'ms'),
          ),
          _MetricCard(
            label: context.l10n.bufferedAudio,
            value: _metric('bufferDepthMs', 'ms'),
          ),
          _MetricCard(
            label: context.l10n.estimatedDelay,
            value: _metric('estimatedLatencyMs', 'ms'),
          ),
          _MetricCard(
            label: context.l10n.localInterfaces,
            value:
                '${(_nativeReport?['localAddresses'] as List?)?.length ?? 0}',
          ),
          ListTile(subtitle: Text(context.l10n.metricsHint)),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.connectionLog,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await _engine.clearLogs();
                          await _refresh();
                        },
                        child: Text(context.l10n.clear),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (_logs.isEmpty)
                    Text(context.l10n.noLogEntries)
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _logs.reversed
                              .take(60)
                              .map(
                                (line) => Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    line,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ListTile(
            title: Text(context.l10n.copyReport),
            subtitle: Text(_copyStatus ?? context.l10n.copyReportHint),
            leading: const Icon(Icons.copy_all_outlined),
            onTap: _copyReport,
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      title: Text(label),
      trailing: Text(value, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}
