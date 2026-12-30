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
  /// **'@salimhabeshawi'**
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

  /// No description provided for @keepRunningTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep Hams running'**
  String get keepRunningTitle;

  /// No description provided for @helpIntro.
  ///
  /// In en, this message translates to:
  /// **'For reliable sessions with the screen off, allow Hams to run in the background. Hams works offline and does not need internet access.'**
  String get helpIntro;

  /// No description provided for @helpOpenBattery.
  ///
  /// In en, this message translates to:
  /// **'Open battery settings'**
  String get helpOpenBattery;

  /// No description provided for @helpBatteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Battery and background access'**
  String get helpBatteryTitle;

  /// No description provided for @helpBatteryBody.
  ///
  /// In en, this message translates to:
  /// **'Turn off battery optimization for Hams. If your phone offers an Auto-start, Background activity, or Unrestricted battery option, enable it for Hams.'**
  String get helpBatteryBody;

  /// No description provided for @helpPhonesTitle.
  ///
  /// In en, this message translates to:
  /// **'Phone-specific tips'**
  String get helpPhonesTitle;

  /// No description provided for @helpPhonesBody.
  ///
  /// In en, this message translates to:
  /// **'Samsung: allow background usage. Xiaomi, Redmi, and POCO: enable Auto-start and set Battery to No restrictions. Tecno, Infinix, and itel: allow Auto-start and background activity. Oppo, Realme, and OnePlus: allow Auto-launch and set Battery to Unrestricted. Vivo: allow Auto-start and high background power use. Huawei and Honor: enable Auto-launch and remove Hams from protected-app restrictions. Google Pixel and Motorola: choose Unrestricted battery usage.'**
  String get helpPhonesBody;

  /// No description provided for @helpHotspotTitle.
  ///
  /// In en, this message translates to:
  /// **'Hotspot tips'**
  String get helpHotspotTitle;

  /// No description provided for @helpHotspotBody.
  ///
  /// In en, this message translates to:
  /// **'Disable the hotspot auto-off timer. If a phone cannot find the hotspot, set its band to 2.4 GHz or enable Extended compatibility. If Android asks whether to stay connected without internet, choose Yes. Turn off VPN apps while connecting.'**
  String get helpHotspotBody;

  /// No description provided for @helpCallsTitle.
  ///
  /// In en, this message translates to:
  /// **'Phone calls'**
  String get helpCallsTitle;

  /// No description provided for @helpCallsBody.
  ///
  /// In en, this message translates to:
  /// **'A call temporarily pauses audio. Audio resumes when the call ends; listeners can tap the resume control if automatic resume is unavailable.'**
  String get helpCallsBody;

  /// No description provided for @sessionStartFailed.
  ///
  /// In en, this message translates to:
  /// **'The session could not start. Retry.'**
  String get sessionStartFailed;

  /// No description provided for @speak.
  ///
  /// In en, this message translates to:
  /// **'Speak'**
  String get speak;

  /// No description provided for @speakSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Share your voice with listeners'**
  String get speakSubtitle;

  /// No description provided for @listen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get listen;

  /// No description provided for @listenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Hear a nearby speaker'**
  String get listenSubtitle;

  /// No description provided for @liveSession.
  ///
  /// In en, this message translates to:
  /// **'Live session'**
  String get liveSession;

  /// No description provided for @readyToSpeak.
  ///
  /// In en, this message translates to:
  /// **'Ready to speak'**
  String get readyToSpeak;

  /// No description provided for @networkNotReady.
  ///
  /// In en, this message translates to:
  /// **'Network not ready'**
  String get networkNotReady;

  /// No description provided for @networkReady.
  ///
  /// In en, this message translates to:
  /// **'Local network ready'**
  String get networkReady;

  /// No description provided for @sessionTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Session title'**
  String get sessionTitleLabel;

  /// No description provided for @usePin.
  ///
  /// In en, this message translates to:
  /// **'Use a PIN'**
  String get usePin;

  /// No description provided for @pinLabel.
  ///
  /// In en, this message translates to:
  /// **'4–6 digit PIN'**
  String get pinLabel;

  /// No description provided for @pinError.
  ///
  /// In en, this message translates to:
  /// **'Use 4 to 6 digits.'**
  String get pinError;

  /// No description provided for @autoAccept.
  ///
  /// In en, this message translates to:
  /// **'Auto-accept requests'**
  String get autoAccept;

  /// No description provided for @goLive.
  ///
  /// In en, this message translates to:
  /// **'Go live'**
  String get goLive;

  /// No description provided for @starting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get starting;

  /// No description provided for @microphoneLevel.
  ///
  /// In en, this message translates to:
  /// **'Microphone level'**
  String get microphoneLevel;

  /// No description provided for @paused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get paused;

  /// No description provided for @streamingLocally.
  ///
  /// In en, this message translates to:
  /// **'Streaming locally'**
  String get streamingLocally;

  /// No description provided for @mute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get unmute;

  /// No description provided for @pushToTalk.
  ///
  /// In en, this message translates to:
  /// **'Push to talk'**
  String get pushToTalk;

  /// No description provided for @talking.
  ///
  /// In en, this message translates to:
  /// **'Talking'**
  String get talking;

  /// No description provided for @holdToTalk.
  ///
  /// In en, this message translates to:
  /// **'Hold to talk'**
  String get holdToTalk;

  /// No description provided for @endSession.
  ///
  /// In en, this message translates to:
  /// **'End session'**
  String get endSession;

  /// No description provided for @endSessionTitle.
  ///
  /// In en, this message translates to:
  /// **'End this session?'**
  String get endSessionTitle;

  /// No description provided for @endSessionBody.
  ///
  /// In en, this message translates to:
  /// **'Everyone listening will be disconnected.'**
  String get endSessionBody;

  /// No description provided for @requestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get requestsTitle;

  /// No description provided for @noRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'No requests yet'**
  String get noRequestsTitle;

  /// No description provided for @noRequestsBody.
  ///
  /// In en, this message translates to:
  /// **'New connection requests will appear here.'**
  String get noRequestsBody;

  /// No description provided for @listenerFallbackName.
  ///
  /// In en, this message translates to:
  /// **'Listener'**
  String get listenerFallbackName;

  /// No description provided for @decline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get decline;

  /// No description provided for @accept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get accept;

  /// No description provided for @alwaysAllow.
  ///
  /// In en, this message translates to:
  /// **'Always allow'**
  String get alwaysAllow;

  /// No description provided for @removeListener.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeListener;

  /// No description provided for @blockListener.
  ///
  /// In en, this message translates to:
  /// **'Block for this session'**
  String get blockListener;

  /// No description provided for @listenerOptions.
  ///
  /// In en, this message translates to:
  /// **'Listener options'**
  String get listenerOptions;

  /// No description provided for @listenersTitle.
  ///
  /// In en, this message translates to:
  /// **'Listeners'**
  String get listenersTitle;

  /// No description provided for @noListenersTitle.
  ///
  /// In en, this message translates to:
  /// **'No listeners connected'**
  String get noListenersTitle;

  /// No description provided for @noListenersBody.
  ///
  /// In en, this message translates to:
  /// **'When someone connects, their status will appear here.'**
  String get noListenersBody;

  /// No description provided for @statusListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get statusListening;

  /// No description provided for @statusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get statusConnected;

  /// No description provided for @waitingForHeadphones.
  ///
  /// In en, this message translates to:
  /// **'Waiting for headphones'**
  String get waitingForHeadphones;

  /// No description provided for @onboardingWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Hams'**
  String get onboardingWelcomeTitle;

  /// No description provided for @onboardingWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Clear voice communication that works offline.'**
  String get onboardingWelcomeBody;

  /// No description provided for @onboardingHeadphonesTitle.
  ///
  /// In en, this message translates to:
  /// **'Headphones matter'**
  String get onboardingHeadphonesTitle;

  /// No description provided for @onboardingHeadphonesBody.
  ///
  /// In en, this message translates to:
  /// **'Listeners always use headphones to protect privacy and comfort.'**
  String get onboardingHeadphonesBody;

  /// No description provided for @onboardingConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect locally'**
  String get onboardingConnectTitle;

  /// No description provided for @onboardingConnectBody.
  ///
  /// In en, this message translates to:
  /// **'Join the speaker’s hotspot. Hams does not need the internet.'**
  String get onboardingConnectBody;

  /// No description provided for @onboardingNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Your device name'**
  String get onboardingNameTitle;

  /// No description provided for @onboardingNameBody.
  ///
  /// In en, this message translates to:
  /// **'Choose a friendly name others can see.'**
  String get onboardingNameBody;

  /// No description provided for @onboardingReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready when you are'**
  String get onboardingReadyTitle;

  /// No description provided for @onboardingReadyBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a role and start a session.'**
  String get onboardingReadyBody;

  /// No description provided for @skip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skip;

  /// No description provided for @getStarted.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get getStarted;

  /// No description provided for @continueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueAction;

  /// No description provided for @deviceName.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get deviceName;

  /// No description provided for @surpriseMe.
  ///
  /// In en, this message translates to:
  /// **'Surprise me'**
  String get surpriseMe;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @helpTitle.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get helpTitle;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @chooseRole.
  ///
  /// In en, this message translates to:
  /// **'Choose your role'**
  String get chooseRole;

  /// No description provided for @nameLengthError.
  ///
  /// In en, this message translates to:
  /// **'Name must be 2–24 characters.'**
  String get nameLengthError;

  /// No description provided for @nameCharactersError.
  ///
  /// In en, this message translates to:
  /// **'Use letters, numbers, spaces, hyphens, or apostrophes.'**
  String get nameCharactersError;

  /// No description provided for @nameUnfriendlyError.
  ///
  /// In en, this message translates to:
  /// **'Please choose a friendly name.'**
  String get nameUnfriendlyError;

  /// No description provided for @speakerFallbackName.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get speakerFallbackName;

  /// No description provided for @reasonTimeout.
  ///
  /// In en, this message translates to:
  /// **'The speaker did not answer in time.'**
  String get reasonTimeout;

  /// No description provided for @reasonWrongPin.
  ///
  /// In en, this message translates to:
  /// **'That PIN was not correct.'**
  String get reasonWrongPin;

  /// No description provided for @reasonLocked.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Wait a minute and try again.'**
  String get reasonLocked;

  /// No description provided for @reasonBlocked.
  ///
  /// In en, this message translates to:
  /// **'This speaker is not accepting your request.'**
  String get reasonBlocked;

  /// No description provided for @reasonFull.
  ///
  /// In en, this message translates to:
  /// **'This session is full.'**
  String get reasonFull;

  /// No description provided for @reasonDeclined.
  ///
  /// In en, this message translates to:
  /// **'The speaker declined the request.'**
  String get reasonDeclined;

  /// No description provided for @reasonEnded.
  ///
  /// In en, this message translates to:
  /// **'The speaker ended the session.'**
  String get reasonEnded;

  /// No description provided for @reasonUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The speaker could not be reached.'**
  String get reasonUnreachable;

  /// No description provided for @reasonNetworkLost.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi was lost. Reconnecting when it returns.'**
  String get reasonNetworkLost;

  /// No description provided for @reasonReconnectTimeout.
  ///
  /// In en, this message translates to:
  /// **'Reconnection timed out. Choose the speaker and retry.'**
  String get reasonReconnectTimeout;

  /// No description provided for @reasonDecryptFailed.
  ///
  /// In en, this message translates to:
  /// **'An audio packet could not be verified and was dropped.'**
  String get reasonDecryptFailed;

  /// No description provided for @reasonAudioFailed.
  ///
  /// In en, this message translates to:
  /// **'Audio could not start. Reconnect and try again.'**
  String get reasonAudioFailed;

  /// No description provided for @reasonEventFailed.
  ///
  /// In en, this message translates to:
  /// **'The session status could not be updated. Retry.'**
  String get reasonEventFailed;

  /// No description provided for @reasonHandshakeFailed.
  ///
  /// In en, this message translates to:
  /// **'The connection could not be verified. Retry.'**
  String get reasonHandshakeFailed;

  /// No description provided for @reasonSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Nearby speakers are unavailable.'**
  String get reasonSearchFailed;

  /// No description provided for @reasonUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get reasonUnknown;

  /// No description provided for @enterPin.
  ///
  /// In en, this message translates to:
  /// **'Enter PIN'**
  String get enterPin;

  /// No description provided for @sessionPin.
  ///
  /// In en, this message translates to:
  /// **'Session PIN'**
  String get sessionPin;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @refreshSpeakers.
  ///
  /// In en, this message translates to:
  /// **'Refresh speakers'**
  String get refreshSpeakers;

  /// No description provided for @waitingForSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the speaker'**
  String get waitingForSpeaker;

  /// No description provided for @connecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get connecting;

  /// No description provided for @couldNotConnect.
  ///
  /// In en, this message translates to:
  /// **'Could not connect'**
  String get couldNotConnect;

  /// No description provided for @pendingBody.
  ///
  /// In en, this message translates to:
  /// **'The speaker will accept or decline shortly.'**
  String get pendingBody;

  /// No description provided for @connectingBody.
  ///
  /// In en, this message translates to:
  /// **'Reaching the speaker…'**
  String get connectingBody;

  /// No description provided for @nearbySpeakers.
  ///
  /// In en, this message translates to:
  /// **'Nearby speakers'**
  String get nearbySpeakers;

  /// No description provided for @couldNotSearch.
  ///
  /// In en, this message translates to:
  /// **'Could not search'**
  String get couldNotSearch;

  /// No description provided for @noSpeakersTitle.
  ///
  /// In en, this message translates to:
  /// **'No speakers found'**
  String get noSpeakersTitle;

  /// No description provided for @noSpeakersBody.
  ///
  /// In en, this message translates to:
  /// **'Make sure you are on the speaker’s hotspot.'**
  String get noSpeakersBody;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @reconnectingTitle.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting to the speaker'**
  String get reconnectingTitle;

  /// No description provided for @reconnectingBody.
  ///
  /// In en, this message translates to:
  /// **'Keep Wi-Fi connected. Hams will retry automatically.'**
  String get reconnectingBody;

  /// No description provided for @speakerPaused.
  ///
  /// In en, this message translates to:
  /// **'Speaker paused'**
  String get speakerPaused;

  /// No description provided for @live.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get live;

  /// No description provided for @speakerLevel.
  ///
  /// In en, this message translates to:
  /// **'Speaker audio level'**
  String get speakerLevel;

  /// No description provided for @hearingSafety.
  ///
  /// In en, this message translates to:
  /// **'Hearing safety: boost carefully'**
  String get hearingSafety;

  /// No description provided for @disconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get disconnect;

  /// No description provided for @hearingTitle.
  ///
  /// In en, this message translates to:
  /// **'Protect your hearing'**
  String get hearingTitle;

  /// No description provided for @hearingBody.
  ///
  /// In en, this message translates to:
  /// **'Boost above 300% can be very loud. Keep the volume comfortable and lower it if it feels harsh.'**
  String get hearingBody;

  /// No description provided for @gotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get gotIt;

  /// No description provided for @interruptedTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio paused'**
  String get interruptedTitle;

  /// No description provided for @interruptedBody.
  ///
  /// In en, this message translates to:
  /// **'A call or another app is using audio. Hams resumes by itself when it can.'**
  String get interruptedBody;

  /// No description provided for @resumeNow.
  ///
  /// In en, this message translates to:
  /// **'Resume now'**
  String get resumeNow;

  /// No description provided for @connectHeadphones.
  ///
  /// In en, this message translates to:
  /// **'Connect headphones'**
  String get connectHeadphones;

  /// No description provided for @connectHeadphonesBody.
  ///
  /// In en, this message translates to:
  /// **'Audio is silenced until allowed headphones are connected.'**
  String get connectHeadphonesBody;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @amoledTitle.
  ///
  /// In en, this message translates to:
  /// **'AMOLED black'**
  String get amoledTitle;

  /// No description provided for @amoledBody.
  ///
  /// In en, this message translates to:
  /// **'Use pure black surfaces in dark mode'**
  String get amoledBody;

  /// No description provided for @keepScreenOn.
  ///
  /// In en, this message translates to:
  /// **'Keep screen on during sessions'**
  String get keepScreenOn;

  /// No description provided for @audioSection.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get audioSection;

  /// No description provided for @noiseReduction.
  ///
  /// In en, this message translates to:
  /// **'Noise reduction'**
  String get noiseReduction;

  /// No description provided for @noiseReductionBody.
  ///
  /// In en, this message translates to:
  /// **'Reduces steady background noise. Off by default.'**
  String get noiseReductionBody;

  /// No description provided for @diagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnosticsTitle;

  /// No description provided for @diagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Session health and connection log'**
  String get diagnosticsSubtitle;

  /// No description provided for @deviceSection.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get deviceSection;

  /// No description provided for @deviceNameHint.
  ///
  /// In en, this message translates to:
  /// **'Shown to nearby participants'**
  String get deviceNameHint;

  /// No description provided for @feedbackSection.
  ///
  /// In en, this message translates to:
  /// **'Feedback'**
  String get feedbackSection;

  /// No description provided for @haptics.
  ///
  /// In en, this message translates to:
  /// **'Haptics'**
  String get haptics;

  /// No description provided for @trustedListeners.
  ///
  /// In en, this message translates to:
  /// **'Trusted listeners'**
  String get trustedListeners;

  /// No description provided for @noTrustedTitle.
  ///
  /// In en, this message translates to:
  /// **'No trusted listeners yet'**
  String get noTrustedTitle;

  /// No description provided for @noTrustedBody.
  ///
  /// In en, this message translates to:
  /// **'Choose Always allow for a listener and they can join your sessions without asking.'**
  String get noTrustedBody;

  /// No description provided for @stopTrusting.
  ///
  /// In en, this message translates to:
  /// **'Stop trusting this listener'**
  String get stopTrusting;

  /// No description provided for @renameDevice.
  ///
  /// In en, this message translates to:
  /// **'Rename device'**
  String get renameDevice;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @preferencesFailed.
  ///
  /// In en, this message translates to:
  /// **'Hams could not load preferences. Tap Retry to continue.'**
  String get preferencesFailed;

  /// No description provided for @audioLevel.
  ///
  /// In en, this message translates to:
  /// **'Audio level'**
  String get audioLevel;

  /// No description provided for @reportCopied.
  ///
  /// In en, this message translates to:
  /// **'Report copied without personal data'**
  String get reportCopied;

  /// No description provided for @sessionLabel.
  ///
  /// In en, this message translates to:
  /// **'Session'**
  String get sessionLabel;

  /// No description provided for @unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get unavailable;

  /// No description provided for @packetLoss.
  ///
  /// In en, this message translates to:
  /// **'Packet loss'**
  String get packetLoss;

  /// No description provided for @jitter.
  ///
  /// In en, this message translates to:
  /// **'Jitter'**
  String get jitter;

  /// No description provided for @bufferedAudio.
  ///
  /// In en, this message translates to:
  /// **'Buffered audio'**
  String get bufferedAudio;

  /// No description provided for @estimatedDelay.
  ///
  /// In en, this message translates to:
  /// **'Estimated delay'**
  String get estimatedDelay;

  /// No description provided for @localInterfaces.
  ///
  /// In en, this message translates to:
  /// **'Local interfaces'**
  String get localInterfaces;

  /// No description provided for @metricsHint.
  ///
  /// In en, this message translates to:
  /// **'Loss, jitter and delay are measured while this phone is listening. Headphones can add their own delay.'**
  String get metricsHint;

  /// No description provided for @connectionLog.
  ///
  /// In en, this message translates to:
  /// **'Connection log'**
  String get connectionLog;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @noLogEntries.
  ///
  /// In en, this message translates to:
  /// **'No entries yet.'**
  String get noLogEntries;

  /// No description provided for @copyReport.
  ///
  /// In en, this message translates to:
  /// **'Copy report'**
  String get copyReport;

  /// No description provided for @copyReportHint.
  ///
  /// In en, this message translates to:
  /// **'Names and device identifiers are excluded'**
  String get copyReportHint;

  /// No description provided for @sessionDuration.
  ///
  /// In en, this message translates to:
  /// **'Session duration {time}'**
  String sessionDuration(String time);

  /// No description provided for @boostPercent.
  ///
  /// In en, this message translates to:
  /// **'Boost {percent}%'**
  String boostPercent(String percent);

  /// No description provided for @avatarFor.
  ///
  /// In en, this message translates to:
  /// **'Avatar for {name}'**
  String avatarFor(String name);

  /// No description provided for @percentValue.
  ///
  /// In en, this message translates to:
  /// **'{percent} percent'**
  String percentValue(String percent);

  /// No description provided for @questionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Questions'**
  String get questionsTitle;

  /// No description provided for @allowQuestions.
  ///
  /// In en, this message translates to:
  /// **'Allow questions'**
  String get allowQuestions;

  /// No description provided for @questionSound.
  ///
  /// In en, this message translates to:
  /// **'Sound for new questions'**
  String get questionSound;

  /// No description provided for @questionSoundBody.
  ///
  /// In en, this message translates to:
  /// **'Listeners may hear it through your microphone.'**
  String get questionSoundBody;

  /// No description provided for @questionVibration.
  ///
  /// In en, this message translates to:
  /// **'Vibrate for new questions'**
  String get questionVibration;

  /// No description provided for @messageEveryone.
  ///
  /// In en, this message translates to:
  /// **'Message everyone'**
  String get messageEveryone;

  /// No description provided for @askEveryone.
  ///
  /// In en, this message translates to:
  /// **'Ask everyone'**
  String get askEveryone;

  /// No description provided for @yourMessage.
  ///
  /// In en, this message translates to:
  /// **'Your message'**
  String get yourMessage;

  /// No description provided for @yourQuestion.
  ///
  /// In en, this message translates to:
  /// **'Your question'**
  String get yourQuestion;

  /// No description provided for @yourReply.
  ///
  /// In en, this message translates to:
  /// **'Your reply'**
  String get yourReply;

  /// No description provided for @yourAnswer.
  ///
  /// In en, this message translates to:
  /// **'Your answer'**
  String get yourAnswer;

  /// No description provided for @reply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get reply;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @sendAnswer.
  ///
  /// In en, this message translates to:
  /// **'Send answer'**
  String get sendAnswer;

  /// No description provided for @markAnswered.
  ///
  /// In en, this message translates to:
  /// **'Mark as answered'**
  String get markAnswered;

  /// No description provided for @answered.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get answered;

  /// No description provided for @answers.
  ///
  /// In en, this message translates to:
  /// **'Answers'**
  String get answers;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @shareWithEveryone.
  ///
  /// In en, this message translates to:
  /// **'Share with everyone, without the name'**
  String get shareWithEveryone;

  /// No description provided for @shareTotals.
  ///
  /// In en, this message translates to:
  /// **'Share the totals with everyone'**
  String get shareTotals;

  /// No description provided for @stopTheirQuestions.
  ///
  /// In en, this message translates to:
  /// **'Stop their questions'**
  String get stopTheirQuestions;

  /// No description provided for @allowTheirQuestions.
  ///
  /// In en, this message translates to:
  /// **'Allow their questions'**
  String get allowTheirQuestions;

  /// No description provided for @stopAnswers.
  ///
  /// In en, this message translates to:
  /// **'Stop accepting answers'**
  String get stopAnswers;

  /// No description provided for @sentToEveryone.
  ///
  /// In en, this message translates to:
  /// **'Sent to everyone'**
  String get sentToEveryone;

  /// No description provided for @askedEveryone.
  ///
  /// In en, this message translates to:
  /// **'You asked everyone'**
  String get askedEveryone;

  /// No description provided for @closedQuestion.
  ///
  /// In en, this message translates to:
  /// **'No longer accepting answers'**
  String get closedQuestion;

  /// No description provided for @earlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get earlier;

  /// No description provided for @noQuestionsTitle.
  ///
  /// In en, this message translates to:
  /// **'No questions yet'**
  String get noQuestionsTitle;

  /// No description provided for @noQuestionsBody.
  ///
  /// In en, this message translates to:
  /// **'Questions from listeners will appear here. Everything is erased when the session ends.'**
  String get noQuestionsBody;

  /// No description provided for @askSpeakerTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask the speaker'**
  String get askSpeakerTitle;

  /// No description provided for @askSpeakerBody.
  ///
  /// In en, this message translates to:
  /// **'Your questions and the replies appear here. Everything is erased when the session ends.'**
  String get askSpeakerBody;

  /// No description provided for @speakerSeesName.
  ///
  /// In en, this message translates to:
  /// **'The speaker sees your Hams name. Other listeners never do.'**
  String get speakerSeesName;

  /// No description provided for @messageFromSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Message from the speaker'**
  String get messageFromSpeaker;

  /// No description provided for @speakerAsks.
  ///
  /// In en, this message translates to:
  /// **'The speaker asks'**
  String get speakerAsks;

  /// No description provided for @speakersReply.
  ///
  /// In en, this message translates to:
  /// **'The speaker’s reply'**
  String get speakersReply;

  /// No description provided for @sharedByTheSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Shared by the speaker'**
  String get sharedByTheSpeaker;

  /// No description provided for @sharedWithoutName.
  ///
  /// In en, this message translates to:
  /// **'Shared with everyone, without your name'**
  String get sharedWithoutName;

  /// No description provided for @sharedAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer shared by the speaker'**
  String get sharedAnswer;

  /// No description provided for @sending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get sending;

  /// No description provided for @notSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get notSent;

  /// No description provided for @waitingForReply.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a reply'**
  String get waitingForReply;

  /// No description provided for @withdraw.
  ///
  /// In en, this message translates to:
  /// **'Withdraw'**
  String get withdraw;

  /// No description provided for @dismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismiss;

  /// No description provided for @answerSent.
  ///
  /// In en, this message translates to:
  /// **'Answer sent'**
  String get answerSent;

  /// No description provided for @typedAnswers.
  ///
  /// In en, this message translates to:
  /// **'Typed answers'**
  String get typedAnswers;

  /// No description provided for @choices.
  ///
  /// In en, this message translates to:
  /// **'Choices'**
  String get choices;

  /// No description provided for @addChoice.
  ///
  /// In en, this message translates to:
  /// **'Add a choice'**
  String get addChoice;

  /// No description provided for @removeChoice.
  ///
  /// In en, this message translates to:
  /// **'Remove this choice'**
  String get removeChoice;

  /// No description provided for @problemTooLong.
  ///
  /// In en, this message translates to:
  /// **'This text is too long.'**
  String get problemTooLong;

  /// No description provided for @problemTooMany.
  ///
  /// In en, this message translates to:
  /// **'You already have 5 questions waiting for a reply.'**
  String get problemTooMany;

  /// No description provided for @problemTooFast.
  ///
  /// In en, this message translates to:
  /// **'Wait 15 seconds between questions.'**
  String get problemTooFast;

  /// No description provided for @problemOffline.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting. You can send when the connection is back.'**
  String get problemOffline;

  /// No description provided for @problemGone.
  ///
  /// In en, this message translates to:
  /// **'This question is no longer open.'**
  String get problemGone;

  /// No description provided for @problemChoices.
  ///
  /// In en, this message translates to:
  /// **'Enter 2 to 6 different choices.'**
  String get problemChoices;

  /// No description provided for @problemAlreadyOpen.
  ///
  /// In en, this message translates to:
  /// **'Stop accepting answers to your current question first.'**
  String get problemAlreadyOpen;

  /// No description provided for @problemUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This could not be sent. Try again.'**
  String get problemUnavailable;

  /// No description provided for @questionsOffForAll.
  ///
  /// In en, this message translates to:
  /// **'The speaker has turned questions off.'**
  String get questionsOffForAll;

  /// No description provided for @questionsStoppedForYou.
  ///
  /// In en, this message translates to:
  /// **'You can’t send questions in this session.'**
  String get questionsStoppedForYou;

  /// No description provided for @questionsUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Questions are not available. The speaker may need a newer version of Hams.'**
  String get questionsUnsupported;

  /// No description provided for @listenerNotificationsBody.
  ///
  /// In en, this message translates to:
  /// **'Hams can tell you silently when the speaker replies.'**
  String get listenerNotificationsBody;

  /// No description provided for @choiceNumber.
  ///
  /// In en, this message translates to:
  /// **'Choice {number}'**
  String choiceNumber(String number);

  /// No description provided for @youAnswered.
  ///
  /// In en, this message translates to:
  /// **'You answered: {answer}'**
  String youAnswered(String answer);

  /// No description provided for @answerCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 answer} other{{count} answers}}'**
  String answerCount(int count);

  /// No description provided for @unreadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new item} other{{count} new items}}'**
  String unreadCount(int count);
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
