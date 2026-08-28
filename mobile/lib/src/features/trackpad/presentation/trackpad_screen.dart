import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../app/providers.dart';
import '../../../core/app_preferences.dart';
import '../../../services/feedback_service.dart';
import '../../connection/domain/connection_controller.dart';
import '../../connection/presentation/connect_screen.dart';
import '../../keyboard/presentation/keyboard_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import '../domain/gesture_engine.dart';
import 'connection_header.dart';
import 'control_strip.dart';
import 'trackpad_buttons.dart';
import 'trackpad_pad.dart';
import 'trackpad_surface.dart';

/// The home screen: a connection strip, the surface, and two buttons.
///
/// The surface takes everything that is left, which is most of the screen. That
/// is the whole idea — the product is a trackpad, so anything that is not the
/// trackpad has to earn its pixels, and only the connection state and the two
/// click buttons do.
class TrackpadScreen extends ConsumerStatefulWidget {
  const TrackpadScreen({super.key});

  @override
  ConsumerState<TrackpadScreen> createState() => _TrackpadScreenState();
}

class _TrackpadScreenState extends ConsumerState<TrackpadScreen>
    with WidgetsBindingObserver {
  final SurfaceVisualState _visual = SurfaceVisualState();

  late final ConnectionController _connection;
  late final AppPreferences _preferences;
  late final FeedbackService _feedback;
  late final GestureEngine _engine;

  bool _wakelockHeld = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _connection = ref.read(connectionProvider);
    _preferences = ref.read(preferencesProvider);
    _feedback = ref.read(feedbackProvider);

    _engine = GestureEngine(
      settings: _preferences.trackpad,
      callbacks: GestureCallbacks(
        // The hot path. These run synchronously inside the pointer handler and
        // reach the socket without an await, a rebuild, or a stream hop.
        onCursorMove: (dx, dy) =>
            _connection.connection.send(CursorMoveEvent(dx, dy)),
        onScroll: (dx, dy, flags) =>
            _connection.connection.send(ScrollEvent(dx, dy, flags: flags)),
        onScrollEnd: () => _connection.connection.send(const ScrollEndEvent()),
        onButton: _onButton,
        onGesture: (kind, fingers) =>
            _connection.connection.send(GestureEvent(kind, fingers: fingers)),
        onHaptic: _feedback.play,
        onDragChanged: _visual.setDragging,
      ),
    );

    _preferences.addListener(_onPreferencesChanged);
    _connection.addListener(_onConnectionChanged);

    _applyWakelock();
    // Reconnect to the computer from last time without the user asking.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _connection.autoConnect(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preferences.removeListener(_onPreferencesChanged);
    _connection.removeListener(_onConnectionChanged);
    _releaseWakelock();
    _visual.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _applyWakelock();
      return;
    }

    // Leaving the app mid-gesture must not strand a held button on the PC.
    // The engine releases it, and the release still goes out over the socket
    // because the link outlives this screen.
    _engine.abort();
    _visual.clearTouches();
    _releaseWakelock();
  }

  void _onPreferencesChanged() {
    _engine.settings = _preferences.trackpad;
    _feedback
      ..hapticsEnabled = _preferences.hapticsEnabled
      ..soundEnabled = _preferences.soundEnabled;
    _applyWakelock();
  }

  void _onConnectionChanged() {
    // A link that drops mid-drag has to release, or the desktop keeps holding
    // the button until something else clears it.
    if (!_connection.isConnected && _engine.isDragging) {
      _engine.abort();
      _visual.clearTouches();
    }
  }

  void _onButton(MouseButton button, ButtonAction action) {
    _connection.connection.send(ButtonEvent(button, action));

    // Ring the surface for anything that lands as a discrete click, so the
    // feedback matches whether it came from the glass or from a button.
    if (action == ButtonAction.click || action == ButtonAction.doubleClick) {
      _visual.addRipple(strong: button != MouseButton.left);
    }
  }

  Future<void> _applyWakelock() async {
    final shouldHold = _preferences.keepAwake;
    if (shouldHold == _wakelockHeld) return;

    _wakelockHeld = shouldHold;
    try {
      await WakelockPlus.toggle(enable: shouldHold);
    } on Exception {
      // Not every device allows it, and a trackpad that dims early is a far
      // smaller problem than one that fails to open.
      _wakelockHeld = false;
    }
  }

  Future<void> _releaseWakelock() async {
    if (!_wakelockHeld) return;
    _wakelockHeld = false;
    try {
      await WakelockPlus.disable();
    } on Exception {
      // Nothing to do.
    }
  }

  void _openConnect() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ConnectScreen()));
  }

  void _openSettings() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  void _openKeyboard() {
    // Any gesture in flight ends here. Leaving the trackpad with a drag latched
    // would hold a mouse button down for as long as the keyboard was open.
    _engine.abort();
    _visual.clearTouches();

    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const KeyboardScreen()));
  }

  /// Sends a named action to the computer.
  ///
  /// Deliberately a different path from the gesture engine: a button already
  /// knows what it means, so there is nothing to interpret. The haptic is what
  /// tells you the tap registered — the result of the action happens on a
  /// screen you may not be looking at.
  void _onSystemAction(SystemAction action) {
    _connection.connection.send(SystemActionEvent(action));
    // Locking is the one action here you cannot undo by tapping again, so it
    // gets a firmer confirmation than the rest.
    _feedback.play(
      action == SystemAction.lockScreen ? HapticCue.medium : HapticCue.light,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      body: SlateBackdrop(
        intensity: 0.7,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              SlateSpacing.lg,
              SlateSpacing.md,
              SlateSpacing.lg,
              SlateSpacing.md,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Landscape is decided from the box this screen was actually
                // given rather than from MediaQuery, so it stays right on a
                // foldable, in split screen, and in a widget test that sets an
                // explicit surface size.
                final isLandscape =
                    constraints.maxWidth > constraints.maxHeight;

                return ListenableBuilder(
                  listenable: _connection,
                  builder: (context, _) {
                    final status = _connection.status;
                    final connected = status.isConnected;

                    return Column(
                      children: [
                        ConnectionHeader(
                          status: status,
                          onTap: _openConnect,
                          onSettings: _openSettings,
                          onKeyboard: _openKeyboard,
                          compact: isLandscape,
                        ),
                        SizedBox(
                          height: isLandscape ? SlateSpacing.sm : SlateSpacing.md,
                        ),
                        Expanded(
                          child: TrackpadPad(
                            engine: _engine,
                            visual: _visual,
                            enabled: connected,
                            disabledMessage: _DisabledOverlay(
                              status: status,
                              onConnect: _openConnect,
                              isLandscape: isLandscape,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: isLandscape ? SlateSpacing.xs : SlateSpacing.sm,
                        ),
                        ControlStrip(
                          enabled: connected,
                          compact: isLandscape,
                          onAction: _onSystemAction,
                        ),
                        SizedBox(
                          height: isLandscape ? SlateSpacing.xs : SlateSpacing.sm,
                        ),
                        TrackpadButtons(
                          enabled: connected,
                          compact: isLandscape,
                          onLeft: () => _engine.triggerButton(MouseButton.left),
                          onRight: () =>
                              _engine.triggerButton(MouseButton.right),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// What sits on the pad when there is nothing on the other end.
///
/// Rather than a disabled grey rectangle, it says what is missing and offers
/// the one action that fixes it.
class _DisabledOverlay extends StatelessWidget {
  const _DisabledOverlay({
    required this.status,
    required this.onConnect,
    required this.isLandscape,
  });

  final LinkStatus status;
  final VoidCallback onConnect;
  final bool isLandscape;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    if (status.isBusy) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SlateRadarPulse(
            size: isLandscape ? 84 : 120,
            child: Icon(
              Icons.desktop_windows_outlined,
              size: 26,
              color: theme.colors.textTertiary,
            ),
          ),
          const SizedBox(height: SlateSpacing.lg),
          Text(
            status.state == LinkState.reconnecting
                ? 'Reconnecting'
                : 'Connecting',
            style: theme.text.bodyStrong,
          ),
        ],
      );
    }

    // Scrollable, because a landscape pad is short and the empty state carries
    // a title, a paragraph, and a button.
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: SlateSpacing.xxl,
        vertical: isLandscape ? SlateSpacing.lg : SlateSpacing.xxl,
      ),
      child: SlateEmptyState(
        icon: Icons.desktop_windows_outlined,
        title: 'No computer connected',
        message:
            'Connect a computer running the slate companion and this surface '
            'becomes its trackpad.',
        action: SlateButton(
          label: 'Connect a computer',
          icon: Icons.add_rounded,
          style: SlateButtonStyle.primary,
          onPressed: onConnect,
        ),
      ),
    );
  }
}
