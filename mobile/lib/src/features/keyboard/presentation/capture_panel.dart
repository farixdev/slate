import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart';

/// The field the system keyboard types into.
///
/// Visible on purpose. It shows a caret, it can be tapped to bring the keyboard
/// back, and it is the single source of truth for what has been sent — there is
/// no second copy that can drift out of step with it.
class CapturePanel extends StatelessWidget {
  const CapturePanel({
    required this.controller,
    required this.focusNode,
    required this.isConnected,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isConnected;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return SlateSurface(
      level: SlateSurfaceLevel.sunken,
      padding: const EdgeInsets.symmetric(
        horizontal: SlateSpacing.lg,
        vertical: SlateSpacing.md,
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: true,
        enabled: isConnected,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        // Autocorrect and suggestions stay on. They arrive as a replacement,
        // and the diff turns that into backspaces plus the new word — so a
        // correction made on the phone is made on the computer too.
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        textCapitalization: TextCapitalization.sentences,
        cursorColor: theme.colors.accent,
        style: theme.text.body.copyWith(height: 1.6),
        decoration: InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.zero,
          hintText: isConnected
              ? 'Type here and it appears on your computer'
              : 'Connect a computer to type on it',
          hintStyle: theme.text.body.copyWith(color: theme.colors.textTertiary),
        ),
      ),
    );
  }
}
