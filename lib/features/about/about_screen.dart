// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/l10n/app_localizations.dart';
import '../../platform/engine.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static const _repositoryUrl = 'https://github.com/salimhabeshawi/Hams';
  static const _telegramUrl = 'https://t.me/salimhabeshawi';

  late final Future<PackageInfo> _packageInfo;

  @override
  void initState() {
    super.initState();
    _packageInfo = PackageInfo.fromPlatform();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.aboutTitle)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Icon(
                  Icons.waves,
                  size: 56,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.appTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(l10n.aboutTagline, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FutureBuilder<PackageInfo>(
            future: _packageInfo,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  l10n.aboutVersionUnavailable,
                  textAlign: TextAlign.center,
                );
              }
              final info = snapshot.data;
              if (info == null) {
                return Text(
                  l10n.aboutVersionLoading,
                  textAlign: TextAlign.center,
                );
              }
              return Text(
                l10n.aboutVersion(info.version, info.buildNumber),
                textAlign: TextAlign.center,
              );
            },
          ),
          const SizedBox(height: 24),
          ListTile(
            leading: const Icon(Icons.public),
            title: Text(l10n.aboutPrivacyTitle),
            subtitle: Text(l10n.aboutPrivacySubtitle),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: Text(l10n.aboutSourceTitle),
            subtitle: Text(l10n.aboutSourceSubtitle),
            trailing: const Icon(Icons.open_in_new),
            onTap: () =>
                _openLink(context, _repositoryUrl, l10n.aboutLinkUnavailable),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent),
            title: Text(l10n.aboutSupportTitle),
            subtitle: Text(l10n.aboutSupportHandle),
            trailing: const Icon(Icons.open_in_new),
            onTap: () =>
                _openLink(context, _telegramUrl, l10n.aboutLinkUnavailable),
          ),
          ListTile(
            leading: const Icon(Icons.volunteer_activism),
            title: Text(l10n.aboutLicenseTitle),
            subtitle: Text(l10n.aboutLicenseSubtitle),
          ),
          ListTile(
            leading: const Icon(Icons.article_outlined),
            title: Text(l10n.aboutLicensesTitle),
            subtitle: Text(l10n.aboutLicensesSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(
              context: context,
              applicationName: l10n.appTitle,
              applicationLegalese: l10n.aboutLicenseDetails,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openLink(
    BuildContext context,
    String url,
    String errorMessage,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Engine().openExternalUrl(url);
    } on PlatformException {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(errorMessage)));
    } on MissingPluginException {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(errorMessage)));
    }
  }
}
