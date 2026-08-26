import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';

/// Connection facts, for when something is not behaving.
///
/// Polls on a timer rather than rebuilding from the link. The counters change
/// on every packet, and rebinding the UI to that would put widget work on the
/// hot path — the precise thing this app must not do. Twice a second is fast
/// enough for a human reading numbers.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final connection = ref.watch(connectionProvider);
    final identity = ref.watch(deviceIdentityProvider);
    final status = connection.status;

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      body: SlateBackdrop(
        intensity: 0.6,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SlateSpacing.pageMobile,
                  SlateSpacing.lg,
                  SlateSpacing.pageMobile,
                  SlateSpacing.xl,
                ),
                child: SlateHeader(
                  title: 'Diagnostics',
                  leading: SlateIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    SlateSpacing.pageMobile,
                    0,
                    SlateSpacing.pageMobile,
                    SlateSpacing.xxxl,
                  ),
                  children: [
                    _LatencyCard(status: status),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Connection',
                      children: [
                        SlateFactRow(
                          label: 'State',
                          value: _stateLabel(status.state),
                        ),
                        SlateFactRow(
                          label: 'Computer',
                          value: status.computer?.name ?? '—',
                        ),
                        const SlateFactRow(label: 'Transport', value: 'Wi-Fi'),
                        SlateFactRow(
                          label: 'Frames sent',
                          value: _thousands(connection.connection.framesSent),
                          monospace: true,
                        ),
                        if (status.reconnectAttempt > 0)
                          SlateFactRow(
                            label: 'Reconnect attempts',
                            value: '${status.reconnectAttempt}',
                            monospace: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'This device',
                      children: [
                        SlateFactRow(label: 'Name', value: identity.name),
                        SlateFactRow(
                          label: 'System',
                          value: identity.osLabel.isEmpty
                              ? '—'
                              : identity.osLabel,
                        ),
                        SlateFactRow(
                          label: 'Device ID',
                          value: identity.id,
                          monospace: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    SlateSection(
                      title: 'Protocol',
                      description:
                          'Cursor movement travels as five-byte binary frames '
                          'over a persistent WebSocket. Pairing and settings '
                          'use JSON.',
                      children: const [
                        SlateFactRow(
                          label: 'Version',
                          value: '$kProtocolVersion.0',
                          monospace: true,
                        ),
                        SlateFactRow(
                          label: 'Default port',
                          value: '$kDefaultServerPort',
                          monospace: true,
                        ),
                        SlateFactRow(
                          label: 'Discovery port',
                          value: '$kDiscoveryPort',
                          monospace: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: SlateSpacing.xxl),
                    if (!status.isConnected)
                      SlateButton(
                        label: 'Run connection test',
                        icon: Icons.play_arrow_rounded,
                        style: SlateButtonStyle.primary,
                        expand: true,
                        onPressed: connection.retry,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _stateLabel(LinkState state) => switch (state) {
    LinkState.idle => 'Idle',
    LinkState.discovering => 'Discovering',
    LinkState.connecting => 'Connecting',
    LinkState.pairing => 'Pairing',
    LinkState.connected => 'Connected',
    LinkState.reconnecting => 'Reconnecting',
    LinkState.disconnected => 'Disconnected',
  };

  /// Groups digits so a six-figure packet count is readable at a glance.
  static String _thousands(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

/// The headline latency reading.
class _LatencyCard extends StatelessWidget {
  const _LatencyCard({required this.status});

  final LinkStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final rtt = status.roundTripMillis;
    final connected = status.isConnected;

    // Thresholds chosen against what a hand can feel, not against a network
    // textbook: under 20ms is imperceptible, under 50ms is fine, beyond that
    // the cursor starts to feel like it is following rather than tracking.
    final (tone, verdict) = switch (rtt) {
      _ when !connected => (SlateStatusTone.neutral, 'Not connected'),
      < 20 => (SlateStatusTone.live, 'Excellent'),
      < 50 => (SlateStatusTone.live, 'Good'),
      < 100 => (SlateStatusTone.warning, 'Noticeable'),
      _ => (SlateStatusTone.bad, 'Poor'),
    };

    return SlateSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Round trip', style: theme.text.overline),
              const Spacer(),
              SlateStatusPill(label: verdict, tone: tone),
            ],
          ),
          const SizedBox(height: SlateSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                connected && rtt > 0 ? rtt.toStringAsFixed(1) : '—',
                style: theme.text.metric.copyWith(fontSize: 44),
              ),
              const SizedBox(width: SlateSpacing.sm),
              Text(
                'ms',
                style: theme.text.body.copyWith(
                  color: theme.colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: SlateSpacing.sm),
          Text(
            connected
                ? 'Measured between this phone and your computer.'
                : 'Connect a computer to measure latency.',
            style: theme.text.caption,
          ),
        ],
      ),
    );
  }
}
