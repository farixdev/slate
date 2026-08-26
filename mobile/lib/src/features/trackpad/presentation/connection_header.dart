import 'package:flutter/material.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_ui/slate_ui.dart';

/// The strip along the top of the trackpad, reporting the link.
///
/// It answers, at a glance and without being tapped, the only two questions a
/// user has when they open the app: is it connected, and to what. Every state
/// gets its own wording rather than a generic spinner — "Reconnecting" and
/// "Looking for the computer" mean different things to a person deciding
/// whether to wait or to go and check the PC.
class ConnectionHeader extends StatelessWidget {
  const ConnectionHeader({
    required this.status,
    required this.onTap,
    required this.onSettings,
    required this.onKeyboard,
    this.compact = false,
    super.key,
  });

  final LinkStatus status;
  final VoidCallback onTap;
  final VoidCallback onSettings;
  final VoidCallback onKeyboard;

  /// Drops the second line and tightens the controls.
  ///
  /// Landscape has roughly half the vertical room, and every pixel this strip
  /// gives back goes to the trackpad — which is the thing the user is actually
  /// touching.
  final bool compact;

  SlateStatusTone get _tone => switch (status.state) {
    LinkState.connected => SlateStatusTone.live,
    LinkState.connecting ||
    LinkState.pairing ||
    LinkState.discovering => SlateStatusTone.working,
    LinkState.reconnecting => SlateStatusTone.warning,
    LinkState.disconnected =>
      status.failure == LinkFailure.none
          ? SlateStatusTone.neutral
          : SlateStatusTone.bad,
    LinkState.idle => SlateStatusTone.neutral,
  };

  String get _title => switch (status.state) {
    LinkState.connected => status.computer?.name ?? 'Connected',
    LinkState.connecting => 'Connecting',
    LinkState.pairing => 'Pairing',
    LinkState.discovering => 'Looking for computers',
    LinkState.reconnecting => 'Reconnecting',
    LinkState.idle || LinkState.disconnected => 'No computer connected',
  };

  String get _subtitle => switch (status.state) {
    LinkState.connected =>
      status.roundTripMillis > 0
          ? 'Connected over Wi-Fi · ${status.roundTripMillis.round()} ms'
          : 'Connected over Wi-Fi',
    LinkState.connecting => status.computer?.name ?? 'Reaching your computer',
    LinkState.pairing => 'Waiting for the pairing code',
    LinkState.discovering => 'Searching your Wi-Fi network',
    LinkState.reconnecting => _reconnectingDetail,
    LinkState.idle || LinkState.disconnected => _disconnectedDetail,
  };

  String get _reconnectingDetail {
    final name = status.computer?.name;
    final attempt = status.reconnectAttempt;
    if (attempt > 3 && name != null) {
      // After a few tries this is no longer a blip, so say something the user
      // can act on rather than counting attempts at them.
      return 'Still trying to reach $name';
    }
    return name == null ? 'Trying again' : 'Trying to reach $name again';
  }

  String get _disconnectedDetail => switch (status.failure) {
    LinkFailure.none => 'Tap to connect a computer',
    LinkFailure.unreachable => 'Could not reach your computer · Tap to retry',
    LinkFailure.notPaired => 'This phone needs to pair again · Tap to fix',
    LinkFailure.replaced => 'Another phone took over · Tap to reconnect',
    LinkFailure.serverStopped => 'The computer went offline · Tap to retry',
    LinkFailure.versionMismatch => 'Update slate on both devices',
    LinkFailure.timedOut => 'The connection timed out · Tap to retry',
    LinkFailure.wrongCode ||
    LinkFailure.lockedOut ||
    LinkFailure.pairingClosed => 'Pairing did not complete · Tap to try again',
  };

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    final buttonSize = compact ? 40.0 : 46.0;

    return Row(
      children: [
        Expanded(
          child: _HeaderCard(
            tone: _tone,
            title: _title,
            subtitle: _subtitle,
            onTap: onTap,
            compact: compact,
          ),
        ),
        const SizedBox(width: SlateSpacing.sm),
        SlateIconButton(
          icon: Icons.keyboard_alt_outlined,
          tooltip: 'Keyboard',
          onPressed: onKeyboard,
          size: buttonSize,
          tone: theme.colors.textSecondary,
        ),
        SlateIconButton(
          icon: Icons.tune_rounded,
          tooltip: 'Settings',
          onPressed: onSettings,
          size: buttonSize,
          tone: theme.colors.textSecondary,
        ),
      ],
    );
  }
}

class _HeaderCard extends StatefulWidget {
  const _HeaderCard({
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.compact,
  });

  final SlateStatusTone tone;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<_HeaderCard> createState() => _HeaderCardState();
}

class _HeaderCardState extends State<_HeaderCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: SlateMotion.instant,
        scale: _pressed ? 0.985 : 1,
        child: SlateSurface(
          padding: EdgeInsets.symmetric(
            horizontal: SlateSpacing.md,
            vertical: widget.compact ? SlateSpacing.sm : SlateSpacing.md,
          ),
          borderRadius: SlateRadius.allMd,
          child: Row(
            children: [
              SlateStatusDot(tone: widget.tone, size: 9),
              const SizedBox(width: SlateSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Cross-fades between states so the strip never appears to
                    // flick between two unrelated messages.
                    AnimatedSwitcher(
                      duration: SlateMotion.fast,
                      child: Text(
                        widget.title,
                        key: ValueKey(widget.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.text.bodyStrong,
                      ),
                    ),
                    if (!widget.compact) ...[
                      const SizedBox(height: 1),
                      AnimatedSwitcher(
                        duration: SlateMotion.fast,
                        child: Text(
                          widget.subtitle,
                          key: ValueKey(widget.subtitle),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.text.caption,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: SlateSpacing.sm),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
