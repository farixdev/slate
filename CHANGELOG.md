# Changelog

All notable changes to Slate are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and
Slate uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html). The
wire protocol carries its own version, noted per release, because a phone and a
computer can be on different app versions and still have to understand one
another.

---

## [Unreleased]

## [1.1.0] — 2026-12-28

### Added

- A strip of buttons under the trackpad: back, forward, seek, play/pause, volume,
  mute, brightness, Task View, screenshot and lock.
- Every one of these actions can also be assigned to a three or four finger
  gesture.
- A dot grid on the trackpad that lights up under your finger.
- Screen reader labels for every control, and support for the system's reduced
  motion setting.

### Fixed

- The Android app closed as soon as it was opened.
- The Android app froze after the introduction when Slate was already running on
  a PC on the same network.
- The search for computers stopped for good if Wi-Fi dropped while it was running.
- The Windows program did not start because files were missing from the download.
- Shortcuts that use the Win key could open the Start menu.

### Good to know

- If you have 1.0.0 on your phone, uninstall it before installing this version.
  Android won't update over it because the two are signed with different keys.

## [1.0.0] — 2026-08-26

First public release. Protocol v1.

### Trackpad

- One finger moves the real Windows cursor through `SendInput`, not a simulated
  pointer — every application on the machine sees ordinary mouse input.
- Tap to click, double tap to double click, tap-then-hold to drag.
- Two fingers scroll vertically and horizontally, with momentum that coasts and
  decays the way a physical trackpad does.
- Two-finger tap right clicks. Long press is configurable.
- Three and four finger swipes trigger Windows actions — task view, show
  desktop, switch virtual desktop, back and forward, volume.
- **Pointer acceleration** with a real precision zone: below about 55 px/s the
  gain is exactly 1:1 so fine positioning is possible, ramping on a smoothstep
  to as much as 3.8× for a fast flick.
- **A One Euro filter** on the finger position. Heavy smoothing at rest kills
  the shiver a capacitive sensor produces when a finger is held still; the
  cutoff opens up with speed so fast movement carries no lag.
- Sub-pixel motion is preserved end to end. Deltas travel as Q4 fixed point and
  both ends carry the remainder forward, so slow deliberate movement
  accumulates instead of rounding away to nothing.
- Two pointer modes: **Standard** goes through Windows pointer ballistics and
  works everywhere including games; **Precision** bypasses them so the feel is
  identical on every computer.

### Keyboard

- Type on the computer using the phone's own keyboard — its language, its
  autocorrect, its swipe input, its emoji.
- Text is injected with `KEYEVENTF_UNICODE`, so it is independent of the
  computer's keyboard layout. A phone set to German produces the right
  character on a PC set to US.
- Autocorrect and predictive text work on the far end: a word the phone rewrites
  arrives as backspaces plus the replacement.
- A key bar supplies what a phone keyboard lacks — sticky Ctrl, Shift, Alt and
  Win, arrows, Esc, Tab, Delete, Home, End, Page Up and Down, F1 to F12, and
  one-tap Copy, Paste, Cut, Undo, Select All and Save.

### Connection

- Automatic discovery over the local network. The computer answers probes and
  announces itself; the phone finds it without anyone typing an address.
- QR pairing: one scan carries the address, the port, and a single-use token.
- Six-digit code pairing for when the camera is not an option.
- Manual IP entry for networks that filter broadcast traffic.
- Automatic reconnect with exponential backoff and jitter.
- Latency is measured continuously and shown on both ends.

### Security

- No device can send input until a human at the computer has authorised it.
- Pairing issues a random 32-byte token. Every later connection proves
  possession of it with `HMAC-SHA256` over a fresh challenge, so the token
  crosses the network exactly once and a captured session cannot be replayed.
- Five wrong codes and the code is replaced and pairing closes.
- Tokens are held in the Android Keystore and the iOS Keychain.
- Revoking a phone disconnects it immediately.

### Apps

- **Windows companion** ships as an `.exe` with a drawn dashboard, a system tray
  presence, optional start with Windows, a device list, and a diagnostics page.
- **Phone app** for Android and iOS with onboarding, a premium dark and light
  theme, four accents, haptics, and full settings sync with the computer.
- Portrait and landscape on the phone, with a layout that gives the surface back
  every pixel it can in landscape.

### Under the hood

- Cursor, scroll, button and key events travel as hand-packed binary frames of
  five to thirteen bytes over a persistent WebSocket with `TCP_NODELAY`. Pairing
  and settings use JSON.
- 279 automated tests, including an end-to-end suite that stands up the real
  server, drives it with the real client, and asks Windows where the cursor is.

[Unreleased]: https://github.com/farixdev/slate/compare/v1.1.0...main
[1.1.0]: https://github.com/farixdev/slate/releases/tag/v1.1.0
[1.0.0]: https://github.com/farixdev/slate/releases/tag/v1.0.0
