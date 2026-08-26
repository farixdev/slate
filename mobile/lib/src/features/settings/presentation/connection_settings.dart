import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';
import '../../../core/app_preferences.dart';

/// The computers this phone knows.
///
/// Renaming, forgetting, and disconnecting all live here, because a user who
/// wants to revoke a device wants one obvious place to do it rather than a
/// setting buried behind the one they are currently connected to.
class ConnectionSettingsScreen extends ConsumerWidget {
  const ConnectionSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = SlateTheme.of(context);
    final preferences = ref.watch(preferencesProvider);
    final connection = ref.watch(connectionProvider);
    final credentials = ref.watch(credentialsProvider);
    final computers = preferences.computers;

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
                  title: 'Computers',
                  subtitle: computers.isEmpty
                      ? 'Nothing paired yet'
                      : '${computers.length} paired',
                  leading: SlateIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
              Expanded(
                child: computers.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(SlateSpacing.pageMobile),
                        child: SlateEmptyState(
                          icon: Icons.devices_outlined,
                          title: 'No computers paired',
                          message:
                              'Pair a computer from the connect screen and it '
                              'will appear here.',
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                          SlateSpacing.pageMobile,
                          0,
                          SlateSpacing.pageMobile,
                          SlateSpacing.xxxl,
                        ),
                        children: [
                          for (final computer in computers) ...[
                            _ComputerCard(
                              computer: computer,
                              isConnected:
                                  connection.isConnected &&
                                  connection.computer?.id == computer.id,
                              onRename: () async {
                                final name = await _askForName(
                                  context,
                                  computer.name,
                                );
                                if (name == null) return;
                                await preferences.renameComputer(
                                  computer.id,
                                  name,
                                );
                              },
                              onForget: () async {
                                final confirmed = await _confirmForget(
                                  context,
                                  computer.name,
                                );
                                if (!confirmed) return;
                                await connection.forgetComputer(
                                  computer.id,
                                  credentials,
                                );
                              },
                              onDisconnect: connection.disconnect,
                              onConnect: () =>
                                  connection.connectToKnown(computer),
                            ),
                            const SizedBox(height: SlateSpacing.md),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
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
        title: Text('Rename computer', style: theme.text.headline),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: theme.text.body,
          decoration: InputDecoration(
            hintText: 'Computer name',
            hintStyle: theme.text.body.copyWith(
              color: theme.colors.textTertiary,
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
        content: Text(
          'This phone will need to pair again with the code shown on that '
          'computer.',
          style: theme.text.bodyMuted,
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

class _ComputerCard extends StatelessWidget {
  const _ComputerCard({
    required this.computer,
    required this.isConnected,
    required this.onRename,
    required this.onForget,
    required this.onDisconnect,
    required this.onConnect,
  });

  final KnownComputer computer;
  final bool isConnected;
  final VoidCallback onRename;
  final VoidCallback onForget;
  final VoidCallback onDisconnect;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateSurface(
      padding: const EdgeInsets.all(SlateSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colors.surfaceSunken,
                  borderRadius: SlateRadius.allMd,
                  border: Border.all(color: theme.colors.hairline),
                ),
                child: Icon(
                  Icons.desktop_windows_outlined,
                  size: 19,
                  color: theme.colors.accent,
                ),
              ),
              const SizedBox(width: SlateSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      computer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.text.bodyStrong,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${computer.osLabel.isEmpty ? 'Windows' : computer.osLabel}'
                      ' · ${computer.host}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.text.caption,
                    ),
                  ],
                ),
              ),
              if (isConnected)
                const SlateStatusPill(
                  label: 'Connected',
                  tone: SlateStatusTone.live,
                ),
            ],
          ),
          const SizedBox(height: SlateSpacing.lg),
          Row(
            children: [
              SlateButton(
                label: isConnected ? 'Disconnect' : 'Connect',
                size: SlateButtonSize.small,
                style: isConnected
                    ? SlateButtonStyle.secondary
                    : SlateButtonStyle.primary,
                onPressed: isConnected ? onDisconnect : onConnect,
              ),
              const SizedBox(width: SlateSpacing.sm),
              SlateButton(
                label: 'Rename',
                size: SlateButtonSize.small,
                style: SlateButtonStyle.ghost,
                onPressed: onRename,
              ),
              const Spacer(),
              SlateButton(
                label: 'Forget',
                size: SlateButtonSize.small,
                style: SlateButtonStyle.danger,
                onPressed: onForget,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
