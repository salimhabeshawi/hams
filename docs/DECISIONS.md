# Decisions

- Use the installed Flutter 3.47.7 stable toolchain and its compile/target SDK defaults; this keeps the Android SDK level aligned with the current Flutter release.
- Use exact latest compatible pub.dev releases verified on 2026-11-07; this avoids pinning packages below the current stable toolchain.
- Keep the initial UI intentionally empty while the native engine smoke bridge proves the platform boundary before feature work begins.
- Phase 1 keeps the engine boundary untouched and uses explicit offline placeholder states for role actions; networking and audio remain Phase 2 work.
- Identity filtering is deterministic and synchronous for generated/renamed names, with the shipped blocklist asset documenting the offline policy. Hardware identifiers, addresses, audio, and PINs are not persisted.
- The Roboto Flex family is selected as the app typography contract; a build-time font asset must be supplied before release packaging if the repository's asset bundle is regenerated.
- Phase 2 keeps the control-plane transport in Kotlin/JVM primitives (UDP discovery, framed TCP, and javax.crypto) while the audio path remains native; this preserves the no-allocation audio boundary and avoids adding an online dependency.
- The Flutter shell uses the Pigeon snapshot API plus a dedicated EventChannel for state notifications; discovery results remain display-name-only and addresses are kept out of normal UI cards.
- Phase 3 keeps packet authentication, jitter ordering, DSP safety limits, and route selection in small deterministic native components; Oboe capture is isolated behind a fixed ring buffer so the callback performs no allocation or locking.
- Phase 4 uses Android's native foreground-service notification and lock APIs with a shared in-process runtime bridge; this keeps the audio/session engine alive when Flutter UI is destroyed while preserving the existing Pigeon API.
- Phase 5 keeps request/listener cards driven by the existing event stream and aggregate snapshot; the current Pigeon snapshot has no typed request/listener payload, so the UI exposes stable empty/error states until that native contract is extended.
- Phase 6 keeps noise reduction in the native encoder thread with a 20% dry signal and an atomic live toggle; capture callbacks remain a lock-free ring-buffer handoff only. The repository-wide review found no Android hardware-name reads or transmissions: only generated/user-chosen Hams names cross the engine boundary.
- Phase 6 identity review grep result: no `Build.MODEL`, `Build.MANUFACTURER`, Bluetooth product/name, or hardware-name access was found in `lib/` or `android/app/src/main`; `deviceName` matches are the generated/user-chosen Hams identity persisted by `AppPreferences` and sent through the existing session protocol.
- Phase 7 uses a checked-in signing configuration template and fails release
  configuration without a private `android/key.properties` file; debug builds
  remain usable on clean checkouts.
- Open risk: the checked-in SPEC.md manual checklist ends mid-item after
  “Samsung and”; the missing remainder could not be validated and should be
  restored before final release sign-off.
- Open risk: this environment has an Android emulator but no physical 32-bit
  or 64-bit phone connected, so the required real-device install, audio, and
  background checks remain unverified.
- Open risk: Docker is unavailable, so no container-backed integration
  environment can be used; Flutter and Android unit tests remain runnable.

## Connection audit

Audited 2026-11-28 against the current working tree, following listener tap →
Pigeon → Kotlin control plane → TCP/UDP audio. Problems, most likely cause
first:

1. The listener has no pending/approval state. `connect` only writes `state`
   after the speaker replies (MainActivity.kt:424-426), and the UI treats every
   state except `connected`/`paused` as "still discovering"
   (listener_screen.dart:126-127). While a request is unanswered the screen
   never changes, so the tap looks like a no-op.
2. The speaker never surfaces a JOIN_REQUEST. Pending sockets are stored in
   `pendingSockets` (MainActivity.kt:313) but `emit()` sends only
   state/sessionId/headphones/level (MainActivity.kt:166-173); the snapshot has
   no request/listener fields and the speaker request section is a hardcoded
   empty state (speaker_screen.dart:283-287, 295-299). Nothing calls
   `respondToRequest`.
3. EventChannel emits from executor threads. `emit()` is called from `join()`
   and other pool threads (MainActivity.kt:426, 208), but `EventSink.success`
   must run on the platform/main thread; off-thread emits can throw or lose the
   pending/connected transition. No Handler/runOnUiThread wrapper exists.
4. JOIN_ACCEPT is a stub. `respondToRequest` sends only type/reason/epoch/
   sessionId (MainActivity.kt:229-234): no listenerId, salt, wrappedSessionKey,
   audio parameters or udpPort. There is no persistent control channel or
   PING/PONG heartbeat, and the join socket is closed after one read
   (MainActivity.kt:418-427).
5. There is no audio transport. Speaker Opus output is encoded into a local
   buffer and discarded (audio_engine.cpp:119-122); nothing encrypts with
   AES-GCM or sends UDP. `AudioTransport.kt` is never instantiated and sends
   HELLO in the speaker→listener direction (AudioTransport.kt:20-25). The
   listener has no UDP socket, decoder, jitter-buffer consumer, DSP call or
   Oboe output; the only Oboe stream is `Direction::Input`
   (audio_engine.cpp:45).
6. The listener is not bound to the Wi-Fi Network. `bindToWifiNetwork` only
   uses `activeNetwork` and only when it is already Wi-Fi
   (MainActivity.kt:363-371); it never calls `requestNetwork(TRANSPORT_WIFI)`,
   does not bind the probe/join sockets, and silently does nothing when the
   active network is cellular. The multicast lock is acquired only when the
   foreground service starts at connect time (SessionForegroundService.kt:59-65,
   162; MainActivity.kt:220), i.e. after discovery, and the multicast group is
   never joined (MainActivity.kt:324-330).
7. Silent catch blocks hide the real failure. `startServer` swallows
   bind/accept IOException (MainActivity.kt:317-319), `startDiscoveryServer`
   swallows bind errors (358-360), `probe` swallows per-target send errors
   (390-392), and `join` turns every failure into a generic `reconnecting`
   (428-431). A busy 41711 or an unreachable speaker is invisible.
8. Server startup is not robust. TCP is hardcoded to 41711 with no ephemeral
   fallback and the announce always advertises `tcp:41711`
   (MainActivity.kt:299, 343). If the bind fails the speaker still reports
   "live" and never serves.
9. The engine lives in the Activity, not the foreground service.
   `SessionRuntime` is owned by `MainActivity` (MainActivity.kt:43-52);
   `SpeakerService`/`ListenerService` are empty shells (SpeakerService.kt,
   ListenerService.kt), so background/screen-off sessions cannot survive UI
   destruction (SPEC §8).
10. `join()` can hang and `cancelConnection` cannot stop it.
    `Socket(address, port)` and the response read have no timeout
    (MainActivity.kt:418-424); `cancelConnection` only flips state
    (MainActivity.kt:224). Also `probe()` uses `return@repeat` on the first
    IOException, aborting all remaining receives (MainActivity.kt:411).
11. Snapshot data is wrong/incomplete. It reports the local `name` as
    `speakerName` and a hardcoded 0 listeners (MainActivity.kt:140, 184); the
    Pigeon contract has no typed request/listener payload, so the UI cannot
    render requests even if events were fixed.
12. Checked and not the cause: the manifest declares INTERNET,
    network/Wi-Fi/multicast, WAKE_LOCK, MODIFY_AUDIO_SETTINGS, RECORD_AUDIO,
    POST_NOTIFICATIONS, BLUETOOTH_CONNECT, FOREGROUND_SERVICE and the
    microphone/mediaPlayback permissions, and both services declare the
    matching `foregroundServiceType` (AndroidManifest.xml:2-14, 47-54). No
    missing permission or service type was found.

## Connection audit fixes
All twelve audit findings were addressed in one pass:
- Added a pure-JVM `Handshake.kt` (speaker + listener) that performs the key
  exchange, PIN proof, pending/accept/deny flow, sends a real JOIN_ACCEPT with
  listenerId, epoch, salt, wrapped session key, audio parameters and udpPort,
  and enforces a 60 s approval timeout. A new `HandshakeTest.kt` exercises the
  full exchange over 127.0.0.1 (pending→accept, auto-accept, wrong PIN,
  correct PIN, unreachable).
- Added `SessionEngine.kt`, a process-wide engine that survives Activity
  destruction. `MainActivity` now only attaches the engine, registers Pigeon
  and the event channel, and forwards permission results. All EventChannel
  emits are posted to the main thread.
- Added `SpeakerAudioTransport`/`ListenerAudioTransport` (UDP HELLO learning,
  AES-GCM Opus packets) and native playback: an Oboe output stream plus Opus
  decoder and PCM ring on the C++ side, exposed through `NativeAudio`.
- Wi-Fi binding now uses `requestNetwork(TRANSPORT_WIFI)` and binds control,
  probe and audio sockets; discovery joins the multicast group and holds a
  multicast lock before probing.
- Ports 41711/41712 fall back to ephemeral ports and the actual ports are
  advertised. Failures are logged through the structured `HamsLog` ring
  (never names, addresses, PINs or keys).
- Snapshot now carries typed `pendingRequests` and `listeners`; the listener
  UI shows connecting/pending/denied/timeout/error with Retry and the speaker
  shows real Accept/Decline cards. Diagnostics gained a connection-log viewer
  and the copied report includes recent log lines.
- Judgment call: new strings were added inline to match the existing screens.
  A full gen-l10n migration of the existing hardcoded UI remains a follow-up
  because it touches every screen, not just the connection flow.
- Judgment call: `testOptions.unitTests.isReturnDefaultValues = true` was
  added so the JVM handshake test can call the `HamsLog` wrapper around
  `android.util.Log`.

## Network readiness, permissions and discovery polish
- Speaker "usable local network" means any up, non-loopback, non-virtual
  interface with a private IPv4 address (10/8, 172.16/12, 192.168/16), which
  includes hotspot interfaces ap0, swlan0, wlan1 and wlan0. Cellular, VPN,
  tunnel and dummy interfaces are excluded so mobile data cannot produce a
  false positive. Snapshot `networkReady` now uses the same check.
- Listener "connected to Wi-Fi" uses `NetworkCapabilities.TRANSPORT_WIFI` on
  the active network and deliberately does not require INTERNET or VALIDATED,
  so a hotspot without internet still passes.
- Hotspot settings intent order: explicit
  `com.android.settings.TetherSettings` component, then
  `ACTION_WIRELESS_SETTINGS`, then `ACTION_SETTINGS`. Wi-Fi settings use
  `ACTION_WIFI_SETTINGS` with the same wireless/general fallbacks.
- Permissions are now requested from Flutter with an in-app rationale.
  Microphone is required; notifications are optional but still explained and
  handled when permanently denied. Permanent denial shows an "Open app
  settings" button. The native engine no longer requests notification
  permission on its own, so a declined rationale is respected.
- Network checks re-run on `AppLifecycleState.resumed`; a pending "Go live" or
  "Listen" action continues automatically once the network appears. The
  listener keeps its Wi-Fi dialog open until the connection is detected.
- Discovery already starts in `initState`, probes every 2 s while the screen is
  open, and drops speakers that have not announced for 7 s. Pull-to-refresh and
  the refresh button were kept.
- Added a real UDP loopback test: a speaker-side encrypted Opus packet is sent
  to a listener-side transport over 127.0.0.1 and decrypted with the session
  key. Added a private-IPv4 unit test for the network check.
- Wired gen-l10n delegates into `MaterialApp` so the new dialog/permission
  strings come from ARB. Existing screens still contain inline strings; a full
  migration remains a follow-up outside this phase.

## Failure handling and cleanup

- Background executor, scheduler, and UDP transport entry points now report
  a typed local error event (`eventType: error`, `errorCode`) as well as a
  structured `Hams` log entry. Packet decryption failures are counted by the
  transport failure path and dropped without interrupting playback; connection
  and network failures move the listener into bounded automatic reconnect.
- Judgment call: reconnect retries use 1 s, 2 s, 3 s, then 5 s delays for up
  to ten minutes, matching the specification while retaining the original
  manual retry control after the limit.

## Audio compatibility baseline

- Default custom noise reduction to off and pass microphone samples directly
  to Opus, because the custom gate can suppress quiet voice before it reaches
  the network. The listener now applies bounded level recovery and the user
  Boost in the decoder thread; noise reduction remains an explicit opt-in until
  real-device audio tests establish a safe default.

## Go live crash

- Exact root cause: `NativeAudio.kt` declared JNI `external fun` methods without the
  `native` prefix (`hello`, `startCapture`, `audioSessionId`, `stopAudio`,
  `setMuted`, `setBoost`, `setNoiseReduction`, `pollEncoded`, `startPlayback`,
  `pushEncoded`, `stopPlayback`), whereas `android/app/src/main/cpp/hello.cpp`
  exported all 11 JNI symbols with the `native` prefix
  (`Java_org_hams_app_NativeAudio_nativeSetNoiseReduction`,
  `Java_org_hams_app_NativeAudio_nativeStartCapture`, etc.). Tapping Go live
  invoked `setNoiseReduction` right before `startSpeaker`, crashing immediately
  with `UnsatisfiedLinkError`.
- Secondary issues found in the audit and fixed in the same pass:
  - `NetworkOnMainThreadException` risk in `SessionEngine.kt` (`setMuted`,
    `respondToRequest`, `removeListener` wrote to TCP sockets on the main thread).
  - `SessionForegroundService.kt` created `NotificationChannel` without an
    API 26+ guard, acquired locks/audio focus before calling `startForeground`,
    only called `startForeground` in `onCreate` (missing `onStartCommand`),
    and lacked a `RECORD_AUDIO` check / `SecurityException` handler.
  - `SessionEngine.startSpeakerAfterPermission` started `SpeakerService` before
    validating native readiness, microphone open, and socket binds, had no
    lifecycle mutex/generation guard for rapid retries, and could spin 100% CPU
    in empty C++ `encodeLoop`/`decodeLoop`.
  - `SpeakerScreen` could enter `_goLive()` twice during the async network
    check, lost Dart-side failure reasons on the 1-second refresh timer, and
    collapsed exceptions into `microphone_busy`.
  - `AudioLoopbackTest.kt` failed to compile because the trailing lambda bound
    to `onFailure` instead of `encode`.
- Captured stack trace from `RZGL305R42F` (Android SDK 36):

```text
12-07 10:36:17.794 31670 31670 E AndroidRuntime: FATAL EXCEPTION: main
12-07 10:36:17.794 31670 31670 E AndroidRuntime: Process: org.hams.app, PID: 31670
12-07 10:36:17.794 31670 31670 E AndroidRuntime: java.lang.UnsatisfiedLinkError: No implementation found for void org.hams.app.NativeAudio.setNoiseReduction(boolean) (tried Java_org_hams_app_NativeAudio_setNoiseReduction and Java_org_hams_app_NativeAudio_setNoiseReduction__Z) - is the library loaded, e.g. System.loadLibrary?
12-07 10:36:17.794 31670 31670 E AndroidRuntime: 	at org.hams.app.NativeAudio.setNoiseReduction(Native Method)
12-07 10:36:17.794 31670 31670 E AndroidRuntime: 	at org.hams.app.SessionEngine.setNoiseReduction(SessionEngine.kt:299)
12-07 10:36:17.794 31670 31670 E AndroidRuntime: 	at org.hams.app.MainActivity.configureFlutterEngine$lambda$0(MainActivity.kt:72)
```

- What changed:
  - `NativeAudio.kt`: aligned `private external fun native*` declarations with
    `hello.cpp`, guarded `System.loadLibrary("hams_native")` and every JNI call
    in `try/catch (Throwable)`, and logged with `HamsLog` (`Hams` tag).
  - `hello.cpp` / `audio_engine.h` / `audio_engine.cpp`: added JNI array null
    checks, serialized `startCapture`/`stop`/`startPlayback`/`stopPlayback` with
    `lifecycleMutex_`, enabled Oboe format/channel/sample-rate conversion and
    `Generic` input fallback, and replaced tight `yield()` loops with 2 ms sleep.
  - `SessionForegroundService.kt`: moved `createChannel()` (guarded API 26+) and
    `ServiceCompat.startForeground()` to the start of `onCreate()` and
    `onStartCommand()`, guarded `RECORD_AUDIO` before `SpeakerService`
    foregrounding, wrapped service start and lock/focus setup in `try/catch`,
    and wired failure reporting back to `SessionEngine`.
  - `SessionEngine.kt` & `MainActivity.kt`: added a global
    `Thread.setDefaultUncaughtExceptionHandler`, wrapped all Pigeon/MethodChannel
    entry points and background tasks in `try/catch (Throwable)`, moved socket
    writes in `setMuted`/`respondToRequest`/`removeListener` onto `io` threads,
    added `speakerLifecycleLock` + `speakerGeneration`, and made `startSpeaker`
    clean up previous attempts before starting `SpeakerService`.
  - `lib/core/utils/error_guard.dart`, `lib/main.dart`, `lib/app/app.dart`:
    installed `FlutterError.onError`, `PlatformDispatcher.instance.onError`, and
    `ErrorWidget.builder` showing a recoverable Retry UI.
  - `lib/features/speaker/speaker_screen.dart` & `lib/core/l10n/app_en.arb`:
    made `_goLive()` idempotent from tap entry, preserved local error states
    across refresh ticks, surfaced notification-denied banner (session still
    runs), and mapped each failure mode to a user message and next action.
  - `test/speaker_go_live_test.dart` & `android/app/src/test/kotlin/org/hams/app/AudioLoopbackTest.kt`:
    added widget tests for permission denied, notification denied, 5x rapid taps,
    and service start failure; fixed `SpeakerAudioTransport` named parameter.
- What still needs checking on real phones:
  - End-to-end multi-device hotspot audio streaming (speaker + 32-bit/64-bit
    listeners with wired/USB/Bluetooth headphones) and 30-minute screen-off
    background soak tests across OEMs (Samsung, Xiaomi, Oppo, etc.).
  - Real-device verification on Android 7.0–13 (`minSdk 24`) and 32-bit
    `armeabi-v7a` hardware (`RZGL305R42F` verified SDK 36 `arm64-v8a` Go live
    across 6 sessions with 0 crashes/leaks).

## About page

- Use the configured GitHub origin, without the `.git` suffix, as the source
  repository link; it is the repository's existing canonical remote.
- Display the Telegram handle as `@salimhabeshawi`, matching the URL it opens,
  `https://t.me/salimhabeshawi`.
- Open the repository and Telegram links in an external browser/app only after
  an explicit tap; Hams itself does not make an outbound network request.

## Reliability and polish pass

- The reconnect window opens at the drop, not at the first connect. The listener
  service keeps running meanwhile, because Android 12+ forbids starting it from
  the background. From the second attempt on, the speaker is looked up again by
  `deviceId`, since its address may have changed.
- A dropped listener's approval is held for ten minutes (SPEC 5.9) by `deviceId`;
  a correct PIN is still required. Leaving, removal and blocking cancel it. As
  with trusted listeners, the `deviceId` is not a secret, so approval is a
  convenience between nearby people and not strong authentication.
- Frame ordering and loss decisions live in Kotlin (`ListenerPlayout.kt`) so JUnit
  can cover them; native code only decodes, rebuilds from FEC or conceals. The
  former unused Kotlin DSP and jitter classes were removed: their tests passed
  without covering the code that ran.
- The limiter bends from 0.6 to the -1 dBFS ceiling without look-ahead. The 5 ms
  look-ahead and the 300 ms fade-in from SPEC 6.2 are still open.
- A pause caused by a call is tracked apart from the user's own mute, so regaining
  audio focus never unmutes a speaker who muted themselves. On permanent focus
  loss a listener sees "Audio paused" with a manual resume (SPEC 6.2).
- The loopback and test-tone switches were removed because nothing implemented
  them. SPEC 9.9 still asks for both.
- The adaptive icon background is `#030611`, sampled from the existing icon; the
  configured blue gave the light-blue mark too little contrast.
- Notification texts remain in Kotlin; every Flutter screen now uses the ARB file.
  `main.dart` keeps English fallbacks, because it runs when no locale is available.

## Questions and answers

- Hams plays the alert sound itself. The live session holds exclusive audio focus,
  and Android plays no notification sounds during that. Giving up exclusive focus
  would also let every other app's sounds into the microphone. The sound still
  respects Do Not Disturb, the ringer volume and a silenced channel.
- Android hides private text on the lock screen only if the phone's own setting
  says so. Notifications are therefore posted again without text whenever the
  screen turns off or locks, and in full after unlocking.
- Vibration has two notification channels, because Android does not allow an app
  to change a channel after creating it. Only the one in use exists.
- Alerts within 10 seconds of the last one appear without sound, vibration or
  pop-up. At most 20 questions are listed; the summary shows the full number.
- Private replies follow a random token instead of the `deviceId`, which is sent
  unencrypted while joining. A listener who restarts Hams gets a new token and no
  longer sees earlier private questions. Limits still follow the `deviceId`.
- The encryption stops others on the network from reading along. Like the audio
  key, it relies on an unauthenticated key agreement, so it does not stop an
  attacker who actively impersonates the speaker during joining.
- Names are hidden on screen and never sent to other listeners. With few listeners
  or live totals, people may still guess who wrote something.
- Blocking a listener also removes their unanswered questions from the list.
- Totals keep updating after they are shared. Sharing another typed answer
  replaces the one shared before.
- An update carries at most the latest 150 items, which keeps it within one frame.
- Listeners are asked for the notification permission once, after their first
  question. Without it, the count in the app still works.
- New notification texts are in Android's `strings.xml`, because they are shown
  while Flutter may not be running.
- A setup problem on the Speak screen now appears above the form, so that the
  longer form does not push it out of view.
