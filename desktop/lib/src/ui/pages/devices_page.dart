import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../pairing/paired_device.dart';
import '../providers.dart';
import '../widgets/page_scaffold.dart';

/// Every phone authorised to control this computer.
///
/// This page is the revocation surface. A pairing token is remote control of
/// the machine, so there has to be one obvious place to see what holds one and
/// take it away — and it has to work whether or not the phone in question is
/// currently connected.
class DevicesPage extends ConsumerWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(hostProvider);
    final pairing = ref.watch(pairingProvider);
    final server = ref.watch(serverProvider);

    return ListenableBuilder(
      listenable: Listenable.merge([pairing, server]),
      builder: (context, _) {
        final devices = pairing.pairedDevices;
        final activeId = server.activeSession?.device?.id;

        return PageScaffold(
          title: 'Devices',
          subtitle: devices.isEmpty
              ? 'No phones paired yet'
              : '${devices.length} '
                    '${devices.length == 1 ? 'phone' : 'phones'} paired',
          actions: [
            if (!pairing.isOpen)
              SlateButton(
                label: 'Add a phone',
                icon: Icons.add_rounded,
                size: SlateButtonSize.small,
                style: SlateButtonStyle.primary,
                onPressed: pairing.openPairing,
              ),
          ],
          children: [
            if (devices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: SlateSpacing.giant),
                child: SlateEmptyState(
                  icon: Icons.smartphone_rounded,
                  title: 'No phones paired',
                  message:
                      'Open slate on your phone and pair it with the code on '
                      'the Trackpad page.',
                ),
              )
            else
              for (final device in devices) ...[
                _DeviceCard(
                  device: device,
                  isConnected: device.id == activeId,
                  onRename: () async {
                    final name = await _askForName(context, device.name);
                    if (name == null) return;
                    await pairing.rename(device.id, name);
                  },
                  onForget: () async {
                    final confirmed = await _confirmForget(
                      context,
                      device.name,
                    );
                    if (!confirmed) return;
                    await host.forgetDevice(device.id);
                  },
                  onDisconnect: server.disconnectActive,
                ),
                const SizedBox(height: SlateSpacing.md),
              ],
            const SizedBox(height: SlateSpacing.xl),
            SlateSection(
              title: 'Security',
              description:
                  'A phone proves it holds its pairing token on every '
                  'connection, and the token itself never crosses the network '
                  'again after pairing. Forgetting a phone revokes it '
                  'immediately.',
              children: [
                SlateRow(
                  title: 'Accept new phones',
                  subtitle: pairing.isOpen
                      ? 'A pairing code is on screen right now'
                      : 'New phones are being refused',
                  trailing: SlateSwitch(
                    value: pairing.isOpen,
                    semanticLabel: 'Accept new phones',
                    onChanged: (value) =>
                        value ? pairing.openPairing() : pairing.closePairing(),
                  ),
                ),
                if (devices.isNotEmpty)
                  SlateRow(
                    title: 'Forget all phones',
                    subtitle: 'Every device will have to pair again',
                    tone: SlateTheme.of(context).colors.danger,
                    trailing: SlateButton(
                      label: 'Forget all',
                      size: SlateButtonSize.small,
                      style: SlateButtonStyle.danger,
                      onPressed: () async {
                        final confirmed = await _confirmForget(
                          context,
                          'every paired phone',
                        );
                        if (!confirmed) return;
                        await server.disconnectActive();
                        await pairing.forgetAll();
                      },
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<String?> _askForName(BuildContext context, String current) {
    final controller = TextEditingController(text: current);
    final theme = SlateTheme.of(context);

    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.colors.surfaceRaised,
        shape: const RoundedRectangleBorder(borderRadius: SlateRadius.allLg),
        title: Text('Rename phone', style: theme.text.headline),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            style: theme.text.body,
            decoration: InputDecoration(
              hintText: 'Phone name',
              hintStyle: theme.text.body.copyWith(
                color: theme.colors.textTertiary,
              ),
            ),
          ),
        ),
        actions: [
          SlateButton(
            label: 'Cancel',
            style: SlateButtonStyle.ghost,
            onPressed: () => Navigator.of(context).pop(),
          ),
          SlateButton(
            label: 'Save',
            style: SlateButtonStyle.primary,
            onPressed: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmForget(BuildContext context, String name) async {
    final theme = SlateTheme.of(context);

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: theme.colors.surfaceRaised,
        shape: const RoundedRectangleBorder(borderRadius: SlateRadius.allLg),
        title: Text('Forget $name?', style: theme.text.headline),
        content: SizedBox(
          width: 340,
          child: Text(
            'It will be disconnected straight away and will need the pairing '
            'code again to reconnect.',
            style: theme.text.bodyMuted,
          ),
        ),
        actions: [
          SlateButton(
            label: 'Cancel',
            style: SlateButtonStyle.ghost,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          SlateButton(
            label: 'Forget',
            style: SlateButtonStyle.danger,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.isConnected,
    required this.onRename,
    required this.onForget,
    required this.onDisconnect,
  });

  final PairedDevice device;
  final bool isConnected;
  final VoidCallback onRename;
  final VoidCallback onForget;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateSurface(
      padding: const EdgeInsets.all(SlateSpacing.xl),
      borderColor: isConnected ? theme.colors.accentWash(0.28) : null,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: theme.colors.surfaceSunken,
              borderRadius: SlateRadius.allMd,
              border: Border.all(color: theme.colors.hairline),
            ),
            child: Icon(
              Icons.smartphone_rounded,
              size: 20,
              color: isConnected
                  ? theme.colors.accent
                  : theme.colors.textTertiary,
            ),
          ),
          const SizedBox(width: SlateSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        device.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.text.bodyStrong,
                      ),
                    ),
                    if (isConnected) ...[
                      const SizedBox(width: SlateSpacing.md),
                      const SlateStatusPill(
                        label: 'Connected',
                        tone: SlateStatusTone.live,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${device.osLabel.isEmpty ? device.platform.wireName : device.osLabel}'
                  ' · last seen ${_relative(device.lastSeenAt)}',
                  style: theme.text.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: SlateSpacing.lg),
          if (isConnected) ...[
            SlateButton(
              label: 'Disconnect',
              size: SlateButtonSize.small,
              onPressed: onDisconnect,
            ),
            const SizedBox(width: SlateSpacing.sm),
          ],
          SlateButton(
            label: 'Rename',
            size: SlateButtonSize.small,
            style: SlateButtonStyle.ghost,
            onPressed: onRename,
          ),
          const SizedBox(width: SlateSpacing.sm),
          SlateButton(
            label: 'Forget',
            size: SlateButtonSize.small,
            style: SlateButtonStyle.danger,
            onPressed: onForget,
          ),
        ],
      ),
    );
  }

  static String _relative(DateTime when) {
    final difference = DateTime.now().difference(when);
    if (difference.inMinutes < 1) return 'just now';
    if (difference.inHours < 1) return '${difference.inMinutes} min ago';
    if (difference.inDays < 1) return '${difference.inHours} h ago';
    if (difference.inDays == 1) return 'yesterday';
    return '${difference.inDays} days ago';
  }
}
