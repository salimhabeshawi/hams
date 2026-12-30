// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';

import 'package:go_router/go_router.dart';

import '../../core/identity/name_generator.dart';
import '../../core/persistence/app_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/expressive_widgets.dart';
import '../../platform/engine.dart';

import 'package:flutter/services.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    required this.preferences,
    required this.onThemeChanged,
    super.key,
  });
  final AppPreferences preferences;
  final VoidCallback onThemeChanged;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String name = widget.preferences.deviceName;
  late AppThemeMode mode = widget.preferences.themeMode;
  late bool amoled = widget.preferences.amoled;
  late bool haptics = widget.preferences.haptics;
  late bool keepScreenOn = widget.preferences.keepScreenOn;
  late bool noiseReduction = widget.preferences.noiseReduction;
  late bool questionSound = widget.preferences.questionSound;
  late bool questionVibration = widget.preferences.questionVibration;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.settingsTitle)),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          context.l10n.appearance,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: ThemeSeed.values
              .map(
                (s) => Semantics(
                  label: s.label,
                  button: true,
                  child: InkWell(
                    onTap: () async {
                      await widget.preferences.setThemeSeed(s);
                      widget.onThemeChanged();
                      setState(() {});
                    },
                    child: CircleAvatar(
                      radius: 22,
                      backgroundColor: s.color,
                      child: widget.preferences.themeSeed == s
                          ? const Icon(Icons.check, color: Colors.white)
                          : null,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            ConnectedChoice(
              value: AppThemeMode.light,
              groupValue: mode,
              label: context.l10n.themeLight,
              onChanged: _setMode,
            ),
            const SizedBox(width: 8),
            ConnectedChoice(
              value: AppThemeMode.system,
              groupValue: mode,
              label: context.l10n.themeSystem,
              onChanged: _setMode,
            ),
            const SizedBox(width: 8),
            ConnectedChoice(
              value: AppThemeMode.dark,
              groupValue: mode,
              label: context.l10n.themeDark,
              onChanged: _setMode,
            ),
          ],
        ),
        SwitchListTile(
          title: Text(context.l10n.amoledTitle),
          subtitle: Text(context.l10n.amoledBody),
          value: amoled && mode == AppThemeMode.dark,
          onChanged: mode == AppThemeMode.dark
              ? (v) async {
                  await widget.preferences.setAmoled(v);
                  setState(() => amoled = v);
                  widget.onThemeChanged();
                }
              : null,
        ),
        SwitchListTile(
          title: Text(context.l10n.keepScreenOn),
          value: keepScreenOn,
          onChanged: (v) async {
            await widget.preferences.setKeepScreenOn(v);
            setState(() => keepScreenOn = v);
          },
        ),
        const Divider(height: 32),
        Text(
          context.l10n.audioSection,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        SwitchListTile(
          title: Text(context.l10n.noiseReduction),
          subtitle: Text(context.l10n.noiseReductionBody),
          value: noiseReduction,
          onChanged: (value) async {
            await widget.preferences.setNoiseReduction(value);
            await const MethodChannel('hams/settings').invokeMethod<void>(
              'setNoiseReduction',
              <String, Object>{'enabled': value},
            );
            if (mounted) setState(() => noiseReduction = value);
          },
        ),
        ListTile(
          title: Text(context.l10n.diagnosticsTitle),
          subtitle: Text(context.l10n.diagnosticsSubtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/diagnostics'),
        ),
        const Divider(height: 32),
        Text(
          context.l10n.deviceSection,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        ListTile(
          leading: AvatarBadge(
            name: name,
            seed: widget.preferences.deviceId.hashCode,
            size: 48,
          ),
          title: Text(name),
          subtitle: Text(context.l10n.deviceNameHint),
          trailing: IconButton(
            tooltip: context.l10n.rename,
            icon: const Icon(Icons.edit),
            onPressed: _rename,
          ),
        ),
        TextButton.icon(
          onPressed: () async {
            final generated = NameGenerator().generate();
            await widget.preferences.setDeviceName(generated);
            setState(() => name = generated);
          },
          icon: const Icon(Icons.shuffle),
          label: Text(context.l10n.surpriseMe),
        ),
        const Divider(height: 32),
        Text(
          context.l10n.feedbackSection,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        SwitchListTile(
          title: Text(context.l10n.haptics),
          value: haptics,
          onChanged: (v) async {
            await widget.preferences.setHaptics(v);
            setState(() => haptics = v);
          },
        ),
        const Divider(height: 32),
        Text(
          context.l10n.questionsTitle,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        SwitchListTile(
          title: Text(context.l10n.questionSound),
          subtitle: Text(context.l10n.questionSoundBody),
          value: questionSound,
          onChanged: (value) async {
            await widget.preferences.setQuestionSound(value);
            setState(() => questionSound = value);
            await _applyQuestionAlerts();
          },
        ),
        SwitchListTile(
          title: Text(context.l10n.questionVibration),
          value: questionVibration,
          onChanged: (value) async {
            await widget.preferences.setQuestionVibration(value);
            setState(() => questionVibration = value);
            await _applyQuestionAlerts();
          },
        ),
        const Divider(height: 32),
        Text(
          context.l10n.trustedListeners,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (widget.preferences.trustedListeners.isEmpty)
          ListTile(
            title: Text(context.l10n.noTrustedTitle),
            subtitle: Text(context.l10n.noTrustedBody),
          )
        else
          for (final listener in widget.preferences.trustedListeners)
            ListTile(
              leading: AvatarBadge(
                name: listener.name,
                seed: listener.deviceId.hashCode,
                size: 44,
              ),
              title: Text(listener.name),
              trailing: IconButton(
                tooltip: context.l10n.stopTrusting,
                icon: const Icon(Icons.close),
                onPressed: () => _untrust(listener),
              ),
            ),
        const Divider(height: 32),
        ListTile(
          title: Text(context.l10n.aboutTitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/about'),
        ),
        ListTile(
          title: Text(context.l10n.keepRunningTitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/help'),
        ),
      ],
    ),
  );
  Future<void> _setMode(AppThemeMode value) async {
    await widget.preferences.setThemeMode(value);
    setState(() => mode = value);
    widget.onThemeChanged();
  }

  Future<void> _applyQuestionAlerts() async {
    try {
      await Engine().setQuestionAlerts(
        sound: questionSound,
        vibration: questionVibration,
      );
    } on PlatformException catch (error) {
      debugPrint('Hams question alerts failed: ${error.code}');
    }
  }

  Future<void> _untrust(TrustedListener listener) async {
    await widget.preferences.untrustListener(listener.deviceId);
    if (mounted) setState(() {});
    try {
      await Engine().setTrusted(listener.deviceId, false);
    } on PlatformException catch (error) {
      debugPrint('Hams untrust failed: ${error.code}');
    }
  }

  Future<void> _rename() async {
    final controller = TextEditingController(text: name);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.l10n.renameDevice),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 24,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(context.l10n.save),
          ),
        ],
      ),
    );
    if (result == null) return;
    final error = NameValidator.validate(result);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message(context))));
      return;
    }
    await widget.preferences.setDeviceName(result);
    if (mounted) setState(() => name = NameValidator.normalize(result));
  }
}
