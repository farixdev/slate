import 'package:flutter/material.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/companion_host.dart';

/// The invitation: a QR code and a six digit code, side by side.
///
/// Two ways in, because they suit different moments. Scanning is faster and
/// carries the address as well as the token, so a phone that cannot see this
/// computer on the network still connects. Typing works when the camera is
/// refused, when the phone is across the room, or when someone simply prefers
/// it. Both authorise the same thing, and both require a human at this screen.
class PairingCard extends StatelessWidget {
  const PairingCard({required this.host, super.key});

  final CompanionHost host;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return ListenableBuilder(
      listenable: host.pairing,
      builder: (context, _) {
        final pairing = host.pairing.state;

        if (!pairing.isOpen) {
          return _PairingClosed(host: host);
        }

        final address = host.server.status.primaryAddress;
        final uri = address.isEmpty
            ? null
            : PairingUri(
                host: address,
                port: host.server.status.port,
                serverId: host.settings.serverId,
                serverName: host.settings.computerName,
                qrToken: pairing.qrToken,
              );

        return SlateSurface(
          padding: const EdgeInsets.all(SlateSpacing.xxl),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (uri != null) ...[
                _QrPanel(data: uri.toString(), theme: theme),
                const SizedBox(width: SlateSpacing.xxxl),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Waiting for your phone', style: theme.text.title),
                    const SizedBox(height: SlateSpacing.sm),
                    Text(
                      uri == null
                          ? 'Open slate on your phone and enter this code.'
                          : 'Open slate on your phone, scan the code, or enter '
                                'the digits below.',
                      style: theme.text.bodyMuted,
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    Text('Pairing code', style: theme.text.overline),
                    const SizedBox(height: SlateSpacing.sm),
                    SelectableText(
                      pairing.formattedCode,
                      style: theme.text.pairingCode,
                    ),
                    const SizedBox(height: SlateSpacing.xl),
                    Row(
                      children: [
                        SlateButton(
                          label: 'New code',
                          icon: Icons.refresh_rounded,
                          size: SlateButtonSize.small,
                          onPressed: host.pairing.rotateCode,
                        ),
                        const SizedBox(width: SlateSpacing.sm),
                        SlateButton(
                          label: 'Stop accepting',
                          size: SlateButtonSize.small,
                          style: SlateButtonStyle.ghost,
                          onPressed: host.pairing.closePairing,
                        ),
                      ],
                    ),
                    if (pairing.attemptsRemaining <
                        PairingCrypto.maxPairingAttempts) ...[
                      const SizedBox(height: SlateSpacing.lg),
                      Text(
                        '${pairing.attemptsRemaining} '
                        '${pairing.attemptsRemaining == 1 ? 'attempt' : 'attempts'}'
                        ' left before this code is replaced.',
                        style: theme.text.caption.copyWith(
                          color: theme.colors.warning,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The QR code on a light plaque.
///
/// Deliberately light even in the dark theme: scanners are far more reliable
/// against a bright quiet zone, and a dark QR code on a dark panel is a code
/// that half the phones in the room will not read.
class _QrPanel extends StatelessWidget {
  const _QrPanel({required this.data, required this.theme});

  final String data;
  final SlateThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SlateSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: SlateRadius.allMd,
        boxShadow: theme.raisedShadow,
      ),
      child: QrImageView(
        data: data,
        version: QrVersions.auto,
        size: 168,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Color(0xFF11131C),
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Color(0xFF11131C),
        ),
        // A margin the scanner needs; without a quiet zone many readers fail.
        padding: const EdgeInsets.all(SlateSpacing.sm),
      ),
    );
  }
}

/// Shown when the computer is not accepting new phones.
class _PairingClosed extends StatelessWidget {
  const _PairingClosed({required this.host});

  final CompanionHost host;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final paired = host.pairing.pairedDevices.length;

    return SlateSurface(
      padding: const EdgeInsets.all(SlateSpacing.xxl),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: theme.colors.surfaceSunken,
              borderRadius: SlateRadius.allMd,
              border: Border.all(color: theme.colors.hairline),
            ),
            child: Icon(
              Icons.lock_outline_rounded,
              size: 22,
              color: theme.colors.textTertiary,
            ),
          ),
          const SizedBox(width: SlateSpacing.xl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Not accepting new phones', style: theme.text.title),
                const SizedBox(height: SlateSpacing.sm),
                Text(
                  paired == 0
                      ? 'Turn this on to show a pairing code and let a phone '
                            'connect.'
                      : '$paired ${paired == 1 ? 'phone is' : 'phones are'} '
                            'already paired and can reconnect at any time. Turn '
                            'this on only to add another.',
                  style: theme.text.bodyMuted,
                ),
                const SizedBox(height: SlateSpacing.xl),
                SlateButton(
                  label: 'Add a phone',
                  icon: Icons.add_rounded,
                  style: SlateButtonStyle.primary,
                  onPressed: host.pairing.openPairing,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
