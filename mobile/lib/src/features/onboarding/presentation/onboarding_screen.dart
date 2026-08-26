import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_ui/slate_ui.dart';

import '../../../app/providers.dart';
import '../../connection/presentation/connect_screen.dart';
import 'onboarding_art.dart';

/// One page of the introduction.
class _Page {
  const _Page({required this.title, required this.body, required this.art});

  final String title;
  final String body;
  final Widget art;
}

/// First launch.
///
/// Four screens, each with one sentence and one piece of moving art that shows
/// rather than explains. The art is drawn rather than shipped as images: it
/// stays sharp at any size, it costs nothing to download, and it can be tinted
/// by the user's accent so the introduction already looks like their app.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _index = 0;

  static const List<_Page> _pages = [
    _Page(
      title: 'Your phone.\nNow your trackpad.',
      body:
          'Put your phone next to your keyboard and control your PC from the '
          'glass.',
      art: CursorArt(),
    ),
    _Page(
      title: 'Connect over Wi-Fi',
      body:
          'Your phone and your computer need to be on the same Wi-Fi network. '
          'Everything stays on your network — nothing goes to the internet.',
      art: LinkArt(),
    ),
    _Page(
      title: 'Move naturally',
      body:
          'Slide one finger to move the cursor. Slow is precise, fast covers '
          'the whole screen — exactly like a real trackpad.',
      art: MotionArt(),
    ),
    _Page(
      title: 'Gesture your way around',
      body:
          'Tap to click. Two fingers to scroll or right click. Three fingers '
          'to switch desktops.',
      art: GestureArt(),
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  bool get _isLast => _index == _pages.length - 1;

  void _next() {
    if (_isLast) {
      _finish();
      return;
    }
    _pageController.nextPage(
      duration: SlateMotion.slow,
      curve: SlateMotion.standard,
    );
  }

  Future<void> _finish() async {
    await ref.read(preferencesProvider).completeOnboarding();
    if (!mounted) return;

    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => const ConnectScreen(isFirstRun: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colors.canvas,
      body: SlateBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.all(SlateSpacing.md),
                  child: AnimatedOpacity(
                    duration: SlateMotion.fast,
                    opacity: _isLast ? 0 : 1,
                    child: SlateButton(
                      label: 'Skip',
                      style: SlateButtonStyle.ghost,
                      size: SlateButtonSize.small,
                      onPressed: _isLast ? null : _finish,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _pages.length,
                  onPageChanged: (index) => setState(() => _index = index),
                  itemBuilder: (context, index) =>
                      _PageView(page: _pages[index], isActive: index == _index),
                ),
              ),
              _PageDots(count: _pages.length, index: _index),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SlateSpacing.pageMobile,
                  SlateSpacing.xxl,
                  SlateSpacing.pageMobile,
                  SlateSpacing.xxl,
                ),
                child: SlateButton(
                  label: _isLast ? 'Find my computer' : 'Continue',
                  style: SlateButtonStyle.primary,
                  size: SlateButtonSize.large,
                  expand: true,
                  onPressed: _next,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageView extends StatelessWidget {
  const _PageView({required this.page, required this.isActive});

  final _Page page;

  /// The art only animates on the page in view; running four loops at once
  /// would keep the compositor busy for three screens nobody is looking at.
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    final art = OnboardingArtScope(
      isActive: isActive,
      // The art is drawn at a fixed 260x220. Scaling it down rather than
      // letting it overflow is what keeps it from painting over the title on a
      // short screen — it is vector, so it loses nothing by shrinking.
      child: FittedBox(fit: BoxFit.scaleDown, child: page.art),
    );

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(page.title, style: theme.text.display),
        const SizedBox(height: SlateSpacing.lg),
        Text(page.body, style: theme.text.bodyMuted),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SlateSpacing.pageMobile),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Landscape puts the art beside the copy instead of above it. Stacked
          // vertically there is not enough height for both, and squeezing the
          // art small enough to fit would leave it too small to read.
          if (constraints.maxWidth > constraints.maxHeight) {
            return Row(
              children: [
                Expanded(child: Center(child: art)),
                const SizedBox(width: SlateSpacing.xxl),
                Expanded(child: SingleChildScrollView(child: copy)),
              ],
            );
          }

          return Column(
            children: [
              Expanded(flex: 5, child: Center(child: art)),
              Expanded(
                flex: 3,
                child: SingleChildScrollView(
                  child: Align(alignment: Alignment.topLeft, child: copy),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = SlateTheme.of(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: SlateMotion.normal,
            curve: SlateMotion.standard,
            margin: const EdgeInsets.symmetric(horizontal: SlateSpacing.xs),
            width: i == index ? 22 : 6,
            height: 6,
            decoration: BoxDecoration(
              gradient: i == index ? theme.colors.accentGradient : null,
              color: i == index ? null : theme.colors.hairlineStrong,
              borderRadius: SlateRadius.allPill,
            ),
          ),
      ],
    );
  }
}
