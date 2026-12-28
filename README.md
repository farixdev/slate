# Slate

Use your Android phone as a wireless trackpad and keyboard for your Windows PC.
It works over your own Wi-Fi, with no account and no cloud service.

Slate is free, open source, and made by
[EdgeBrain Software](https://www.edgebrainsoftware.com/).

<p>
  <img src="docs/images/phone-trackpad.png" alt="The trackpad on an Android phone" height="420">
  <img src="docs/images/windows-pairing.png" alt="The Windows program showing a pairing code" height="420">
</p>

## What it does

- Moves the real Windows cursor. Tap to click, two fingers to scroll, two-finger
  tap to right-click, three and four finger swipes for Task View and desktops.
- Types with your phone's own keyboard, including autocorrect, swipe typing and
  emoji. An extra row adds Ctrl, Alt, Win, arrows, Esc and F1 to F12.
- Finds your PC on the network by itself. Pair once with a QR code or six digits.
- Only accepts phones that someone at the PC has approved.

## Install

You need Windows 10 or 11 (64-bit), an Android phone, and both on the same
network. Get both files from
[Releases](https://github.com/farixdev/slate/releases).

1. **On the PC:** unzip the Windows download, keep the files together, and open
   `slate_desktop.exe`. Allow private networks when the firewall asks.
2. **On the phone:** open the APK and allow your browser to install apps if
   Android asks.
3. **Pair:** scan the QR code shown on the PC, or type the six digits.

The builds aren't signed with a paid certificate yet, so Windows and Android both
warn about an unknown publisher. If you would rather not trust a download, build
it yourself.

There is no iPhone download. The iOS code is in `mobile/`, and you can build it
with Xcode.

## Build from source

You need Flutter 3.41 or newer. The Windows build also needs Visual Studio with
the "Desktop development with C++" workload.

```bash
cd desktop
flutter build windows --release
```

```bash
cd mobile
flutter build apk --release
```

An APK you build yourself is signed with your own debug key, so it can't update a
copy from Releases. Uninstall that one first. EdgeBrain Software's release key is
kept outside this repository.

The Windows program lands in `desktop/build/windows/x64/runner/Release/`. Ship
the whole folder, because the `.exe` needs the files beside it.

Before you zip it, copy `msvcp140.dll`, `vcruntime140.dll` and `vcruntime140_1.dll`
from the Microsoft Visual C++ runtime into that folder. Without them, Slate won't
open on a PC that doesn't already have the runtime.

## Project layout

| Folder | What it is |
|---|---|
| `desktop/` | The Windows program (Flutter) |
| `mobile/` | The Android and iOS app (Flutter) |
| `packages/slate_protocol/` | The messages both apps exchange. Pure Dart. |
| `packages/slate_client/` | The phone's side of the connection. Pure Dart. |
| `packages/slate_ui/` | Colours, type and controls shared by both apps |
| `tools/slate_probe/` | A command-line stand-in for a phone, for testing |
| `docs/` | [How it works](docs/architecture.md) and screenshots |

The website is a separate repository:
[farixdev/slate-website](https://github.com/farixdev/slate-website).

## Test

```bash
cd packages/slate_protocol && dart test
cd packages/slate_client   && dart test
cd mobile                  && flutter test
cd desktop                 && flutter test
```

The desktop tests move your real cursor for a moment and put it back. They run
one at a time because they use Slate's network port.

To test the Windows program without a phone, use the probe. `--demo` draws a
circle with the cursor.

```bash
cd tools/slate_probe
dart run bin/slate_probe.dart discover
dart run bin/slate_probe.dart connect --code 482931 --demo
```

## Contributing and contact

Report bugs in [Issues](https://github.com/farixdev/slate/issues). See
[CONTRIBUTING.md](CONTRIBUTING.md) before sending a change, and
[SECURITY.md](SECURITY.md) for security problems.

For anything else, contact EdgeBrain Software at
[hello@edgebrainsoftware.com](mailto:hello@edgebrainsoftware.com) or through
[edgebrainsoftware.com](https://www.edgebrainsoftware.com/contact).

## License

[MIT](LICENSE) © EdgeBrain Software
