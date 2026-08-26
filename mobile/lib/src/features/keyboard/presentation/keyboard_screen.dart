// Flutter exports a `KeyEvent` of its own for hardware keyboards. This
// screen only ever means the protocol's, so the framework's is hidden
// rather than every use site being prefixed.
import 'package:flutter/material.dart' hide KeyEvent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';
import '../../../services/feedback_service.dart';
import '../../connection/domain/connection_controller.dart';
import '../../trackpad/domain/gesture_engine.dart';
import '../domain/text_diff.dart';
import 'capture_panel.dart';
import 'key_bar.dart';

/// Types on the computer from the phone.
///
/// The system keyboard does the typing. That is the whole design: it already
/// knows the user's language, their autocorrect, their emoji, their swipe
/// input, and their muscle memory, and no keyboard drawn inside this app would
/// be anything but a worse copy. So a field captures whatever the system
/// produces, the difference between one value and the next is worked out, and
/// the result goes to the PC — text injected there with `KEYEVENTF_UNICODE`,
/// which is independent of the PC's own keyboard layout.
///
/// The field is deliberately **visible**. An earlier version hid it offstage
/// behind a read-only echo panel, and that one decision caused most of the
/// problems this screen has had: nothing could restore focus once the keyboard
/// was dismissed, the echo could drift out of step with what had actually been
/// sent, and emptying the buffer left the field with nothing for the next
/// backspace to delete, so it was silently swallowed. A real field is its own
/// source of truth — tapping it brings the keyboard back, the caret shows where
/// input is going, and there is only one piece of state to keep honest.
///
/// What the app adds on top is the half a phone keyboard does not have:
/// modifiers that stay down, arrows, function keys, and the editing keys.
class KeyboardScreen extends ConsumerStatefulWidget {
  const KeyboardScreen({super.key});

  @override
  ConsumerState<KeyboardScreen> createState() => _KeyboardScreenState();
}

class _KeyboardScreenState extends ConsumerState<KeyboardScreen> {
  final TextEditingController _capture = TextEditingController();
  final FocusNode _focus = FocusNode();

  late final ConnectionController _connection;
  late final FeedbackService _feedback;

  /// The last value seen, so the next one can be diffed against it.
  String _previous = '';

  /// Suppresses the change listener while the field is rewritten from code, so
  /// a trim or a rollback is not mistaken for the user typing.
  bool _rewriting = false;

  /// Modifiers held down by the sticky buttons, as a wire bitmask.
  int _stickyModifiers = KeyModifiers.none;

  /// Length at which the buffer is trimmed.
  ///
  /// Generous, because a trim is the only moment the local field and the PC's
  /// caret can disagree, so there is no reason to reach it often.
  static const int _trimThreshold = 2000;

  /// How much to keep when trimming.
  ///
  /// Never zero. Emptying the field is what made backspace stop working: the
  /// PC's caret is still after everything already sent, so a backspace against
  /// an empty field changes nothing, produces no diff, and sends no keystroke.
  static const int _trimKeepTail = 500;

  @override
  void initState() {
    super.initState();
    _connection = ref.read(connectionProvider);
    _feedback = ref.read(feedbackProvider);
    _capture.addListener(_onCaptureChanged);
  }

  @override
  void dispose() {
    _capture
      ..removeListener(_onCaptureChanged)
      ..dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _isConnected => _connection.isConnected;

  void _onCaptureChanged() {
    if (_rewriting) return;

    final next = _capture.text;
    final edit = TextDiff.between(_previous, next);
    if (edit.isEmpty) return;

    // A latched modifier turns the next typed letter into a chord rather than
    // a character: Ctrl then "c" has to be Ctrl+C, not a literal c.
    if (_stickyModifiers != KeyModifiers.none && _consumeModifierChord(edit)) {
      return;
    }

    _previous = next;

    for (var i = 0; i < edit.backspaces; i++) {
      _send(const KeyEvent(VirtualKeys.backspace));
    }
    _sendInserted(edit.inserted);

    // Any typing clears a latched modifier, even when it was not a chord.
    // Leaving it set would silently attach it to whatever key came next.
    if (_stickyModifiers != KeyModifiers.none) _clearModifiers();

    if (next.length > _trimThreshold) _trimCapture();
  }

  /// Handles a single letter typed while a modifier is latched.
  ///
  /// Returns whether the edit was consumed. The character is rolled back out of
  /// the field, so the local buffer and the PC do not disagree about what is
  /// there — otherwise the next backspace would delete something on the phone
  /// that was never typed on the computer.
  bool _consumeModifierChord(TextEdit edit) {
    if (edit.backspaces != 0 || edit.inserted.length != 1) return false;

    final key = VirtualKeys.letter(edit.inserted);
    if (key == 0) return false;

    _send(KeyEvent(key, modifiers: _stickyModifiers));
    _feedback.play(HapticCue.light);
    _clearModifiers();
    _rewriteField(_previous);
    return true;
  }

  /// Splits inserted text so newlines become real Return keys.
  ///
  /// A newline sent as a character is U+000A, which most Windows applications
  /// ignore — the key they respond to is `VK_RETURN`. Without this split,
  /// pressing Enter on the phone would appear to do nothing at all.
  void _sendInserted(String inserted) {
    if (inserted.isEmpty) return;

    final segments = inserted.split('\n');
    for (var i = 0; i < segments.length; i++) {
      if (segments[i].isNotEmpty) _send(TextInputEvent(segments[i]));
      if (i < segments.length - 1) _send(const KeyEvent(VirtualKeys.enter));
    }
  }

  /// Trims the buffer, keeping a tail rather than emptying it.
  void _trimCapture() {
    final text = _capture.text;
    if (text.length <= _trimKeepTail) return;

    _rewriteField(text.substring(text.length - _trimKeepTail));
  }

  /// Replaces the field's contents from code, without it looking like typing.
  void _rewriteField(String value) {
    _rewriting = true;
    _capture.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _previous = value;
    _rewriting = false;
  }

  /// Sends a key from the bar, applying and then clearing any sticky modifier.
  void _onKeyPressed(KeyDefinition key) {
    if (key.group == KeyGroup.modifier) {
      _toggleModifier(key);
      return;
    }

    _send(
      KeyEvent(key.virtualKey, modifiers: _stickyModifiers | key.modifiers),
    );
    _feedback.play(HapticCue.light);
    if (_stickyModifiers != KeyModifiers.none) _clearModifiers();
  }

  void _toggleModifier(KeyDefinition key) {
    final bit = switch (key.virtualKey) {
      VirtualKeys.control => KeyModifiers.control,
      VirtualKeys.shift => KeyModifiers.shift,
      VirtualKeys.alt => KeyModifiers.alt,
      VirtualKeys.meta => KeyModifiers.meta,
      _ => KeyModifiers.none,
    };
    if (bit == KeyModifiers.none) return;

    setState(() => _stickyModifiers ^= bit);
    _feedback.play(HapticCue.selection);
  }

  void _clearModifiers() {
    if (!mounted) return;
    setState(() => _stickyModifiers = KeyModifiers.none);
  }

  void _send(InputEvent event) {
    if (!_isConnected) return;
    _connection.connection.send(event);
  }

  /// Empties the buffer at the user's request.
  ///
  /// Only clears what is on the phone. Nothing is deleted on the computer, so
  /// its caret stays where it is — which is why this reseeds to empty rather
  /// than trimming: the user has said this text is finished with.
  void _clearBuffer() {
    _rewriteField('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      // The system keyboard covers the bottom of the screen; resizing is what
      // keeps the key bar directly above it rather than underneath it.
      resizeToAvoidBottomInset: true,
      body: SlateBackdrop(
        intensity: 0.5,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // A landscape phone with the system keyboard up can leave under
              // 200dp for all of this. The bar collapses to one dense row
              // instead of pushing itself off the bottom of the screen.
              final isTight = constraints.maxHeight < 300;

              return ListenableBuilder(
                listenable: _connection,
                builder: (context, _) => Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        SlateSpacing.lg,
                        isTight ? SlateSpacing.xs : SlateSpacing.md,
                        SlateSpacing.lg,
                        isTight ? SlateSpacing.xs : SlateSpacing.md,
                      ),
                      child: SlateHeader(
                        title: 'Keyboard',
                        subtitle: isTight
                            ? null
                            : (_isConnected
                                  ? 'Typing on ${_connection.computer?.name ?? 'your computer'}'
                                  : 'Not connected'),
                        compact: true,
                        leading: SlateIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Back to the trackpad',
                          size: isTight ? 36 : 40,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        actions: [
                          SlateIconButton(
                            icon: Icons.backspace_outlined,
                            tooltip: 'Clear this box',
                            size: isTight ? 36 : 40,
                            onPressed: _clearBuffer,
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SlateSpacing.lg,
                        ),
                        child: CapturePanel(
                          controller: _capture,
                          focusNode: _focus,
                          isConnected: _isConnected,
                        ),
                      ),
                    ),
                    SizedBox(height: isTight ? SlateSpacing.xs : SlateSpacing.md),
                    KeyBar(
                      stickyModifiers: _stickyModifiers,
                      enabled: _isConnected,
                      dense: isTight,
                      onKeyPressed: _onKeyPressed,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
