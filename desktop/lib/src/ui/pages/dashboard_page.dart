import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../networking/client_session.dart';
import '../../networking/trackpad_server.dart';
import '../providers.dart';
import '../widgets/page_scaffold.dart';
import '../widgets/pairing_card.dart';

/// The main view: what is connected, and what this computer is.
///
/// Rebuilt on a slow timer rather than bound to the session's counters. Those
/// change on every packet, and a widget tree that rebuilds at 120Hz would put
/// layout work in front of the input it is reporting on — the one thing this
/// app cannot afford. Latency is read twice a second, which is faster than
/// anyone can read it.
class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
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
    final host = ref.watch(hostProvider);
    final server = ref.watch(serverProvider);
    final settings = ref.watch(settingsProvider);
    final session = server.activeSession;
    final isConnected = session?.isActive ?? false;

    return PageScaffold(
      title: 'Trackpad',
      subtitle: isConnected
          ? 'Your phone is driving this computer'
          : 'Ready when your phone is',
      children: [
        if (!server.status.isListening)
          _ServerProblem(status: server.status)
        else if (isConnected)
          _ConnectedPanel(session: session!, server: server)
        else
          PairingCard(host: host),
        const SizedBox(height: SlateSpacing.xxl),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SlateSection(
                title: 'This computer',
                children: [
                  SlateFactRow(label: 'Name', value: settings.computerName),
                  SlateFactRow(
                    label: 'System',
                    value: settings.identity.osLabel,
                  ),
                  SlateFactRow(
                    label: 'Address',
                    value: server.status.primaryAddress.isEmpty
                        ? 'No network'
                        : server.status.primaryAddress,
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'Port',
                    value: '${server.status.port}',
                    monospace: true,
                  ),
                ],
              ),
            ),
            const SizedBox(width: SlateSpacing.xxl),
            Expanded(
              child: SlateSection(
                title: 'Discovery',
                description: host.discovery.isRunning
                    ? 'Phones on this network can find this computer '
                          'automatically.'
                    : host.discovery.failureMessage,
                children: [
                  SlateRow(
                    title: 'Local network discovery',
                    subtitle: host.discovery.isRunning
                        ? 'Broadcasting on this network'
                        : 'Unavailable',
                    trailing: SlateStatusPill(
                      label: host.discovery.isRunning ? 'On' : 'Off',
                      tone: host.discovery.isRunning
                          ? SlateStatusTone.live
                          : SlateStatusTone.warning,
                    ),
                  ),
                  SlateRow(
                    title: 'Accept new phones',
                    subtitle: 'Show a pairing code and let a phone join',
                    trailing: ListenableBuilder(
                      listenable: host.pairing,
                      builder: (context, _) => SlateSwitch(
                        value: host.pairing.isOpen,
                        semanticLabel: 'Accept new phones',
                        onChanged: (value) => value
                            ? host.pairing.openPairing()
                            : host.pairing.closePairing(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The connected state: who, how fast, and how to stop it.
class _ConnectedPanel extends StatelessWidget {
  const _ConnectedPanel({required this.session, required this.server});

  final ClientSession session;
  final TrackpadServer server;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final device = session.device;
    final rtt = session.metrics.smoothedRttMillis;

    return SlateSurface(
      padding: const EdgeInsets.all(SlateSpacing.xxl),
      borderColor: theme.colors.accentWash(0.25),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              gradient: theme.colors.accentGradient,
              borderRadius: SlateRadius.allMd,
              boxShadow: theme.accentBloom,
            ),
            child: Icon(
              Icons.smartphone_rounded,
              size: 24,
              color: theme.colors.accentInk,
            ),
          ),
          const SizedBox(width: SlateSpacing.xl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(device?.name ?? 'Phone', style: theme.text.title),
                    const SizedBox(width: SlateSpacing.md),
                    const SlateStatusPill(
                      label: 'Connected',
                      tone: SlateStatusTone.live,
                    ),
                  ],
                ),
                const SizedBox(height: SlateSpacing.xs),
                Text(
                  '${device?.osLabel.isNotEmpty ?? false ? device!.osLabel : 'Phone'}'
                  ' · ${session.remoteAddress} · connected '
                  '${_uptimeLabel(session.metrics.uptime)}',
                  style: theme.text.bodyMuted,
                ),
                const SizedBox(height: SlateSpacing.xl),
                Row(
                  children: [
                    _Metric(
                      label: 'Latency',
                      value: rtt > 0 ? rtt.toStringAsFixed(1) : '—',
                      unit: 'ms',
                      tone: _latencyTone(rtt),
                    ),
                    const SizedBox(width: SlateSpacing.xxxl),
                    _Metric(
                      label: 'Events',
                      value: _thousands(session.metrics.inputEventsApplied),
                    ),
                    const SizedBox(width: SlateSpacing.xxxl),
                    _Metric(label: 'Transport', value: 'Wi-Fi'),
                  ],
                ),
              ],
            ),
          ),
          SlateButton(
            label: 'Disconnect',
            size: SlateButtonSize.small,
            onPressed: server.disconnectActive,
          ),
        ],
      ),
    );
  }

  static SlateStatusTone _latencyTone(double rtt) => switch (rtt) {
    <= 0 => SlateStatusTone.neutral,
    < 20 => SlateStatusTone.live,
    < 50 => SlateStatusTone.live,
    < 100 => SlateStatusTone.warning,
    _ => SlateStatusTone.bad,
  };

  static String _uptimeLabel(Duration uptime) {
    if (uptime.inMinutes < 1) return 'just now';
    if (uptime.inHours < 1) return '${uptime.inMinutes} min ago';
    return '${uptime.inHours} h ago';
  }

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

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.unit,
    this.tone,
  });

  final String label;
  final String value;
  final String? unit;
  final SlateStatusTone? tone;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    final colour = switch (tone) {
      SlateStatusTone.live => theme.colors.success,
      SlateStatusTone.warning => theme.colors.warning,
      SlateStatusTone.bad => theme.colors.danger,
      _ => theme.colors.textPrimary,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.text.overline),
        const SizedBox(height: SlateSpacing.xs),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value, style: theme.text.metric.copyWith(color: colour)),
            if (unit != null) ...[
              const SizedBox(width: SlateSpacing.xs),
              Text(
                unit!,
                style: theme.text.caption.copyWith(
                  color: theme.colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Shown when the server could not start.
///
/// Names the likely cause and the fix. "Bind failed" would be true and useless.
class _ServerProblem extends StatelessWidget {
  const _ServerProblem({required this.status});

  final ServerStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateSurface(
      padding: const EdgeInsets.all(SlateSpacing.xxl),
      borderColor: theme.colors.danger.withValues(alpha: 0.35),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 22,
            color: theme.colors.danger,
          ),
          const SizedBox(width: SlateSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Not accepting connections', style: theme.text.headline),
                const SizedBox(height: SlateSpacing.sm),
                Text(
                  status.failureMessage.isEmpty
                      ? 'slate could not start listening for phones.'
                      : status.failureMessage,
                  style: theme.text.bodyMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
