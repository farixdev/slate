import 'package:flutter/material.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

/// The keys a phone keyboard does not have.
///
/// Sits directly above the system keyboard, so it is competing for the small
/// strip of screen that is left. Everything here is sized for that: one scroll
/// row per group rather than a grid, short labels, and a function-key row that
/// stays collapsed until asked for — most people never need F7.
class KeyBar extends StatefulWidget {
  const KeyBar({
    required this.stickyModifiers,
    required this.enabled,
    required this.onKeyPressed,
    this.dense = false,
    super.key,
  });

  /// Which modifiers are currently latched, as a wire bitmask.
  final int stickyModifiers;

  final bool enabled;
  final void Function(KeyDefinition key) onKeyPressed;

  /// Collapses everything into a single scrolling row.
  ///
  /// For a landscape phone with the system keyboard up, where three stacked
  /// rows plus a header would not fit and the bar would end up below the
  /// bottom of the screen.
  final bool dense;

  @override
  State<KeyBar> createState() => _KeyBarState();
}

class _KeyBarState extends State<KeyBar> {
  bool _showFunctionKeys = false;

  bool _isLatched(KeyDefinition key) {
    final bit = switch (key.virtualKey) {
      VirtualKeys.control => KeyModifiers.control,
      VirtualKeys.shift => KeyModifiers.shift,
      VirtualKeys.alt => KeyModifiers.alt,
      VirtualKeys.meta => KeyModifiers.meta,
      _ => KeyModifiers.none,
    };
    return bit != KeyModifiers.none && widget.stickyModifiers & bit != 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return AnimatedOpacity(
      duration: SlateMotion.fast,
      opacity: widget.enabled ? 1 : 0.4,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colors.surface,
          border: Border(top: BorderSide(color: theme.colors.hairline)),
        ),
        padding: EdgeInsets.symmetric(
          vertical: widget.dense ? SlateSpacing.xs : SlateSpacing.sm,
        ),
        child: widget.dense ? _buildDense() : _buildFull(),
      ),
    );
  }

  /// Everything on one line, scrollable. Loses the grouping, keeps every key
  /// reachable — which matters more when there is no room for either.
  Widget _buildDense() {
    return _KeyRow(
      keys: [
        ...KeyboardLayout.modifiers,
        ...KeyboardLayout.arrows,
        ...KeyboardLayout.editing,
        ...KeyboardLayout.shortcuts,
        ...KeyboardLayout.functionKeys,
      ],
      enabled: widget.enabled,
      isLatched: _isLatched,
      onKeyPressed: widget.onKeyPressed,
      height: 36,
    );
  }

  Widget _buildFull() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _KeyRow(
          keys: KeyboardLayout.modifiers,
          enabled: widget.enabled,
          isLatched: _isLatched,
          onKeyPressed: widget.onKeyPressed,
          trailing: _FunctionToggle(
            expanded: _showFunctionKeys,
            onTap: () => setState(() => _showFunctionKeys = !_showFunctionKeys),
          ),
        ),
        _KeyRow(
          keys: [...KeyboardLayout.arrows, ...KeyboardLayout.editing],
          enabled: widget.enabled,
          isLatched: _isLatched,
          onKeyPressed: widget.onKeyPressed,
        ),
        _KeyRow(
          keys: KeyboardLayout.shortcuts,
          enabled: widget.enabled,
          isLatched: _isLatched,
          onKeyPressed: widget.onKeyPressed,
        ),
        // Collapsed by default. Twelve function keys would otherwise take a
        // third of the bar to serve a small minority of uses.
        AnimatedSize(
          duration: SlateMotion.normal,
          curve: SlateMotion.standard,
          alignment: Alignment.topCenter,
          child: _showFunctionKeys
              ? _KeyRow(
                  keys: KeyboardLayout.functionKeys,
                  enabled: widget.enabled,
                  isLatched: _isLatched,
                  onKeyPressed: widget.onKeyPressed,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// One horizontally scrolling row of keys.
class _KeyRow extends StatelessWidget {
  const _KeyRow({
    required this.keys,
    required this.enabled,
    required this.isLatched,
    required this.onKeyPressed,
    this.trailing,
    this.height = 44,
  });

  final List<KeyDefinition> keys;
  final bool enabled;
  final bool Function(KeyDefinition key) isLatched;
  final void Function(KeyDefinition key) onKeyPressed;
  final Widget? trailing;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.md),
              children: [
                for (final key in keys)
                  Padding(
                    padding: const EdgeInsets.only(right: SlateSpacing.sm),
                    child: _KeyButton(
                      definition: key,
                      latched: isLatched(key),
                      enabled: enabled,
                      onPressed: () => onKeyPressed(key),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[
            trailing!,
            const SizedBox(width: SlateSpacing.md),
          ],
        ],
      ),
    );
  }
}

class _KeyButton extends StatefulWidget {
  const _KeyButton({
    required this.definition,
    required this.latched,
    required this.enabled,
    required this.onPressed,
  });

  final KeyDefinition definition;

  /// True when this is a modifier that is currently held.
  final bool latched;

  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<_KeyButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final colors = theme.colors;
    final isModifier = widget.definition.group == KeyGroup.modifier;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // The press highlight appears immediately, but the key is only sent on a
      // completed tap. These rows scroll horizontally, and firing on touch-down
      // would type a key every time the user flicked the bar sideways to reach
      // another one — the scroll gesture wins the arena and cancels this.
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.enabled ? widget.onPressed : null,
      child: AnimatedScale(
        duration: SlateMotion.instant,
        scale: _pressed ? 0.94 : 1,
        child: AnimatedContainer(
          duration: SlateMotion.fast,
          constraints: const BoxConstraints(minWidth: 46),
          padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.md),
          decoration: BoxDecoration(
            // A latched modifier wears the accent, because "is Ctrl still
            // down?" is the one question this bar has to answer at a glance.
            gradient: widget.latched ? colors.accentGradient : null,
            color: widget.latched
                ? null
                : (_pressed ? colors.surfaceRaised : colors.surfaceSunken),
            borderRadius: SlateRadius.allSm,
            border: Border.all(
              color: widget.latched ? const Color(0x00000000) : colors.hairline,
            ),
            boxShadow: widget.latched ? theme.accentBloom : SlateElevation.none,
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              widget.definition.label,
              style: theme.text.caption.copyWith(
                color: widget.latched
                    ? colors.accentInk
                    : (isModifier ? colors.textPrimary : colors.textSecondary),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows and hides the function key row.
class _FunctionToggle extends StatelessWidget {
  const _FunctionToggle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: SlateMotion.fast,
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.md),
        decoration: BoxDecoration(
          color: expanded
              ? theme.colors.accentWash(0.12)
              : theme.colors.surfaceSunken,
          borderRadius: SlateRadius.allSm,
          border: Border.all(
            color: expanded
                ? theme.colors.accentWash(0.3)
                : theme.colors.hairline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Fn',
              style: theme.text.caption.copyWith(
                color: expanded
                    ? theme.colors.accent
                    : theme.colors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: SlateSpacing.xxs),
            AnimatedRotation(
              duration: SlateMotion.fast,
              turns: expanded ? 0.5 : 0,
              child: Icon(
                Icons.expand_more_rounded,
                size: 15,
                color: expanded
                    ? theme.colors.accent
                    : theme.colors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
