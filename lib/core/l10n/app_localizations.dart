import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// Application title
  ///
  /// In en, this message translates to:
  /// **'Hams'**
  String get appTitle;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Every voice, heard clearly.'**
  String get aboutTagline;

  /// No description provided for @aboutVersionLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading version information…'**
  String get aboutVersionLoading;

  /// No description provided for @aboutVersionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Version information unavailable'**
  String get aboutVersionUnavailable;

  /// The installed Hams app version and build number
  ///
  /// In en, this message translates to:
  /// **'Version {version} (build {buildNumber})'**
  String aboutVersion(String version, String buildNumber);

  /// No description provided for @aboutPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Offline and private'**
  String get aboutPrivacyTitle;

  /// No description provided for @aboutPrivacySubtitle.
  ///
  /// In en, this message translates to:
  /// **'No accounts, ads, analytics, or recordings. Works over local Wi-Fi.'**
  String get aboutPrivacySubtitle;

  /// No description provided for @aboutSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get aboutSourceTitle;

  /// No description provided for @aboutSourceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'github.com/salimhabeshawi/Hams'**
  String get aboutSourceSubtitle;

  /// No description provided for @aboutSupportTitle.
  ///
  /// In en, this message translates to:
  /// **'Telegram support'**
  String get aboutSupportTitle;

  /// No description provided for @aboutSupportHandle.
  ///
  /// In en, this message translates to:
  /// **'@salimhaeshawi'**
  String get aboutSupportHandle;

  /// No description provided for @aboutLicenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Free and open source'**
  String get aboutLicenseTitle;

  /// No description provided for @aboutLicenseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'GPL-3.0-or-later'**
  String get aboutLicenseSubtitle;

  /// No description provided for @aboutLicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Licenses and acknowledgements'**
  String get aboutLicensesTitle;

  /// No description provided for @aboutLicensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Flutter and package licenses, plus native component notices'**
  String get aboutLicensesSubtitle;

  /// No description provided for @aboutLicenseDetails.
  ///
  /// In en, this message translates to:
  /// **'Hams is licensed under GPL-3.0-or-later. Native components include Oboe (Apache-2.0), libopus (BSD-3-Clause), and AndroidX/Kotlin (Apache-2.0).'**
  String get aboutLicenseDetails;

  /// No description provided for @aboutLinkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to open the link. Install a browser or compatible app and try again.'**
  String get aboutLinkUnavailable;

  /// No description provided for @hotspotDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn on your hotspot'**
  String get hotspotDialogTitle;

  /// No description provided for @hotspotDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Start your phone\'s hotspot so listeners can join. Hams will continue automatically when a local network is ready.'**
  String get hotspotDialogBody;

  /// No description provided for @openHotspotSettings.
  ///
  /// In en, this message translates to:
  /// **'Open hotspot settings'**
  String get openHotspotSettings;

  /// No description provided for @wifiDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect to the speaker\'s hotspot'**
  String get wifiDialogTitle;

  /// No description provided for @wifiDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Join the speaker\'s Wi-Fi network. Hams will continue automatically when Wi-Fi is connected.'**
  String get wifiDialogBody;

  /// No description provided for @openWifiSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Wi-Fi settings'**
  String get openWifiSettings;

  /// No description provided for @notNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get notNow;

  /// No description provided for @microphoneRationaleTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow the microphone'**
  String get microphoneRationaleTitle;

  /// No description provided for @microphoneRationaleBody.
  ///
  /// In en, this message translates to:
  /// **'Hams needs the microphone to stream your voice to listeners on your local network. Audio is never recorded or saved.'**
  String get microphoneRationaleBody;

  /// No description provided for @notificationsRationaleTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get notificationsRationaleTitle;

  /// No description provided for @notificationsRationaleBody.
  ///
  /// In en, this message translates to:
  /// **'A silent notification keeps your session running when Hams is in the background.'**
  String get notificationsRationaleBody;

  /// No description provided for @allow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get allow;

  /// No description provided for @permissionBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Permission blocked'**
  String get permissionBlockedTitle;

  /// No description provided for @permissionBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'Microphone access is blocked. Open app settings to allow it, then try again.'**
  String get permissionBlockedBody;

  /// No description provided for @openAppSettings.
  ///
  /// In en, this message translates to:
  /// **'Open app settings'**
  String get openAppSettings;

  /// No description provided for @continueAnyway.
  ///
  /// In en, this message translates to:
  /// **'Continue anyway'**
  String get continueAnyway;

  /// No description provided for @notificationsDeniedBanner.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off. Your session still runs, though background controls will not appear.'**
  String get notificationsDeniedBanner;

  /// No description provided for @micPermissionDeniedMessage.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission is required to stream your voice. Allow it in app settings, then retry.'**
  String get micPermissionDeniedMessage;

  /// No description provided for @micBusyMessage.
  ///
  /// In en, this message translates to:
  /// **'The microphone is busy or unavailable. Close other audio apps and retry.'**
  String get micBusyMessage;

  /// No description provided for @noNetworkMessage.
  ///
  /// In en, this message translates to:
  /// **'No local network or hotspot is active. Turn on your hotspot and retry.'**
  String get noNetworkMessage;

  /// No description provided for @portProblemMessage.
  ///
  /// In en, this message translates to:
  /// **'Local network ports could not be opened. Check your hotspot or Wi-Fi and retry.'**
  String get portProblemMessage;

  /// No description provided for @serviceFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'The background session service could not start. Retry while Hams is on screen.'**
  String get serviceFailedMessage;

  /// No description provided for @nativeErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'The audio engine could not be initialized. Retry.'**
  String get nativeErrorMessage;

  /// No description provided for @eventFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Session status could not be updated. Retry.'**
  String get eventFailedMessage;

  /// No description provided for @sessionUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Session unavailable'**
  String get sessionUnavailableTitle;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @unexpectedErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get unexpectedErrorTitle;

  /// No description provided for @unexpectedErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Hams hit an unexpected error and recovered safely. Tap Retry to continue.'**
  String get unexpectedErrorBody;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
