// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Hams';

  @override
  String get aboutTitle => 'About';

  @override
  String get aboutTagline => 'Every voice, heard clearly.';

  @override
  String get aboutVersionLoading => 'Loading version information…';

  @override
  String get aboutVersionUnavailable => 'Version information unavailable';

  @override
  String aboutVersion(String version, String buildNumber) {
    return 'Version $version (build $buildNumber)';
  }

  @override
  String get aboutPrivacyTitle => 'Offline and private';

  @override
  String get aboutPrivacySubtitle =>
      'No accounts, ads, analytics, or recordings. Works over local Wi-Fi.';

  @override
  String get aboutSourceTitle => 'Source code';

  @override
  String get aboutSourceSubtitle => 'github.com/salimhabeshawi/Hams';

  @override
  String get aboutSupportTitle => 'Telegram support';

  @override
  String get aboutSupportHandle => '@salimhaeshawi';

  @override
  String get aboutLicenseTitle => 'Free and open source';

  @override
  String get aboutLicenseSubtitle => 'GPL-3.0-or-later';

  @override
  String get aboutLicensesTitle => 'Licenses and acknowledgements';

  @override
  String get aboutLicensesSubtitle =>
      'Flutter and package licenses, plus native component notices';

  @override
  String get aboutLicenseDetails =>
      'Hams is licensed under GPL-3.0-or-later. Native components include Oboe (Apache-2.0), libopus (BSD-3-Clause), and AndroidX/Kotlin (Apache-2.0).';

  @override
  String get aboutLinkUnavailable =>
      'Unable to open the link. Install a browser or compatible app and try again.';

  @override
  String get hotspotDialogTitle => 'Turn on your hotspot';

  @override
  String get hotspotDialogBody =>
      'Start your phone\'s hotspot so listeners can join. Hams will continue automatically when a local network is ready.';

  @override
  String get openHotspotSettings => 'Open hotspot settings';

  @override
  String get wifiDialogTitle => 'Connect to the speaker\'s hotspot';

  @override
  String get wifiDialogBody =>
      'Join the speaker\'s Wi-Fi network. Hams will continue automatically when Wi-Fi is connected.';

  @override
  String get openWifiSettings => 'Open Wi-Fi settings';

  @override
  String get notNow => 'Not now';

  @override
  String get microphoneRationaleTitle => 'Allow the microphone';

  @override
  String get microphoneRationaleBody =>
      'Hams needs the microphone to stream your voice to listeners on your local network. Audio is never recorded or saved.';

  @override
  String get notificationsRationaleTitle => 'Allow notifications';

  @override
  String get notificationsRationaleBody =>
      'A silent notification keeps your session running when Hams is in the background.';

  @override
  String get allow => 'Allow';

  @override
  String get permissionBlockedTitle => 'Permission blocked';

  @override
  String get permissionBlockedBody =>
      'Microphone access is blocked. Open app settings to allow it, then try again.';

  @override
  String get openAppSettings => 'Open app settings';

  @override
  String get continueAnyway => 'Continue anyway';

  @override
  String get notificationsDeniedBanner =>
      'Notifications are off. Your session still runs, though background controls will not appear.';

  @override
  String get micPermissionDeniedMessage =>
      'Microphone permission is required to stream your voice. Allow it in app settings, then retry.';

  @override
  String get micBusyMessage =>
      'The microphone is busy or unavailable. Close other audio apps and retry.';

  @override
  String get noNetworkMessage =>
      'No local network or hotspot is active. Turn on your hotspot and retry.';

  @override
  String get portProblemMessage =>
      'Local network ports could not be opened. Check your hotspot or Wi-Fi and retry.';

  @override
  String get serviceFailedMessage =>
      'The background session service could not start. Retry while Hams is on screen.';

  @override
  String get nativeErrorMessage =>
      'The audio engine could not be initialized. Retry.';

  @override
  String get eventFailedMessage =>
      'Session status could not be updated. Retry.';

  @override
  String get sessionUnavailableTitle => 'Session unavailable';

  @override
  String get retry => 'Retry';

  @override
  String get unexpectedErrorTitle => 'Something went wrong';

  @override
  String get unexpectedErrorBody =>
      'Hams hit an unexpected error and recovered safely. Tap Retry to continue.';
}
