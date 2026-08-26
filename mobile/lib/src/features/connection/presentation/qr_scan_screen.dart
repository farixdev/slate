import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

/// A successfully scanned pairing code.
class ScannedPairing {
  const ScannedPairing(this.uri);

  final PairingUri uri;
}

/// Scans the QR code shown by the desktop companion.
///
/// This is the fastest way to set up: the code carries the address, the port,
/// and a single-use pairing token, so one scan replaces finding the computer in
/// a list and typing six digits.
///
/// Every failure here is a normal outcome rather than an error. A camera reads
/// whatever is in front of it, so the great majority of what it decodes will
/// not be one of our codes — that gets ignored quietly, and the screen keeps
/// scanning.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    // Only QR. Narrowing the formats saves the detector work on every frame and
    // stops a barcode on a nearby object from being reported.
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  bool _handled = false;
  String? _wrongCodeHint;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      final pairing = PairingUri.tryParse(raw);
      if (pairing == null) {
        // Something was read, but it was not ours. Say so once, so a user
        // pointing the camera at the wrong thing gets a hint rather than
        // silence.
        if (mounted && _wrongCodeHint == null) {
          setState(
            () => _wrongCodeHint =
                'That is not an slate code. Look for the square code on your '
                'computer’s dashboard.',
          );
        }
        continue;
      }

      _handled = true;
      Navigator.of(context).pop(ScannedPairing(pairing));
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => _CameraUnavailable(error: error),
          ),
          // Dim everything except the target window, so the user knows exactly
          // where to aim without a written instruction.
          const _ScannerMask(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(SlateSpacing.lg),
                  child: Row(
                    children: [
                      SlateIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back',
                        tone: Colors.white,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const Spacer(),
                      SlateIconButton(
                        icon: Icons.flashlight_on_rounded,
                        tooltip: 'Torch',
                        tone: Colors.white,
                        onPressed: () => _controller.toggleTorch(),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.all(SlateSpacing.xxxl),
                  child: Column(
                    children: [
                      Text(
                        'Scan the code on your computer',
                        textAlign: TextAlign.center,
                        style: theme.text.headline.copyWith(
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: SlateSpacing.sm),
                      Text(
                        _wrongCodeHint ??
                            'The slate companion shows it on the dashboard.',
                        textAlign: TextAlign.center,
                        style: theme.text.bodyMuted.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The dimmed surround with a clear window in the middle.
class _ScannerMask extends StatelessWidget {
  const _ScannerMask();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide * 0.68;
        final theme = SlateTheme.of(context);

        return IgnorePointer(
          child: Stack(
            alignment: Alignment.center,
            children: [
              ColorFiltered(
                colorFilter: ColorFilter.mode(
                  Colors.black.withValues(alpha: 0.6),
                  BlendMode.srcOut,
                ),
                child: Stack(
                  children: [
                    // srcOut punches the window out of the dim layer, which
                    // gives a crisp edge without a shader.
                    Container(
                      decoration: const BoxDecoration(
                        color: Colors.black,
                        backgroundBlendMode: BlendMode.dstOut,
                      ),
                    ),
                    Center(
                      child: Container(
                        width: side,
                        height: side,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: SlateRadius.allXl,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: side,
                height: side,
                decoration: BoxDecoration(
                  borderRadius: SlateRadius.allXl,
                  border: Border.all(
                    color: theme.colors.accent.withValues(alpha: 0.9),
                    width: 2,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Shown when the camera cannot be used at all.
///
/// Denied permission is the common case and it is recoverable, so the message
/// says what to do rather than reporting a failure.
class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable({required this.error});

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    final message = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'slate needs camera access to scan the pairing code. You can allow it '
            'in Settings, or go back and enter the six digit code instead.',
      MobileScannerErrorCode.unsupported =>
        'This device cannot scan QR codes. Go back and enter the six digit '
            'code instead.',
      _ =>
        'The camera could not be started. Go back and enter the six digit code '
            'instead.',
    };

    return ColoredBox(
      color: theme.colors.canvas,
      child: Padding(
        padding: const EdgeInsets.all(SlateSpacing.xxxl),
        child: SlateEmptyState(
          icon: Icons.no_photography_outlined,
          title: 'Camera unavailable',
          message: message,
          action: SlateButton(
            label: 'Go back',
            style: SlateButtonStyle.primary,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
    );
  }
}
