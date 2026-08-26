import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Longest NetBIOS computer name, per the Windows headers.
///
/// Declared here because the win32 package does not export it.
const int _maxComputerNameLength = 15;

/// Rectangle covering every monitor, in virtual-screen coordinates.
///
/// The origin can be negative when a secondary monitor sits above or to the
/// left of the primary one, which is why this carries a left and top rather
/// than assuming (0, 0).
class VirtualScreen {
  const VirtualScreen({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final int left;
  final int top;
  final int width;
  final int height;

  int get right => left + width;
  int get bottom => top + height;

  /// Pins a point inside the desktop.
  ///
  /// Without this, precision mode could walk the cursor off-screen and strand
  /// it somewhere the user cannot reach it.
  ({int x, int y}) clamp(int x, int y) =>
      (x: x.clamp(left, right - 1), y: y.clamp(top, bottom - 1));

  @override
  String toString() => 'VirtualScreen(${width}x$height at $left,$top)';
}

/// Read-only queries about the Windows host.
///
/// Everything here degrades to a sane default rather than throwing. A missing
/// computer name should never be the reason the companion fails to start.
abstract final class WinSystem {
  /// The machine's NetBIOS name, e.g. `FARIS-PC`.
  static String computerName() {
    final buffer = wsalloc(_maxComputerNameLength + 1);
    final size = calloc<Uint32>()..value = _maxComputerNameLength + 1;
    try {
      if (GetComputerName(buffer, size) != 0) {
        final name = buffer.toDartString();
        if (name.isNotEmpty) return name;
      }
    } finally {
      free(buffer);
      calloc.free(size);
    }
    return Platform.localHostname.isEmpty
        ? 'Windows PC'
        : Platform.localHostname;
  }

  /// A display label such as `Windows 11`.
  ///
  /// Derived from the build number because `GetVersionEx` has been
  /// version-lied to since Windows 8.1 and reports 10.0 for Windows 11.
  static String osLabel() {
    final version = Platform.operatingSystemVersion;
    final build = RegExp(r'Build (\d+)').firstMatch(version)?.group(1);
    final buildNumber = int.tryParse(build ?? '') ?? 0;

    if (buildNumber >= 22000) return 'Windows 11';
    if (buildNumber >= 10240) return 'Windows 10';
    if (buildNumber > 0) return 'Windows';
    return 'Windows';
  }

  /// Bounds of the whole desktop across every monitor.
  static VirtualScreen virtualScreen() {
    final width = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    final height = GetSystemMetrics(SM_CYVIRTUALSCREEN);

    // A zero here means the metrics call failed; fall back to the primary
    // monitor so clamping still has something sane to work with.
    if (width <= 0 || height <= 0) {
      return VirtualScreen(
        left: 0,
        top: 0,
        width: GetSystemMetrics(SM_CXSCREEN),
        height: GetSystemMetrics(SM_CYSCREEN),
      );
    }

    return VirtualScreen(
      left: GetSystemMetrics(SM_XVIRTUALSCREEN),
      top: GetSystemMetrics(SM_YVIRTUALSCREEN),
      width: width,
      height: height,
    );
  }

  /// The system pointer speed slider, 1 to 20, where 10 is the default.
  ///
  /// Compatible mode inherits this, so knowing it lets the app report why two
  /// machines with identical settings can still feel different.
  static int mouseSpeed() {
    final value = calloc<Int32>();
    try {
      final ok = SystemParametersInfo(SPI_GETMOUSESPEED, 0, value, 0);
      if (ok != 0 && value.value >= 1 && value.value <= 20) {
        return value.value;
      }
    } finally {
      calloc.free(value);
    }
    return 10;
  }

  /// Path to the running executable, used when registering for startup.
  static String executablePath() => Platform.resolvedExecutable;
}
