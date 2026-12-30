# Changelog

## Unreleased

- Listeners can send text questions and the speaker can reply privately or share
  the reply without a name. The speaker can also message or ask everyone. Texts
  are encrypted for each listener and erased when the session ends.
- Listeners now reconnect for ten minutes after every drop, including in the
  background, and rejoin without a second approval.
- Ending a session tells listeners at once instead of leaving them reconnecting.
- Lost and late audio packets are reordered, rebuilt or concealed.
- Loud speech is limited smoothly, without distortion.
- Playback follows a change of headphones, and pauses during calls.
- Push to talk keeps the microphone closed until the button is held.
- Mute is the same in the app and in the notification.
- PINs must have 4 to 6 digits.
- Added Always allow, Block, a confirmation before ending a session, saved
  Boost, haptics, and measured values in Diagnostics.
- Changing the theme no longer leaves Settings.
- Bundled the Roboto Flex typeface and added an adaptive launcher icon.

## 1.0.0 - 2026-11-10

- Initial release of the offline local-Wi-Fi voice session app.
- Added speaker and listener flows with generated Hams identities.
- Added headphone-only listener playback and background foreground services.
- Added local encrypted audio transport, Opus support, DSP leveling, and
  diagnostics.
- Added Material 3 Expressive UI, onboarding, settings, help, and about
  screens.
- Added debug/release APK builds for `armeabi-v7a`, `arm64-v8a`, and `x86_64`.
