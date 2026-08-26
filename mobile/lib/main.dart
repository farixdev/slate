import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app/slate_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // The trackpad reaches the edges of the screen, so the system bars are drawn
  // over the content rather than beside it. Anything less would leave a band of
  // dead surface exactly where a thumb naturally rests.
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.edgeToEdge,
    overlays: SystemUiOverlay.values,
  );

  // All four orientations. A phone propped in a landscape stand beside a
  // keyboard is a perfectly reasonable way to use a trackpad, and it gives the
  // surface a shape closer to a real one. Upside-down portrait is included so a
  // phone lying flat on a desk works whichever way round it was put down.
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  runApp(const ProviderScope(child: SlateApp()));
}
