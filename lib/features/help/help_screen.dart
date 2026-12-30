// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';

import 'package:flutter/services.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _platform = MethodChannel('hams/settings');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.keepRunningTitle)),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          context.l10n.keepRunningTitle,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(context.l10n.helpIntro),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () =>
              _platform.invokeMethod<void>('openBatteryOptimization'),
          icon: const Icon(Icons.battery_saver_outlined),
          label: Text(context.l10n.helpOpenBattery),
        ),
        const SizedBox(height: 16),
        _HelpSection(
          title: context.l10n.helpBatteryTitle,
          body: context.l10n.helpBatteryBody,
        ),
        _HelpSection(
          title: context.l10n.helpPhonesTitle,
          body: context.l10n.helpPhonesBody,
        ),
        _HelpSection(
          title: context.l10n.helpHotspotTitle,
          body: context.l10n.helpHotspotBody,
        ),
        _HelpSection(
          title: context.l10n.helpCallsTitle,
          body: context.l10n.helpCallsBody,
        ),
      ],
    ),
  );
}

class _HelpSection extends StatelessWidget {
  const _HelpSection({required this.title, required this.body});
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(body),
        ],
      ),
    ),
  );
}
