import 'package:flutter/material.dart';
import 'package:slate_ui/slate_ui.dart';

/// The common frame every desktop page sits in.
///
/// One place for the page margins, the header, and the maximum content width.
/// The width cap matters on a wide monitor: a settings row stretched across
/// 1600 pixels puts its label and its switch so far apart that the eye loses
/// the connection between them.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
    this.maxWidth = 780,
    super.key,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SlateSpacing.pageDesktop,
        SlateSpacing.xl,
        SlateSpacing.pageDesktop,
        SlateSpacing.giant,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SlateHeader(title: title, subtitle: subtitle, actions: actions),
              const SizedBox(height: SlateSpacing.xxl),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
