import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import '../domain/connection_controller.dart';

/// Raises the pairing sheet and waits for it to close.
Future<void> showPairingSheet(
  BuildContext context,
  ConnectionController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => _PairingSheet(controller: controller),
  );
}

/// Where the user types the six digits shown on their computer.
///
/// The code exists so that being on the same Wi-Fi is not enough to take over
/// someone's mouse — a human has to be at the computer and read it off the
/// screen. The sheet's job is to make that one step feel like two seconds of
/// work rather than a security checkpoint.
class _PairingSheet extends StatefulWidget {
  const _PairingSheet({required this.controller});

  final ConnectionController controller;

  @override
  State<_PairingSheet> createState() => _PairingSheetState();
}

class _PairingSheetState extends State<_PairingSheet> {
  final List<TextEditingController> _fields = List.generate(
    PairingCrypto.pairingCodeDigits,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(
    PairingCrypto.pairingCodeDigits,
    (_) => FocusNode(),
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusNodes.first.requestFocus(),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    for (final field in _fields) {
      field.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;

    if (widget.controller.isConnected) {
      Navigator.of(context).maybePop();
      return;
    }

    // A refused code clears the boxes and puts the cursor back at the start, so
    // retrying is immediate rather than a delete-six-times chore.
    final failure = widget.controller.pairingPrompt?.lastFailure;
    if (failure == RejectionReason.invalidCode) {
      _clearFields();
    }
    setState(() {});
  }

  void _clearFields() {
    for (final field in _fields) {
      field.clear();
    }
    _focusNodes.first.requestFocus();
  }

  String get _code => _fields.map((field) => field.text).join();

  void _onDigitChanged(int index, String value) {
    // Handle a paste of the whole code into one box, which is what happens
    // when the user copies it from somewhere.
    if (value.length > 1) {
      final digits = PairingCrypto.normalisePairingCode(value);
      for (var i = 0; i < _fields.length; i++) {
        _fields[i].text = i < digits.length ? digits[i] : '';
      }
      _maybeSubmit();
      return;
    }

    if (value.isNotEmpty && index < _fields.length - 1) {
      _focusNodes[index + 1].requestFocus();
    }
    _maybeSubmit();
    setState(() {});
  }

  void _maybeSubmit() {
    if (_code.length != PairingCrypto.pairingCodeDigits) return;

    FocusScope.of(context).unfocus();
    // Submits itself on the sixth digit. Making the user reach for a button
    // after typing a code they can already see is complete would be busywork.
    widget.controller.submitPairingCode(_code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);
    final prompt = widget.controller.pairingPrompt;
    final serverName = prompt?.server.name ?? 'your computer';
    final failure = prompt?.lastFailure;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: theme.colors.surface,
          borderRadius: const BorderRadius.vertical(top: SlateRadius.xl),
          border: Border.all(color: theme.colors.hairline),
        ),
        padding: const EdgeInsets.fromLTRB(
          SlateSpacing.pageMobile,
          SlateSpacing.md,
          SlateSpacing.pageMobile,
          SlateSpacing.xxxl,
        ),
        child: SafeArea(
          top: false,
          // Scrollable, because a landscape phone with the number pad up has
          // barely a hundred points of room — without this the Pair and Cancel
          // buttons sit below the bottom of the screen and pairing cannot be
          // completed at all.
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colors.hairlineStrong,
                    borderRadius: SlateRadius.allPill,
                  ),
                ),
                const SizedBox(height: SlateSpacing.xxl),
                Text('Pair with $serverName', style: theme.text.title),
                const SizedBox(height: SlateSpacing.sm),
                Text(
                  prompt?.pairingOpen == false
                      ? 'This computer is not accepting new devices right now. '
                            'Open the slate companion on it and choose Add a phone.'
                      : 'Enter the six digits shown on your computer.',
                  textAlign: TextAlign.center,
                  style: theme.text.bodyMuted,
                ),
                const SizedBox(height: SlateSpacing.xxl),
                _CodeFields(
                  fields: _fields,
                  focusNodes: _focusNodes,
                  onChanged: _onDigitChanged,
                  hasError: failure == RejectionReason.invalidCode,
                  enabled: prompt?.pairingOpen ?? true,
                ),
                if (failure != null) ...[
                  const SizedBox(height: SlateSpacing.lg),
                  _FailureNotice(
                    reason: failure,
                    attemptsRemaining: prompt?.attemptsRemaining ?? 0,
                  ),
                ],
                const SizedBox(height: SlateSpacing.xxl),
                SlateButton(
                  label: 'Pair',
                  style: SlateButtonStyle.primary,
                  size: SlateButtonSize.large,
                  expand: true,
                  busy: widget.controller.isSubmittingCode,
                  onPressed:
                      _code.length == PairingCrypto.pairingCodeDigits &&
                          !widget.controller.isSubmittingCode
                      ? _maybeSubmit
                      : null,
                ),
                const SizedBox(height: SlateSpacing.md),
                SlateButton(
                  label: 'Cancel',
                  style: SlateButtonStyle.ghost,
                  expand: true,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Six single-digit boxes.
///
/// Six separate fields rather than one text box: it shows how many digits are
/// expected without a word of instruction, and each entry advances by itself.
class _CodeFields extends StatelessWidget {
  const _CodeFields({
    required this.fields,
    required this.focusNodes,
    required this.onChanged,
    required this.hasError,
    required this.enabled,
  });

  final List<TextEditingController> fields;
  final List<FocusNode> focusNodes;
  final void Function(int index, String value) onChanged;
  final bool hasError;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < fields.length; i++) ...[
          // A wider gap in the middle mirrors how the code is shown on the
          // desktop, so the two read as the same thing.
          if (i == 3) const SizedBox(width: SlateSpacing.lg),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.xs),
              child: _DigitBox(
                controller: fields[i],
                focusNode: focusNodes[i],
                onChanged: (value) => onChanged(i, value),
                onBackspace: () {
                  if (fields[i].text.isEmpty && i > 0) {
                    focusNodes[i - 1].requestFocus();
                    fields[i - 1].clear();
                  }
                },
                hasError: hasError,
                enabled: enabled,
                theme: theme,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DigitBox extends StatelessWidget {
  const _DigitBox({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onBackspace,
    required this.hasError,
    required this.enabled,
    required this.theme,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onBackspace;
  final bool hasError;
  final bool enabled;
  final SlateThemeData theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final filled = controller.text.isNotEmpty;

    return KeyboardListener(
      focusNode: FocusNode(skipTraversal: true),
      onKeyEvent: (event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.backspace) {
          onBackspace();
        }
      },
      child: AnimatedContainer(
        duration: SlateMotion.fast,
        height: 62,
        decoration: BoxDecoration(
          color: colors.surfaceSunken,
          borderRadius: SlateRadius.allMd,
          border: Border.all(
            color: hasError
                ? colors.danger
                : filled
                ? colors.accent
                : colors.hairline,
            width: filled || hasError ? 1.6 : 1,
          ),
        ),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          maxLength: 1,
          showCursor: false,
          style: theme.text.metric.copyWith(fontSize: 24),
          decoration: const InputDecoration(
            counterText: '',
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// Explains a refused attempt in plain words.
///
/// Every branch names something the user can do next. "Authentication failed"
/// would be accurate and useless.
class _FailureNotice extends StatelessWidget {
  const _FailureNotice({required this.reason, required this.attemptsRemaining});

  final RejectionReason reason;
  final int attemptsRemaining;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    final message = switch (reason) {
      RejectionReason.invalidCode =>
        attemptsRemaining > 0
            ? 'That code was not right. $attemptsRemaining '
                  '${attemptsRemaining == 1 ? 'try' : 'tries'} left before the '
                  'computer generates a new one.'
            : 'That code was not right.',
      RejectionReason.tooManyAttempts =>
        'Too many attempts. Your computer has generated a fresh code — read '
            'the new one off the screen and try again.',
      RejectionReason.pairingNotOpen =>
        'This computer is not accepting new devices. Open the slate companion '
            'on it and choose Add a phone.',
      RejectionReason.protocolMismatch =>
        'The phone and the computer are running different versions of slate. '
            'Update both and try again.',
      _ => 'Pairing did not complete. Try again.',
    };

    return Container(
      padding: const EdgeInsets.all(SlateSpacing.md),
      decoration: BoxDecoration(
        color: theme.colors.danger.withValues(alpha: 0.09),
        borderRadius: SlateRadius.allMd,
        border: Border.all(color: theme.colors.danger.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: theme.colors.danger,
          ),
          const SizedBox(width: SlateSpacing.md),
          Expanded(
            child: Text(
              message,
              style: theme.text.caption.copyWith(
                color: theme.colors.textPrimary,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
