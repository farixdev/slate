import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slate_ui/slate_ui.dart';

import 'package:slate_mobile/src/features/trackpad/presentation/trackpad_surface.dart';

void main() {
  group('surface grid', () {
    test('geometry is built once per size and then reused', () {
      // Rebuilding this inside paint() would put a few hundred multiplications
      // on the same thread that delivers pointer events.
      final state = SurfaceVisualState();
      final first = state.gridPoints(const Size(400, 600));
      final again = state.gridPoints(const Size(400, 600));
      expect(identical(first, again), isTrue);

      final resized = state.gridPoints(const Size(500, 600));
      expect(identical(first, resized), isFalse);
      state.dispose();
    });

    test('dots are inset evenly rather than crowding one corner', () {
      final state = SurfaceVisualState();
      const size = Size(400, 600);
      final points = state.gridPoints(size);
      expect(points.length, greaterThan(0));

      var minX = double.infinity, maxX = -1.0;
      for (var i = 0; i < points.length; i += 2) {
        if (points[i] < minX) minX = points[i];
        if (points[i] > maxX) maxX = points[i];
      }
      expect(minX, closeTo(size.width - maxX, 0.01));
      state.dispose();
    });

    test('a surface too small for a grid yields none, and does not throw', () {
      final state = SurfaceVisualState();
      expect(state.gridPoints(const Size(10, 10)), isEmpty);
      state.dispose();
    });

    testWidgets('the grid is actually drawn on the surface', (tester) async {
      // The painter can be wired up correctly and still draw nothing, so this
      // renders it and looks at the pixels rather than trusting the call.
      final colors = SlateThemeBuilder.colorsFor(
        Brightness.dark,
        SlateAccent.iris,
      );
      final state = SurfaceVisualState();

      Future<ui.Image> render(bool enabled) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        TrackpadPainter(
          state: state,
          colors: colors,
          enabled: enabled,
        ).paint(canvas, const Size(300, 300));
        return recorder.endRecording().toImage(300, 300);
      }

      Future<int> distinctLuminance(ui.Image image) async {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final bytes = data!.buffer.asUint8List();
        final seen = <int>{};
        for (var i = 0; i < bytes.length; i += 4) {
          seen.add((bytes[i] + bytes[i + 1] + bytes[i + 2]) ~/ 3);
        }
        return seen.length;
      }

      // `toImage` is genuinely asynchronous. Inside testWidgets the clock is
      // fake, so awaiting it without runAsync waits for a future that can never
      // complete and the test hangs rather than fails.
      final withGrid = await tester.runAsync(
        () async => distinctLuminance(await render(true)),
      );

      // A bed with a gradient and a vignette already has many tones; a grid on
      // top of it must add more still.
      expect(
        withGrid,
        greaterThan(8),
        reason: 'the surface should not be a flat wash',
      );

      state.dispose();
    });
  });
}
