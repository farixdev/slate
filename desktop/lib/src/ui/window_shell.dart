import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../networking/trackpad_server.dart';
import 'pages/dashboard_page.dart';
import 'pages/devices_page.dart';
import 'pages/diagnostics_page.dart';
import 'pages/settings_page.dart';
import 'providers.dart';

/// The window: title bar, sidebar, and the selected page.
///
/// The native title bar is hidden and redrawn here, so the companion looks like
/// the phone app rather than like a stock Windows dialog. That means taking on
/// three jobs Windows would otherwise do — dragging, the window buttons, and
/// closing to the tray instead of quitting — which is what the rest of this
/// file is.
class WindowShell extends ConsumerStatefulWidget {
  const WindowShell({super.key});

  @override
  ConsumerState<WindowShell> createState() => _WindowShellState();
}

class _WindowShellState extends ConsumerState<WindowShell> with WindowListener {
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  /// The close button hides rather than quits.
  ///
  /// A trackpad companion that exits when its window is closed would stop the
  /// phone working, which is never what closing a window means. Quitting is an
  /// explicit choice, available from the tray.
  @override
  Future<void> onWindowClose() async {
    final settings = ref.read(settingsProvider);
    if (!settings.minimiseToTray) {
      await ref.read(hostProvider).stop();
      await windowManager.destroy();
      return;
    }

    await windowManager.hide();
    await windowManager.setSkipTaskbar(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final page = ref.watch(pageProvider);

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      body: SlateBackdrop(
        intensity: 0.8,
        child: Column(
          children: [
            const _TitleBar(),
            Expanded(
              child: Row(
                children: [
                  const _Sidebar(),
                  Expanded(
                    child: ClipRect(
                      // Cross-fades and lifts slightly, so switching pages
                      // reads as a change of view rather than a hard cut.
                      child: AnimatedSwitcher(
                        duration: SlateMotion.normal,
                        switchInCurve: SlateMotion.enter,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.015),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(page),
                          child: switch (page) {
                            DesktopPage.dashboard => const DashboardPage(),
                            DesktopPage.devices => const DevicesPage(),
                            DesktopPage.settings => const SettingsPage(),
                            DesktopPage.diagnostics => const DiagnosticsPage(),
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The drawn title bar.
class _TitleBar extends ConsumerWidget {
  const _TitleBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = SlateTheme.of(context);
    final server = ref.watch(serverProvider);

    return SizedBox(
      height: 44,
      // The whole strip drags the window, minus the buttons, which matches
      // what a real title bar does.
      child: DragToMoveArea(
        child: Row(
          children: [
            const SizedBox(width: SlateSpacing.lg),
            const _Mark(size: 18),
            const SizedBox(width: SlateSpacing.sm),
            Text(
              'slate',
              style: theme.text.caption.copyWith(
                color: theme.colors.textSecondary,
                letterSpacing: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            ListenableBuilder(
              listenable: server,
              builder: (context, _) => _ConnectionChip(server: server),
            ),
            const SizedBox(width: SlateSpacing.md),
            const _WindowButtons(),
          ],
        ),
      ),
    );
  }
}

/// A live status chip in the title bar, so the state is visible on whichever
/// page the user is looking at.
class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.server});

  final TrackpadServer server;

  @override
  Widget build(BuildContext context) {
    final session = server.activeSession;

    if (session != null && session.isActive) {
      return SlateStatusPill(
        label: session.device?.name ?? 'Connected',
        tone: SlateStatusTone.live,
        detail: '${session.metrics.smoothedRttMillis.round()} ms',
      );
    }
    if (!server.status.isListening) {
      return const SlateStatusPill(
        label: 'Not listening',
        tone: SlateStatusTone.bad,
      );
    }
    return const SlateStatusPill(
      label: 'Waiting for a phone',
      tone: SlateStatusTone.neutral,
    );
  }
}

/// Minimise, maximise, and close.
///
/// Drawn rather than borrowed so they match the rest of the window, and sized
/// to the Windows convention so muscle memory still lands on them.
class _WindowButtons extends StatelessWidget {
  const _WindowButtons();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _WindowButton(
          icon: Icons.remove_rounded,
          tooltip: 'Minimise',
          onPressed: windowManager.minimize,
        ),
        _WindowButton(
          icon: Icons.crop_square_rounded,
          tooltip: 'Maximise',
          onPressed: () async {
            if (await windowManager.isMaximized()) {
              await windowManager.unmaximize();
            } else {
              await windowManager.maximize();
            }
          },
        ),
        _WindowButton(
          icon: Icons.close_rounded,
          tooltip: 'Close to tray',
          isDanger: true,
          onPressed: windowManager.close,
        ),
      ],
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isDanger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isDanger;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: SlateMotion.instant,
            width: 46,
            height: 44,
            color: _hovered
                ? (widget.isDanger
                      ? colors.danger.withValues(alpha: 0.85)
                      : colors.surfaceRaised)
                : const Color(0x00000000),
            child: Icon(
              widget.icon,
              size: 16,
              color: _hovered && widget.isDanger
                  ? Colors.white
                  : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The left navigation rail.
class _Sidebar extends ConsumerWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = SlateTheme.of(context);
    final current = ref.watch(pageProvider);
    final pairing = ref.watch(pairingProvider);

    return Container(
      width: 208,
      padding: const EdgeInsets.fromLTRB(
        SlateSpacing.md,
        SlateSpacing.sm,
        SlateSpacing.md,
        SlateSpacing.lg,
      ),
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: theme.colors.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final page in DesktopPage.values)
            _SidebarItem(
              page: page,
              isSelected: page == current,
              onTap: () => ref.read(pageProvider.notifier).select(page),
            ),
          const Spacer(),
          ListenableBuilder(
            listenable: pairing,
            builder: (context, _) => pairing.isOpen
                ? _PairingHint(theme: theme)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.page,
    required this.isSelected,
    required this.onTap,
  });

  final DesktopPage page;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  IconData get _icon => switch (widget.page) {
    DesktopPage.dashboard => Icons.touch_app_outlined,
    DesktopPage.devices => Icons.smartphone_rounded,
    DesktopPage.settings => Icons.tune_rounded,
    DesktopPage.diagnostics => Icons.monitor_heart_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: SlateSpacing.xs),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: SlateMotion.fast,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.md),
            decoration: BoxDecoration(
              color: widget.isSelected
                  ? colors.surfaceRaised
                  : _hovered
                  ? colors.textPrimary.withValues(alpha: 0.035)
                  : const Color(0x00000000),
              borderRadius: SlateRadius.allSm,
              border: Border.all(
                color: widget.isSelected
                    ? colors.hairline
                    : const Color(0x00000000),
              ),
            ),
            child: Row(
              children: [
                // A short accent bar marks the selected item, which is quieter
                // than tinting the whole row and reads faster.
                AnimatedContainer(
                  duration: SlateMotion.fast,
                  width: 3,
                  height: widget.isSelected ? 16 : 0,
                  decoration: BoxDecoration(
                    gradient: colors.accentGradient,
                    borderRadius: SlateRadius.allPill,
                  ),
                ),
                SizedBox(width: widget.isSelected ? SlateSpacing.md : 0),
                Icon(
                  _icon,
                  size: 17,
                  color: widget.isSelected
                      ? colors.textPrimary
                      : colors.textTertiary,
                ),
                const SizedBox(width: SlateSpacing.md),
                Text(
                  widget.page.label,
                  style: theme.text.label.copyWith(
                    color: widget.isSelected
                        ? colors.textPrimary
                        : colors.textSecondary,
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

/// A quiet reminder in the sidebar that the computer is open for pairing.
///
/// Worth surfacing because it is a security-relevant state the user may have
/// forgotten they left on.
class _PairingHint extends StatelessWidget {
  const _PairingHint({required this.theme});

  final SlateThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SlateSpacing.md),
      decoration: BoxDecoration(
        color: theme.colors.accentWash(0.08),
        borderRadius: SlateRadius.allSm,
        border: Border.all(color: theme.colors.accentWash(0.2)),
      ),
      child: Row(
        children: [
          SlateStatusDot(tone: SlateStatusTone.working, size: 6),
          const SizedBox(width: SlateSpacing.xs),
          Expanded(
            child: Text(
              'Ready to pair',
              style: theme.text.caption.copyWith(color: theme.colors.accent),
            ),
          ),
        ],
      ),
    );
  }
}

/// The slate mark, matching the phone app and the tray icon.
class _Mark extends StatelessWidget {
  const _Mark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Container(
      width: size,
      height: size * 0.8,
      decoration: BoxDecoration(
        color: theme.colors.surfaceRaised,
        borderRadius: BorderRadius.circular(size * 0.22),
        border: Border.all(color: theme.colors.hairlineStrong, width: 0.8),
      ),
      child: Align(
        alignment: const Alignment(0.4, -0.2),
        child: Container(
          width: size * 0.24,
          height: size * 0.24,
          decoration: BoxDecoration(
            gradient: theme.colors.accentGradient,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
