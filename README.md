# Slate

**Your phone is the trackpad.**

Slate turns an Android or iOS phone into a wireless trackpad and keyboard for
Windows — over Wi-Fi, with no cloud service and nothing leaving your network.

One finger moves the real Windows cursor. Two fingers scroll. Three fingers
switch desktops. The phone's own keyboard types on the PC. Portrait or
landscape.

A Flutter app for Android and iOS, a Windows companion that ships as an `.exe`,
and a shared protocol between them.

---

## What is here

```
slate/
  packages/
    slate_protocol/   Wire protocol. Pure Dart, no Flutter.
    slate_client/     The phone's side of the link. Pure dart:io.
    slate_ui/         The design system, shared by both apps.
  mobile/            Flutter app for Android and iOS.
  desktop/           Flutter Windows companion.
  tools/slate_probe/  A headless phone, for testing without a device.
```

The three packages exist so the two applications cannot drift apart. Both
compile against the same protocol definitions, both drive the same client
implementation, and both render from the same colour, type, and motion tokens —
so a change to any of those lands in both products at once.

---

## Building

Requires Flutter 3.41 or newer. For the Windows build you also need Visual
Studio with the "Desktop development with C++" workload.

```bash
flutter build windows --release   # from desktop/  → slate_desktop.exe
```

```bash
flutter build apk --release       # from mobile/
```

The Windows executable lands in
`desktop/build/windows/x64/runner/Release/`, alongside the plugin DLLs it needs.
Ship the whole folder.

To run either during development:

```bash
flutter run -d windows
```

---

## How it works

### Discovery

The companion binds UDP 45771 and answers probes. The phone broadcasts a probe
to both the limited broadcast address and a multicast group, and the desktop
also announces itself unsolicited every few seconds — three routes, because home
networks vary in which ones they permit.

mDNS was rejected deliberately: Windows has no dependable built-in responder,
and Bonjour is not on a stock install. Plain UDP behaves identically on Windows
and both mobile platforms.

If discovery fails entirely — guest Wi-Fi, client isolation, some VPN stacks —
the user can still scan the QR code or type the IP address, so discovery is a
convenience rather than a dependency.

### The link

A persistent WebSocket on TCP 45770. `HttpServer` sets `TCP_NODELAY` on every
accepted socket, so Nagle is not sitting between a finger and the cursor.

Two kinds of traffic travel over it:

| | Format | Why |
|---|---|---|
| Cursor, scroll, buttons, keys, heartbeat | **Binary**, 5–13 bytes | A cursor move is 5 bytes rather than ~90 as JSON, and costs no string allocation and no parse at either end |
| Handshake, pairing, settings, stats | **JSON** | Rare, arbitrary shapes, and worth being readable in a packet capture |

WebSocket already distinguishes binary frames from text ones, so no
discriminator byte is needed: a binary frame goes to `InputCodec`, a text frame
to `ControlCodec`.

Pointer deltas travel as Q4 fixed point — 1/16th of a pixel — packed into an
`int16`. Both ends carry the sub-pixel remainder forward, which is what lets
slow, deliberate movement accumulate into real travel instead of rounding to
nothing.

### Cursor control

The desktop calls `SendInput` and `SetCursorPos` through `dart:ffi`. Nothing is
simulated inside the app; the system pointer itself moves and every application
on the machine sees ordinary mouse input.

Two modes, because they trade off differently:

- **Standard** — `SendInput` with relative motion. Travels the same path as a
  physical mouse, so it works everywhere including games and remote sessions,
  but inherits the machine's own pointer speed and "enhance pointer precision"
  settings.
- **Precision** — `SetCursorPos` against the live position. Bypasses the Windows
  pointer ballistics, so the feel is identical on every computer and exactly
  matches the curve configured in the app.

### Trackpad feel

All gesture interpretation happens on the phone; the desktop stays dumb and
fast. Three pieces do the work:

- **A One Euro filter** on the finger position. A finger resting on glass wanders
  by a pixel or two, and sending that straight through makes the cursor shiver
  on small targets. A fixed low-pass filter would fix the shiver and add lag to
  fast movement, which is worse — so the cutoff frequency varies with speed:
  heavy smoothing at rest, almost none when flicking.
- **A speed-dependent gain curve.** Below ~55 px/s the gain is exactly 1, so
  fine positioning is possible at all. Above that it ramps on a smoothstep
  toward the profile maximum, so there is no point where the cursor audibly
  changes gear.
- **Scroll momentum** normalised by real frame time, so a flick coasts for the
  same wall-clock duration at 60Hz and at 120Hz.

### Keyboard

The system keyboard does the typing. It already knows the user's language,
autocorrect, swipe input, and emoji, and anything drawn inside the app would be
a worse copy — so a visible field captures what the system produces, the
difference between one value and the next is diffed into backspaces plus
inserted text, and that goes to the PC.

Two details make it work rather than nearly work:

- **Text is injected with `KEYEVENTF_UNICODE`**, not as key codes. That is
  layout-independent: a phone set to German produces the right character on a PC
  set to US, and emoji work without a virtual key existing for them.
- **The diff runs on runes, not code units.** An emoji is a surrogate pair, and
  splitting one in half would send Windows two meaningless halves. It also means
  autocorrect works on the far end — swapping "teh" for "the" arrives as
  backspaces plus the replacement.

Newlines are the exception: a newline sent as a character is U+000A, which most
Windows applications ignore, so it is split out and sent as `VK_RETURN`.

On top of that the app supplies the half a phone keyboard lacks — modifiers that
stay latched, arrows, function keys, the editing keys, and one-tap
Copy/Paste/Cut/Undo/Save. Those travel as virtual key codes from a table shared
by both ends, so the phone and the desktop cannot disagree about what a key is.

### Security

Being on the same Wi-Fi is not authorisation. A wireless trackpad is literally
remote control of a machine, so:

1. **Pairing.** The desktop shows six digits, or a QR code carrying a single-use
   token. Either way a human has to be at the computer. On a match the desktop
   mints a random 32-byte token and returns it once.
2. **Every later connection.** The desktop sends a fresh nonce; the phone
   returns `HMAC-SHA256(token, nonce)`, compared in constant time.

So the token crosses the network exactly once, at the moment a person authorised
it. A passive listener on a later session sees a nonce and a proof, neither of
which is reusable. Five wrong codes and the code is replaced and pairing closes.

Tokens live in the Android Keystore / iOS Keychain on the phone, and under the
user's roaming profile on the PC. Forgetting a device revokes it immediately and
disconnects it if it is live.

Binary input frames are only ever dispatched once a session reaches the
authenticated phase — an unpaired socket cannot move the cursor no matter what
it sends.

---

## Testing

```bash
cd packages/slate_protocol && dart test
cd packages/slate_client   && dart test
cd mobile                 && flutter test
cd desktop                && flutter test
```

The desktop suite includes an end-to-end test that stands up the real server,
points the real client at it over loopback, and then asks Windows where the
cursor is — so the path from a gesture to the pointer is verified rather than
assumed. It moves the cursor briefly and puts it back.

That suite runs serially (`desktop/dart_test.yaml` sets `concurrency: 1`),
because it binds the well-known discovery port and drives the actual pointer:
run in parallel, two test files answer the same broadcast and fight over one
cursor. It still finishes in well under a minute.

### The probe

A headless phone, for exercising the companion without a device in hand. It uses
the same client library the app does, so what it proves is a statement about the
shipping code.

```bash
cd tools/slate_probe
dart run bin/slate_probe.dart discover
dart run bin/slate_probe.dart connect --code 482931 --demo
dart run bin/slate_probe.dart latency --code 482931
```

`--demo` draws a circle with the cursor. If a circle appears on screen, every
layer from the socket through to `SendInput` is working.

---

## Protocol versioning

Every frame carries a version. Adding a new opcode or a new optional JSON field
does not require a bump, because both sides are required to ignore what they do
not understand — an unknown opcode is dropped and the session carries on. A bump
is only needed when an existing message changes shape.

Every parser reads untrusted input defensively: a field of the wrong type
degrades to a default rather than throwing. The suites fuzz both codecs with
random bytes and wrong-typed JSON to keep that true.

---

## Ports

| Port | Protocol | Purpose |
|---|---|---|
| 45770 | TCP | WebSocket session |
| 45771 | UDP | Discovery (broadcast + multicast `239.255.77.71`) |

Windows Firewall will ask to allow the companion on first launch. Private
networks is enough.

---

## Design system

One visual language across both apps: a cool graphite ground lit by a single
iris-to-aqua accent, used sparingly and almost always as a gradient rather than
a flat fill. Type is set on each platform's own UI font, with the personality
coming from the scale, the weights, and the tracking — which is where it comes
from in most well-set interfaces anyway.

The system is deliberately small: one card, one button, one switch, one slider,
one row. Anything a screen needs beyond that is composed from those.

---

## What is deliberately not built yet

The architecture leaves room for these; none are implemented:

Bluetooth transport, clipboard sync, media and volume controls beyond the
gesture bindings, a presentation remote, file transfer, multiple simultaneous
phones, and remote access beyond the local network.

The seams that make them possible are real, not aspirational: `InputSink` is the
platform boundary, capability strings are negotiated at handshake rather than
inferred from a version, opcodes are additive, and the gesture bindings are data
rather than a switch statement.
