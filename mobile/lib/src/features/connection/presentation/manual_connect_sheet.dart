import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';

/// An address the user typed by hand.
class ManualTarget {
  const ManualTarget({required this.host, required this.port});

  final String host;
  final int port;
}

/// Asks for an IP address.
Future<ManualTarget?> showManualConnectSheet(BuildContext context) {
  return showModalBottomSheet<ManualTarget>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const _ManualConnectSheet(),
  );
}

/// The escape hatch when discovery does not work.
///
/// Some networks — guest Wi-Fi, enterprise APs with client isolation, a few VPN
/// stacks — drop the broadcast and multicast traffic discovery relies on. That
/// is not something the app can fix, so it has to offer a path that does not
/// need discovery at all rather than leaving the user stuck at an empty list.
class _ManualConnectSheet extends StatefulWidget {
  const _ManualConnectSheet();

  @override
  State<_ManualConnectSheet> createState() => _ManualConnectSheetState();
}

class _ManualConnectSheetState extends State<_ManualConnectSheet> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: '$kDefaultServerPort',
  );
  final FocusNode _hostFocus = FocusNode();

  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _hostFocus.requestFocus(),
    );
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _hostFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());

    // Validate here rather than letting a bad address fail as a connection
    // timeout six seconds later. A typo should be reported as a typo.
    if (host.isEmpty) {
      setState(() => _error = 'Enter the address shown on your computer.');
      return;
    }
    if (!_looksLikeHost(host)) {
      setState(
        () => _error =
            'That does not look like an IP address or a computer '
            'name.',
      );
      return;
    }
    if (port == null || port <= 0 || port > 65535) {
      setState(() => _error = 'The port must be a number between 1 and 65535.');
      return;
    }

    Navigator.of(context).pop(ManualTarget(host: host, port: port));
  }

  /// A light sanity check: an IPv4 address, or something that could be a
  /// hostname. Deliberately permissive, since a hostname on a local network can
  /// take a lot of shapes.
  static bool _looksLikeHost(String value) {
    final ipv4 = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
    if (ipv4.hasMatch(value)) {
      return value
          .split('.')
          .every((part) => (int.tryParse(part) ?? 999) <= 255);
    }
    return RegExp(r'^[A-Za-z0-9][A-Za-z0-9\-._]*$').hasMatch(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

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
          // Scrollable for the same reason as the pairing sheet: with a
          // keyboard up in landscape there is not enough height for the fields
          // and the Connect button both.
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colors.hairlineStrong,
                      borderRadius: SlateRadius.allPill,
                    ),
                  ),
                ),
                const SizedBox(height: SlateSpacing.xxl),
                Text('Connect manually', style: theme.text.title),
                const SizedBox(height: SlateSpacing.sm),
                Text(
                  'The slate companion shows this computer’s address on its '
                  'dashboard.',
                  style: theme.text.bodyMuted,
                ),
                const SizedBox(height: SlateSpacing.xxl),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: _Field(
                        label: 'Address',
                        hint: '192.168.1.20',
                        controller: _hostController,
                        focusNode: _hostFocus,
                        keyboardType: TextInputType.url,
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(width: SlateSpacing.md),
                    Expanded(
                      child: _Field(
                        label: 'Port',
                        hint: '$kDefaultServerPort',
                        controller: _portController,
                        keyboardType: TextInputType.number,
                        formatters: [FilteringTextInputFormatter.digitsOnly],
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: SlateSpacing.md),
                  Text(
                    _error!,
                    style: theme.text.caption.copyWith(
                      color: theme.colors.danger,
                    ),
                  ),
                ],
                const SizedBox(height: SlateSpacing.xxl),
                SlateButton(
                  label: 'Connect',
                  style: SlateButtonStyle.primary,
                  size: SlateButtonSize.large,
                  expand: true,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.hint,
    required this.controller,
    required this.keyboardType,
    this.focusNode,
    this.formatters,
    this.onSubmitted,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final TextInputType keyboardType;
  final FocusNode? focusNode;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.text.overline),
        const SizedBox(height: SlateSpacing.sm),
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.lg),
          decoration: BoxDecoration(
            color: theme.colors.surfaceSunken,
            borderRadius: SlateRadius.allMd,
            border: Border.all(color: theme.colors.hairline),
          ),
          child: Center(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              keyboardType: keyboardType,
              inputFormatters: formatters,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.go,
              style: theme.text.bodyStrong.copyWith(
                fontFamilyFallback: SlateTypography.monoFallback,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: theme.text.body.copyWith(
                  color: theme.colors.textTertiary,
                  fontFamilyFallback: SlateTypography.monoFallback,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
