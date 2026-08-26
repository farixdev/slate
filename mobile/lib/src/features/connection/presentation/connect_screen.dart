import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';
import '../../trackpad/presentation/trackpad_screen.dart';
import '../domain/connection_controller.dart';
import 'manual_connect_sheet.dart';
import 'pairing_sheet.dart';
import 'qr_scan_screen.dart';

/// Finds a computer and connects to it.
///
/// Discovery runs only while this screen is on top. A background sweep would
/// keep the radio busy for a list nobody is reading, which on a phone is a
/// battery cost with no benefit.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({this.isFirstRun = false, super.key});

  /// True when the user has never connected anything, which changes the tone
  /// from "pick one" to "let us find your computer".
  final bool isFirstRun;

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  late final ConnectionController _connection;
  bool _pairingSheetOpen = false;

  /// Set once the screen has handed off to the trackpad, so the connection
  /// listener cannot navigate a second time.
  bool _handedOff = false;

  @override
  void initState() {
    super.initState();
    _connection = ref.read(connectionProvider);
    _connection.addListener(_onConnectionChanged);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _connection.startDiscovery(),
    );
  }

  @override
  void dispose() {
    _connection.removeListener(_onConnectionChanged);
    _connection.stopDiscovery();
    super.dispose();
  }

  void _onConnectionChanged() {
    if (!mounted) return;

    // The computer asked for a pairing code. Raise the sheet as soon as it
    // does, so the user is not left staring at a spinner.
    if (_connection.pairingPrompt != null && !_pairingSheetOpen) {
      _showPairingSheet();
    }

    if (!_connection.isConnected || _handedOff) return;

    // Exactly once. This listener fires on every status change, including each
    // heartbeat, so without the latch a connected session would keep pushing
    // trackpad screens onto the stack for as long as it stayed up.
    _handedOff = true;

    // The pairing sheet is a route in its own right and it is on top. Closing
    // it first matters: `pushReplacement` replaces the *topmost* route, so
    // navigating with the sheet still up would swap out the sheet and leave
    // this screen mounted underneath.
    if (_pairingSheetOpen) Navigator.of(context).pop();

    if (widget.isFirstRun) {
      // Nothing behind this screen is worth returning to on a first run, so the
      // trackpad becomes the whole stack rather than something to back out of.
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const TrackpadScreen()),
        (route) => false,
      );
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _showPairingSheet() async {
    _pairingSheetOpen = true;
    await showPairingSheet(context, _connection);
    _pairingSheetOpen = false;

    // Dismissing the sheet without pairing means backing out of the attempt
    // entirely; leaving a half-open connection would be confusing.
    if (mounted && !_connection.isConnected) {
      await _connection.disconnect();
      await _connection.startDiscovery();
    }
  }

  Future<void> _scanQr() async {
    final pairing = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(builder: (_) => const QrScanScreen()),
    );
    if (!mounted || pairing == null) return;
    if (pairing is! ScannedPairing) return;

    await _connection.connectWithQr(pairing.uri);
  }

  Future<void> _connectManually() async {
    final target = await showManualConnectSheet(context);
    if (!mounted || target == null) return;

    await _connection.connectManually(target.host, target.port);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final preferences = ref.watch(preferencesProvider);

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      body: SlateBackdrop(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _connection,
            builder: (context, _) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SlateSpacing.pageMobile,
                    SlateSpacing.lg,
                    SlateSpacing.pageMobile,
                    SlateSpacing.md,
                  ),
                  child: SlateHeader(
                    title: 'Find your computer',
                    subtitle: widget.isFirstRun
                        ? 'Your phone and PC need to be on the same Wi-Fi'
                        : 'Computers running the slate companion',
                    leading: widget.isFirstRun
                        ? null
                        : SlateIconButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: 'Back',
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                    actions: [
                      SlateIconButton(
                        icon: Icons.qr_code_scanner_rounded,
                        tooltip: 'Scan QR code',
                        onPressed: _scanQr,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _ConnectBody(
                    controller: _connection,
                    knownComputers: preferences.computers,
                    onConnectManually: _connectManually,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SlateSpacing.pageMobile,
                    SlateSpacing.md,
                    SlateSpacing.pageMobile,
                    SlateSpacing.xl,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SlateButton(
                          label: 'Enter IP address',
                          icon: Icons.keyboard_rounded,
                          onPressed: _connectManually,
                          expand: true,
                        ),
                      ),
                      const SizedBox(width: SlateSpacing.md),
                      Expanded(
                        child: SlateButton(
                          label: 'Scan QR',
                          icon: Icons.qr_code_scanner_rounded,
                          style: SlateButtonStyle.primary,
                          onPressed: _scanQr,
                          expand: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectBody extends StatelessWidget {
  const _ConnectBody({
    required this.controller,
    required this.knownComputers,
    required this.onConnectManually,
  });

  final ConnectionController controller;
  final List<dynamic> knownComputers;
  final VoidCallback onConnectManually;

  @override
  Widget build(BuildContext context) {
    final computers = controller.computers;

    if (!controller.discoveryAvailable) {
      return Padding(
        padding: const EdgeInsets.all(SlateSpacing.pageMobile),
        child: SlateEmptyState(
          icon: Icons.wifi_tethering_off_rounded,
          title: 'Automatic search unavailable',
          message:
              'slate could not listen for computers on this network. You can '
              'still connect by entering the address shown on your PC.',
          action: SlateButton(
            label: 'Enter IP address',
            style: SlateButtonStyle.primary,
            onPressed: onConnectManually,
          ),
        ),
      );
    }

    if (computers.isEmpty) {
      return _SearchingState(controller: controller);
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(
        horizontal: SlateSpacing.pageMobile,
        vertical: SlateSpacing.sm,
      ),
      itemCount: computers.length,
      separatorBuilder: (_, _) => const SizedBox(height: SlateSpacing.md),
      itemBuilder: (context, index) => _ComputerCard(
        computer: computers[index],
        busy:
            controller.status.isBusy &&
            controller.status.computer?.id == computers[index].id,
        onConnect: () => controller.connectToDiscovered(computers[index]),
      ),
    );
  }
}

/// The state before anything is found: a live radar and, after a while, the
/// checklist of things that are usually wrong.
class _SearchingState extends StatefulWidget {
  const _SearchingState({required this.controller});

  final ConnectionController controller;

  @override
  State<_SearchingState> createState() => _SearchingStateState();
}

class _SearchingStateState extends State<_SearchingState> {
  bool _searchedLongEnough = false;

  @override
  void initState() {
    super.initState();
    // Hold the troubleshooting hints back for a few seconds. Showing them
    // immediately would tell a user something is wrong before it has had a
    // chance to go right, which is its own kind of broken.
    Future<void>.delayed(const Duration(seconds: 5), () {
      if (mounted) setState(() => _searchedLongEnough = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SlateSpacing.pageMobile),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SlateRadarPulse(
              size: 176,
              child: Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: theme.colors.surface,
                  borderRadius: SlateRadius.allLg,
                  border: Border.all(color: theme.colors.hairline),
                  boxShadow: theme.restingShadow,
                ),
                child: Icon(
                  Icons.desktop_windows_outlined,
                  size: 26,
                  color: theme.colors.accent,
                ),
              ),
            ),
            const SizedBox(height: SlateSpacing.xxl),
            if (!_searchedLongEnough) ...[
              Text('Looking for computers', style: theme.text.headline),
              const SizedBox(height: SlateSpacing.sm),
              Text(
                'Make sure the slate companion is running on your PC.',
                textAlign: TextAlign.center,
                style: theme.text.bodyMuted,
              ),
            ] else
              SlateEmptyState(
                title: 'No computers found',
                message: 'Check that your computer is:',
                hints: const [
                  'Connected to this same Wi-Fi network',
                  'Running the slate desktop companion',
                  'Allowed through Windows Firewall on private networks',
                ],
                action: SlateButton(
                  label: 'Try again',
                  icon: Icons.refresh_rounded,
                  style: SlateButtonStyle.primary,
                  onPressed: () {
                    setState(() => _searchedLongEnough = false);
                    widget.controller.sweepAgain();
                    Future<void>.delayed(const Duration(seconds: 5), () {
                      if (mounted) setState(() => _searchedLongEnough = true);
                    });
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ComputerCard extends StatelessWidget {
  const _ComputerCard({
    required this.computer,
    required this.busy,
    required this.onConnect,
  });

  final DiscoveredComputer computer;
  final bool busy;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateSurface(
      padding: const EdgeInsets.all(SlateSpacing.lg),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: theme.colors.surfaceSunken,
              borderRadius: SlateRadius.allMd,
              border: Border.all(color: theme.colors.hairline),
            ),
            child: Icon(
              Icons.desktop_windows_outlined,
              size: 21,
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
                  computer.osLabel.isEmpty
                      ? computer.host
                      : '${computer.osLabel} · ${computer.host}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.text.caption,
                ),
                if (computer.pairingOpen) ...[
                  const SizedBox(height: SlateSpacing.sm),
                  const SlateStatusPill(
                    label: 'Ready to pair',
                    tone: SlateStatusTone.live,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: SlateSpacing.md),
          SlateButton(
            label: 'Connect',
            style: SlateButtonStyle.primary,
            size: SlateButtonSize.small,
            busy: busy,
            onPressed: onConnect,
          ),
        ],
      ),
    );
  }
}
