# Hams testing checklist

This document is the manual release checklist from the product specification.
Record the device, Android version, build identifier, date, and result for
each run. Do not copy real device names into reports; use the Hams display name.

## Automated checks

Run from the repository root:

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
cd android && ./gradlew testDebugUnitTest
```

The automated suite covers generated-name rules and filtering, persisted
settings, theme seeds and modes, onboarding, expressive empty states, audio
packet authentication, jitter ordering, DSP limiting, and the Android platform
boundary. A release build additionally requires the private signing setup
described in the README.

## Two-phone connection and audio test

Use two physical Android phones. Refer to them only by their generated or
user-chosen Hams names in the test record.

1. On phone A, turn on its hotspot and open Hams. Choose **Speak**, allow the
   microphone permission, and tap **Go live**.
2. On phone B, join phone A's hotspot in Android Wi-Fi settings. Connect
   allowed headphones, open Hams, and choose **Listen**.
3. Confirm phone A appears immediately in the nearby-speakers list. Tap it.
4. On phone A, confirm the incoming request card appears in real time, then
   tap **Accept**.
5. Confirm phone B moves to the connected screen and hears phone A only
   through the connected headphones. Verify that unplugging headphones makes
   audio silent and displays the blocking headphones state.

Record pass/fail and the generated Hams names only. If discovery, approval,
or audio fails, attach the Diagnostics report from each phone; do not include
network addresses, hotspot names, or device names.

## Reconnect and audio regression check

Two phones, connected as above.

1. **Drop:** turn the speaker's hotspot off for 30 seconds, then on, with the
   listener's screen off. Audio returns without a new approval. Repeat after more
   than ten minutes of listening.
2. **End:** end the session on the speaker. The listener shows that it ended and
   does not try to reconnect.
3. **Headphones:** with Bluetooth and wired headphones both connected, unplug the
   wired pair. Audio moves to Bluetooth and is never heard from the loudspeaker.
4. **Call:** call the listener. Audio pauses and returns after the call. Then mute
   the speaker, call that phone and hang up: it must still be muted.
5. **Sound:** speak loudly at Boost 400%, starting at a low phone volume. The voice
   stays clean. Walk out of range and back: brief gaps, no loud bursts.
6. **Mute:** mute from the notification, then check the button in the app, and the
   other way round.

## Questions check

Two phones, connected as above; use a third for step 3 if you can.

1. **Ask:** the listener sends a question with an emoji and two lines. The speaker
   gets a pop-up with sound and vibration and sees the Hams name. Listen for how
   much of the sound reaches the listener, then turn sound off in Settings.
2. **Reply:** reply once from the notification and once in the app. With Hams in
   the background, the listener gets a silent notification.
3. **Share:** share a reply. Another listener sees it without a name.
4. **Lock screen:** lock the speaker's phone and ask again. Only "New question"
   shows, also for a question that arrived before locking. Unlock: the text returns.
5. **Everyone:** send a message, then ask with typed answers and with choices.
   Share an answer and the totals.
6. **Limits:** ask twice within 15 seconds, then six times without a reply. Use
   "Stop their questions" and check that the audio continues.
7. **Reconnect:** turn the hotspot off for 30 seconds. All items are still there.
8. **End:** end the session and start again. The list is empty on both phones and
   no question notification remains.
9. **Older version:** connect a phone without this feature. Audio works, and the
   newer listener is told that questions are not available.

## Manual release checklist

**Setup:** one speaker phone and three or four listener phones on a real local
network. Use generated or user-chosen Hams names only.

1. First launch onboarding; generate a random name; rename it; use “Surprise
   me”.
2. Verify the speaker guide detects the hotspot and listeners find the speaker
   through that hotspot.
3. Exercise request, accept, decline, cooldown, auto-accept, and always allow.
4. Verify correct PIN, wrong PIN, and lockout behavior.
5. Check audio quality with phone, wired headset, USB, and Bluetooth
   microphone modes.
6. Check perceived latency and Boost at 100%, 200%, 300%, and 400%; verify no
   clipping or harshness and that leveling does not pump noise.
7. Unplug headphones: audio must become silent immediately and the blocking
   screen must appear. Reconnect: verify a fade-in resume.
8. Connect and disconnect Bluetooth headphones.
9. Run screen-off background streaming for 30 minutes on Samsung and another
   Android manufacturer.
10. Rotate screens, background/foreground the app, and verify the session
    remains synchronized.
11. Turn off the hotspot or leave Wi-Fi; verify reconnect and clear ended
    session behavior.
12. End the session from the speaker; verify every listener stops audio and
    sees the next step.
13. Deny microphone and notification permissions; verify clear recovery
    guidance and that notification denial does not crash the session.
14. Check duplicate names, full-session handling, blocked/declined requests,
    and speaker pause/reconnect states.
15. Verify no audio is saved, no real device name appears, and the app works
    with internet disabled and no SIM.
16. Install the signed universal APK on a 32-bit phone and a 64-bit phone.
    Launch, run one short session, and uninstall it successfully.

## Release evidence

Attach analyzer/test/build output and the two real-device results to the
release record. If a physical 32-bit or 64-bit phone is unavailable, record
that as an open risk in [`DECISIONS.md`](DECISIONS.md); an emulator is not a
substitute for this acceptance check.
