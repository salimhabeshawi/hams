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
  String get aboutSupportHandle => '@salimhabeshawi';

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

  @override
  String get keepRunningTitle => 'Keep Hams running';

  @override
  String get helpIntro =>
      'For reliable sessions with the screen off, allow Hams to run in the background. Hams works offline and does not need internet access.';

  @override
  String get helpOpenBattery => 'Open battery settings';

  @override
  String get helpBatteryTitle => 'Battery and background access';

  @override
  String get helpBatteryBody =>
      'Turn off battery optimization for Hams. If your phone offers an Auto-start, Background activity, or Unrestricted battery option, enable it for Hams.';

  @override
  String get helpPhonesTitle => 'Phone-specific tips';

  @override
  String get helpPhonesBody =>
      'Samsung: allow background usage. Xiaomi, Redmi, and POCO: enable Auto-start and set Battery to No restrictions. Tecno, Infinix, and itel: allow Auto-start and background activity. Oppo, Realme, and OnePlus: allow Auto-launch and set Battery to Unrestricted. Vivo: allow Auto-start and high background power use. Huawei and Honor: enable Auto-launch and remove Hams from protected-app restrictions. Google Pixel and Motorola: choose Unrestricted battery usage.';

  @override
  String get helpHotspotTitle => 'Hotspot tips';

  @override
  String get helpHotspotBody =>
      'Disable the hotspot auto-off timer. If a phone cannot find the hotspot, set its band to 2.4 GHz or enable Extended compatibility. If Android asks whether to stay connected without internet, choose Yes. Turn off VPN apps while connecting.';

  @override
  String get helpCallsTitle => 'Phone calls';

  @override
  String get helpCallsBody =>
      'A call temporarily pauses audio. Audio resumes when the call ends; listeners can tap the resume control if automatic resume is unavailable.';

  @override
  String get sessionStartFailed => 'The session could not start. Retry.';

  @override
  String get speak => 'Speak';

  @override
  String get speakSubtitle => 'Share your voice with listeners';

  @override
  String get listen => 'Listen';

  @override
  String get listenSubtitle => 'Hear a nearby speaker';

  @override
  String get liveSession => 'Live session';

  @override
  String get readyToSpeak => 'Ready to speak';

  @override
  String get networkNotReady => 'Network not ready';

  @override
  String get networkReady => 'Local network ready';

  @override
  String get sessionTitleLabel => 'Session title';

  @override
  String get usePin => 'Use a PIN';

  @override
  String get pinLabel => '4–6 digit PIN';

  @override
  String get pinError => 'Use 4 to 6 digits.';

  @override
  String get autoAccept => 'Auto-accept requests';

  @override
  String get goLive => 'Go live';

  @override
  String get starting => 'Starting…';

  @override
  String get microphoneLevel => 'Microphone level';

  @override
  String get paused => 'Paused';

  @override
  String get streamingLocally => 'Streaming locally';

  @override
  String get mute => 'Mute';

  @override
  String get unmute => 'Unmute';

  @override
  String get pushToTalk => 'Push to talk';

  @override
  String get talking => 'Talking';

  @override
  String get holdToTalk => 'Hold to talk';

  @override
  String get endSession => 'End session';

  @override
  String get endSessionTitle => 'End this session?';

  @override
  String get endSessionBody => 'Everyone listening will be disconnected.';

  @override
  String get requestsTitle => 'Requests';

  @override
  String get noRequestsTitle => 'No requests yet';

  @override
  String get noRequestsBody => 'New connection requests will appear here.';

  @override
  String get listenerFallbackName => 'Listener';

  @override
  String get decline => 'Decline';

  @override
  String get accept => 'Accept';

  @override
  String get alwaysAllow => 'Always allow';

  @override
  String get removeListener => 'Remove';

  @override
  String get blockListener => 'Block for this session';

  @override
  String get listenerOptions => 'Listener options';

  @override
  String get listenersTitle => 'Listeners';

  @override
  String get noListenersTitle => 'No listeners connected';

  @override
  String get noListenersBody =>
      'When someone connects, their status will appear here.';

  @override
  String get statusListening => 'Listening';

  @override
  String get statusConnected => 'Connected';

  @override
  String get waitingForHeadphones => 'Waiting for headphones';

  @override
  String get onboardingWelcomeTitle => 'Welcome to Hams';

  @override
  String get onboardingWelcomeBody =>
      'Clear voice communication that works offline.';

  @override
  String get onboardingHeadphonesTitle => 'Headphones matter';

  @override
  String get onboardingHeadphonesBody =>
      'Listeners always use headphones to protect privacy and comfort.';

  @override
  String get onboardingConnectTitle => 'Connect locally';

  @override
  String get onboardingConnectBody =>
      'Join the speaker’s hotspot. Hams does not need the internet.';

  @override
  String get onboardingNameTitle => 'Your device name';

  @override
  String get onboardingNameBody => 'Choose a friendly name others can see.';

  @override
  String get onboardingReadyTitle => 'Ready when you are';

  @override
  String get onboardingReadyBody => 'Pick a role and start a session.';

  @override
  String get skip => 'Skip';

  @override
  String get getStarted => 'Get started';

  @override
  String get continueAction => 'Continue';

  @override
  String get deviceName => 'Device name';

  @override
  String get surpriseMe => 'Surprise me';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get helpTitle => 'Help';

  @override
  String get rename => 'Rename';

  @override
  String get chooseRole => 'Choose your role';

  @override
  String get nameLengthError => 'Name must be 2–24 characters.';

  @override
  String get nameCharactersError =>
      'Use letters, numbers, spaces, hyphens, or apostrophes.';

  @override
  String get nameUnfriendlyError => 'Please choose a friendly name.';

  @override
  String get speakerFallbackName => 'Speaker';

  @override
  String get reasonTimeout => 'The speaker did not answer in time.';

  @override
  String get reasonWrongPin => 'That PIN was not correct.';

  @override
  String get reasonLocked => 'Too many attempts. Wait a minute and try again.';

  @override
  String get reasonBlocked => 'This speaker is not accepting your request.';

  @override
  String get reasonFull => 'This session is full.';

  @override
  String get reasonDeclined => 'The speaker declined the request.';

  @override
  String get reasonEnded => 'The speaker ended the session.';

  @override
  String get reasonUnreachable => 'The speaker could not be reached.';

  @override
  String get reasonNetworkLost =>
      'Wi-Fi was lost. Reconnecting when it returns.';

  @override
  String get reasonReconnectTimeout =>
      'Reconnection timed out. Choose the speaker and retry.';

  @override
  String get reasonDecryptFailed =>
      'An audio packet could not be verified and was dropped.';

  @override
  String get reasonAudioFailed =>
      'Audio could not start. Reconnect and try again.';

  @override
  String get reasonEventFailed =>
      'The session status could not be updated. Retry.';

  @override
  String get reasonHandshakeFailed =>
      'The connection could not be verified. Retry.';

  @override
  String get reasonSearchFailed => 'Nearby speakers are unavailable.';

  @override
  String get reasonUnknown => 'Something went wrong. Please try again.';

  @override
  String get enterPin => 'Enter PIN';

  @override
  String get sessionPin => 'Session PIN';

  @override
  String get cancel => 'Cancel';

  @override
  String get refreshSpeakers => 'Refresh speakers';

  @override
  String get waitingForSpeaker => 'Waiting for the speaker';

  @override
  String get connecting => 'Connecting';

  @override
  String get couldNotConnect => 'Could not connect';

  @override
  String get pendingBody => 'The speaker will accept or decline shortly.';

  @override
  String get connectingBody => 'Reaching the speaker…';

  @override
  String get nearbySpeakers => 'Nearby speakers';

  @override
  String get couldNotSearch => 'Could not search';

  @override
  String get noSpeakersTitle => 'No speakers found';

  @override
  String get noSpeakersBody => 'Make sure you are on the speaker’s hotspot.';

  @override
  String get tryAgain => 'Try again';

  @override
  String get reconnectingTitle => 'Reconnecting to the speaker';

  @override
  String get reconnectingBody =>
      'Keep Wi-Fi connected. Hams will retry automatically.';

  @override
  String get speakerPaused => 'Speaker paused';

  @override
  String get live => 'Live';

  @override
  String get speakerLevel => 'Speaker audio level';

  @override
  String get hearingSafety => 'Hearing safety: boost carefully';

  @override
  String get disconnect => 'Disconnect';

  @override
  String get hearingTitle => 'Protect your hearing';

  @override
  String get hearingBody =>
      'Boost above 300% can be very loud. Keep the volume comfortable and lower it if it feels harsh.';

  @override
  String get gotIt => 'Got it';

  @override
  String get interruptedTitle => 'Audio paused';

  @override
  String get interruptedBody =>
      'A call or another app is using audio. Hams resumes by itself when it can.';

  @override
  String get resumeNow => 'Resume now';

  @override
  String get connectHeadphones => 'Connect headphones';

  @override
  String get connectHeadphonesBody =>
      'Audio is silenced until allowed headphones are connected.';

  @override
  String get appearance => 'Appearance';

  @override
  String get themeLight => 'Light';

  @override
  String get themeSystem => 'System';

  @override
  String get themeDark => 'Dark';

  @override
  String get amoledTitle => 'AMOLED black';

  @override
  String get amoledBody => 'Use pure black surfaces in dark mode';

  @override
  String get keepScreenOn => 'Keep screen on during sessions';

  @override
  String get audioSection => 'Audio';

  @override
  String get noiseReduction => 'Noise reduction';

  @override
  String get noiseReductionBody =>
      'Reduces steady background noise. Off by default.';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSubtitle => 'Session health and connection log';

  @override
  String get deviceSection => 'Device';

  @override
  String get deviceNameHint => 'Shown to nearby participants';

  @override
  String get feedbackSection => 'Feedback';

  @override
  String get haptics => 'Haptics';

  @override
  String get trustedListeners => 'Trusted listeners';

  @override
  String get noTrustedTitle => 'No trusted listeners yet';

  @override
  String get noTrustedBody =>
      'Choose Always allow for a listener and they can join your sessions without asking.';

  @override
  String get stopTrusting => 'Stop trusting this listener';

  @override
  String get renameDevice => 'Rename device';

  @override
  String get save => 'Save';

  @override
  String get preferencesFailed =>
      'Hams could not load preferences. Tap Retry to continue.';

  @override
  String get audioLevel => 'Audio level';

  @override
  String get reportCopied => 'Report copied without personal data';

  @override
  String get sessionLabel => 'Session';

  @override
  String get unavailable => 'Unavailable';

  @override
  String get packetLoss => 'Packet loss';

  @override
  String get jitter => 'Jitter';

  @override
  String get bufferedAudio => 'Buffered audio';

  @override
  String get estimatedDelay => 'Estimated delay';

  @override
  String get localInterfaces => 'Local interfaces';

  @override
  String get metricsHint =>
      'Loss, jitter and delay are measured while this phone is listening. Headphones can add their own delay.';

  @override
  String get connectionLog => 'Connection log';

  @override
  String get clear => 'Clear';

  @override
  String get noLogEntries => 'No entries yet.';

  @override
  String get copyReport => 'Copy report';

  @override
  String get copyReportHint => 'Names and device identifiers are excluded';

  @override
  String sessionDuration(String time) {
    return 'Session duration $time';
  }

  @override
  String boostPercent(String percent) {
    return 'Boost $percent%';
  }

  @override
  String avatarFor(String name) {
    return 'Avatar for $name';
  }

  @override
  String percentValue(String percent) {
    return '$percent percent';
  }

  @override
  String get questionsTitle => 'Questions';

  @override
  String get allowQuestions => 'Allow questions';

  @override
  String get questionSound => 'Sound for new questions';

  @override
  String get questionSoundBody =>
      'Listeners may hear it through your microphone.';

  @override
  String get questionVibration => 'Vibrate for new questions';

  @override
  String get messageEveryone => 'Message everyone';

  @override
  String get askEveryone => 'Ask everyone';

  @override
  String get yourMessage => 'Your message';

  @override
  String get yourQuestion => 'Your question';

  @override
  String get yourReply => 'Your reply';

  @override
  String get yourAnswer => 'Your answer';

  @override
  String get reply => 'Reply';

  @override
  String get send => 'Send';

  @override
  String get sendAnswer => 'Send answer';

  @override
  String get markAnswered => 'Mark as answered';

  @override
  String get answered => 'Answered';

  @override
  String get answers => 'Answers';

  @override
  String get share => 'Share';

  @override
  String get shareWithEveryone => 'Share with everyone, without the name';

  @override
  String get shareTotals => 'Share the totals with everyone';

  @override
  String get stopTheirQuestions => 'Stop their questions';

  @override
  String get allowTheirQuestions => 'Allow their questions';

  @override
  String get stopAnswers => 'Stop accepting answers';

  @override
  String get sentToEveryone => 'Sent to everyone';

  @override
  String get askedEveryone => 'You asked everyone';

  @override
  String get closedQuestion => 'No longer accepting answers';

  @override
  String get earlier => 'Earlier';

  @override
  String get noQuestionsTitle => 'No questions yet';

  @override
  String get noQuestionsBody =>
      'Questions from listeners will appear here. Everything is erased when the session ends.';

  @override
  String get askSpeakerTitle => 'Ask the speaker';

  @override
  String get askSpeakerBody =>
      'Your questions and the replies appear here. Everything is erased when the session ends.';

  @override
  String get speakerSeesName =>
      'The speaker sees your Hams name. Other listeners never do.';

  @override
  String get messageFromSpeaker => 'Message from the speaker';

  @override
  String get speakerAsks => 'The speaker asks';

  @override
  String get speakersReply => 'The speaker’s reply';

  @override
  String get sharedByTheSpeaker => 'Shared by the speaker';

  @override
  String get sharedWithoutName => 'Shared with everyone, without your name';

  @override
  String get sharedAnswer => 'Answer shared by the speaker';

  @override
  String get sending => 'Sending…';

  @override
  String get notSent => 'Not sent';

  @override
  String get waitingForReply => 'Waiting for a reply';

  @override
  String get withdraw => 'Withdraw';

  @override
  String get dismiss => 'Dismiss';

  @override
  String get answerSent => 'Answer sent';

  @override
  String get typedAnswers => 'Typed answers';

  @override
  String get choices => 'Choices';

  @override
  String get addChoice => 'Add a choice';

  @override
  String get removeChoice => 'Remove this choice';

  @override
  String get problemTooLong => 'This text is too long.';

  @override
  String get problemTooMany =>
      'You already have 5 questions waiting for a reply.';

  @override
  String get problemTooFast => 'Wait 15 seconds between questions.';

  @override
  String get problemOffline =>
      'Reconnecting. You can send when the connection is back.';

  @override
  String get problemGone => 'This question is no longer open.';

  @override
  String get problemChoices => 'Enter 2 to 6 different choices.';

  @override
  String get problemAlreadyOpen =>
      'Stop accepting answers to your current question first.';

  @override
  String get problemUnavailable => 'This could not be sent. Try again.';

  @override
  String get questionsOffForAll => 'The speaker has turned questions off.';

  @override
  String get questionsStoppedForYou =>
      'You can’t send questions in this session.';

  @override
  String get questionsUnsupported =>
      'Questions are not available. The speaker may need a newer version of Hams.';

  @override
  String get listenerNotificationsBody =>
      'Hams can tell you silently when the speaker replies.';

  @override
  String choiceNumber(String number) {
    return 'Choice $number';
  }

  @override
  String youAnswered(String answer) {
    return 'You answered: $answer';
  }

  @override
  String answerCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count answers',
      one: '1 answer',
    );
    return '$_temp0';
  }

  @override
  String unreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new items',
      one: '1 new item',
    );
    return '$_temp0';
  }
}
