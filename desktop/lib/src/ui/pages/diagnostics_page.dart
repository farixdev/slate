import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../diagnostics/diagnostics.dart';
import '../../networking/client_session.dart';
import '../../windows/win_system.dart';
import '../providers.dart';
import '../widgets/page_scaffold.dart';

/// Everything needed to work out why something is not behaving.
///
/// Polled twice a second rather than driven by the traffic it reports on. The
/// counters here move on every packet, and rebuilding this page at that rate
/// would mean the diagnostics screen was itself degrading the thing it is
/// measuring.
class DiagnosticsPage extends ConsumerStatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  ConsumerState<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends ConsumerState<DiagnosticsPage> {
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
    final host = ref.watch(hostProvider);
    final server = ref.watch(serverProvider);
    final diagnostics = ref.watch(diagnosticsProvider);
    final injector = ref.watch(injectorProvider);
    final session = server.activeSession;

    return PageScaffold(
      title: 'Diagnostics',
      subtitle: 'Connection, input, and protocol',
      actions: [
        SlateButton(
          label: 'Copy logs',
          icon: Icons.copy_rounded,
          size: SlateButtonSize.small,
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(text: diagnostics.exportAsText()),
            );
          },
        ),
      ],
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SlateSection(
                title: 'Connection',
                children: [
                  SlateFactRow(
                    label: 'State',
                    value: _connectionLabel(session),
                    valueColor: session?.isActive ?? false
                        ? theme.colors.success
                        : null,
                  ),
                  const SlateFactRow(label: 'Transport', value: 'Wi-Fi'),
                  SlateFactRow(
                    label: 'Latency',
                    value:
                        session != null && session.metrics.smoothedRttMillis > 0
                        ? '${session.metrics.smoothedRttMillis.toStringAsFixed(1)} ms'
                        : '—',
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'Frames received',
                    value: _thousands(session?.metrics.framesReceived ?? 0),
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'Malformed frames',
                    value: '${session?.metrics.malformedFrames ?? 0}',
                    valueColor: (session?.metrics.malformedFrames ?? 0) > 0
                        ? theme.colors.warning
                        : null,
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'Missed heartbeats',
                    value: '${session?.metrics.missedHeartbeats ?? 0}',
                    valueColor: (session?.metrics.missedHeartbeats ?? 0) > 0
                        ? theme.colors.warning
                        : null,
                    monospace: true,
                  ),
                ],
              ),
            ),
            const SizedBox(width: SlateSpacing.xxl),
            Expanded(
              child: SlateSection(
                title: 'Windows input',
                description: injector.stats.lastBlockWasPrivilege
                    ? 'Windows blocked injection at least once. That happens '
                          'over an elevated window or the sign-in screen, and '
                          'is a Windows security boundary rather than a fault.'
                    : null,
                children: [
                  SlateFactRow(
                    label: 'Events applied',
                    value: _thousands(injector.stats.eventsApplied),
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'Events blocked',
                    value: '${injector.stats.eventsBlocked}',
                    valueColor: injector.stats.eventsBlocked > 0
                        ? theme.colors.warning
                        : null,
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'Pointer mode',
                    value:
                        injector.settings.pointerMode ==
                            PointerInjectionMode.precision
                        ? 'Precision'
                        : 'Standard',
                  ),
                  SlateFactRow(
                    label: 'Desktop',
                    value:
                        '${injector.screen.width} × ${injector.screen.height}',
                    monospace: true,
                  ),
                  SlateFactRow(
                    label: 'System mouse speed',
                    value: '${WinSystem.mouseSpeed()} / 20',
                    monospace: true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: SlateSpacing.xxl),
        SlateSection(
          title: 'Network',
          description: host.discovery.isRunning
              ? null
              : host.discovery.failureMessage,
          children: [
            SlateFactRow(
              label: 'Listening on',
              value: server.status.isListening
                  ? '${server.status.primaryAddress}:${server.status.port}'
                  : 'Not listening',
              monospace: true,
            ),
            for (final address in server.status.addresses.skip(1))
              SlateFactRow(
                label: 'Also reachable at',
                value: '$address:${server.status.port}',
                monospace: true,
              ),
            SlateFactRow(
              label: 'Discovery',
              value: host.discovery.isRunning
                  ? 'UDP $kDiscoveryPort'
                  : 'Unavailable',
              monospace: true,
            ),
            const SlateFactRow(
              label: 'Protocol version',
              value: '$kProtocolVersion.0',
              monospace: true,
            ),
            SlateFactRow(
              label: 'Total events forwarded',
              value: _thousands(diagnostics.totalEvents),
              monospace: true,
            ),
          ],
        ),
        const SizedBox(height: SlateSpacing.xxl),
        _LogPanel(diagnostics: diagnostics),
      ],
    );
  }

  static String _connectionLabel(ClientSession? session) {
    if (session == null) return 'Waiting for a phone';
    return switch (session.phase) {
      SessionPhase.greeting => 'Handshaking',
      SessionPhase.challenged => 'Authenticating',
      SessionPhase.active => 'Connected',
      SessionPhase.closed => 'Closed',
    };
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

/// The rolling event log.
class _LogPanel extends StatelessWidget {
  const _LogPanel({required this.diagnostics});

  final Diagnostics diagnostics;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return ListenableBuilder(
      listenable: diagnostics,
      builder: (context, _) {
        final entries = diagnostics.recentEntries;

        return SlateSection(
          title: 'Recent activity',
          trailing: SlateButton(
            label: 'Clear',
            size: SlateButtonSize.small,
            style: SlateButtonStyle.ghost,
            onPressed: diagnostics.clear,
          ),
          children: [
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              padding: const EdgeInsets.symmetric(
                horizontal: SlateSpacing.xl,
                vertical: SlateSpacing.lg,
              ),
              child: entries.isEmpty
                  ? Text('Nothing logged yet.', style: theme.text.caption)
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final colour = switch (entry.level) {
                          LogLevel.info => theme.colors.textSecondary,
                          LogLevel.warning => theme.colors.warning,
                          LogLevel.error => theme.colors.danger,
                        };

                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: SlateSpacing.xs,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.formattedTime,
                                style: theme.text.mono.copyWith(
                                  color: theme.colors.textTertiary,
                                ),
                              ),
                              const SizedBox(width: SlateSpacing.md),
                              Expanded(
                                child: Text(
                                  entry.message,
                                  style: theme.text.mono.copyWith(
                                    color: colour,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
