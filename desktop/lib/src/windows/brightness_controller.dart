import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Changes the display brightness, when the machine allows it at all.
///
/// This is the one action with no keyboard path. Volume has `VK_VOLUME_UP`;
/// brightness has nothing — there is no virtual key for it, and the
/// `WM_APPCOMMAND` table has no brightness member either. So it cannot go
/// through the keystroke mechanism every other action uses, and needs a real
/// API behind it.
///
/// Windows offers two, and they cover different hardware:
///
///   * **WMI** (`root\WMI`, `WmiMonitorBrightnessMethods`) drives the internal
///     panel of a laptop. It is fast, needs no administrator rights, and does
///     not exist at all on a desktop.
///   * **DDC/CI** talks to an external monitor over the video cable. It is slow
///     — Microsoft documents about 50 ms for a single write — and plenty of
///     monitors claim to support it and then refuse.
///
/// This implementation does the first. A desktop with only external monitors
/// reports itself unsupported rather than pretending, because a button that
/// looks like it worked and did nothing is worse than a button that says it
/// cannot.
///
/// Two things matter more than the mechanism:
///
///   1. **Nothing here may ever run on the input path.** Every call is
///      asynchronous and the cursor never waits on it. A brightness write that
///      blocked for 50 ms would stutter the pointer, which is the one thing
///      this product cannot do.
///   2. **Presses are coalesced.** Holding the button produces one write to the
///      final value, not one write per press queued behind each other.
class BrightnessController {
  BrightnessController({this.step = 10});

  /// Percentage points per press.
  final int step;

  /// What the panel is set to, as far as this process knows. Null until probed.
  int? _level;

  /// Whether this machine can do it. Null while the answer is still unknown.
  bool? _supported;

  /// Where we are trying to get to. Diverges from [_level] while a write is in
  /// flight and more presses arrive.
  int? _target;

  bool _writing = false;
  bool _probing = false;

  bool get isSupported => _supported ?? false;
  bool get isKnown => _supported != null;
  int? get level => _level;

  /// Finds out whether brightness can be set here, and what it is now.
  ///
  /// Safe to call more than once; only the first call does any work. Failure is
  /// an answer, not an error — most desktops simply cannot do this.
  Future<void> probe() async {
    if (_supported != null || _probing) return;
    _probing = true;
    try {
      final value = await _readLevel();
      _level = value;
      _supported = value != null;
    } finally {
      _probing = false;
    }
  }

  /// Moves the brightness by [direction] steps. Returns immediately.
  ///
  /// The caller is the input path, so this must not wait for anything. It
  /// records where the user wants to end up and lets the writer catch up.
  void nudge(int direction) {
    if (_supported == false) return;

    final from = _target ?? _level;
    if (from == null) {
      // Not probed yet. Probe, then apply the press that prompted it, so the
      // first tap after launch is not silently swallowed.
      unawaited(
        probe().then((_) {
          if (_supported == true) nudge(direction);
        }),
      );
      return;
    }

    _target = (from + direction * step).clamp(0, 100);
    unawaited(_drain());
  }

  /// Writes the target, then writes again if it moved while we were busy.
  ///
  /// The loop is what makes holding the button feel right: ten quick presses
  /// become one or two writes to the value the user actually wanted, instead of
  /// ten writes played back slowly after they stopped pressing.
  Future<void> _drain() async {
    if (_writing) return;
    _writing = true;
    try {
      while (_target != null && _target != _level) {
        final wanted = _target!;
        final ok = await _writeLevel(wanted);
        if (!ok) {
          _supported = false;
          _target = null;
          return;
        }
        _level = wanted;
      }
      _target = null;
    } finally {
      _writing = false;
    }
  }

  /// Current brightness as a percentage, or null when this machine cannot say.
  Future<int?> _readLevel() async {
    final output = await _powerShell(
      'Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness '
      '-ErrorAction Stop | Select-Object -First 1 -ExpandProperty CurrentBrightness',
    );
    if (output == null) return null;
    return int.tryParse(output.trim());
  }

  Future<bool> _writeLevel(int percent) async {
    /*
      The method has to be invoked on the *instance*, not on the class.

      Calling it on the class — which is the shorter, more obvious form — fails
      with "Invalid method Parameter(s)" even when the arguments are perfectly
      correct, because it is then treated as a static call. That error message
      sends people looking for a type mismatch that is not there, and is the
      usual reason this is believed to need administrator rights. It does not.
    */
    final output = await _powerShell(
      r'$m = Get-CimInstance -Namespace root/WMI -ClassName '
      r'WmiMonitorBrightnessMethods -ErrorAction Stop | Select-Object -First 1; '
      r'if ($null -eq $m) { exit 1 }; '
      'Invoke-CimMethod -InputObject \$m -MethodName WmiSetBrightness '
      '-Arguments @{Timeout=1; Brightness=[byte]$percent} -ErrorAction Stop '
      r'| Out-Null; Write-Output ok',
    );
    return output != null && output.trim() == 'ok';
  }

  /// Runs one PowerShell command, returning its output or null if it failed.
  ///
  /// A process per change is not free, which is exactly why presses are
  /// coalesced above rather than issued one for one.
  Future<String?> _powerShell(String script) async {
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        script,
      ], stdoutEncoding: utf8, stderrEncoding: utf8).timeout(
        const Duration(seconds: 6),
      );

      if (result.exitCode != 0) return null;
      final out = (result.stdout as String).trim();
      return out.isEmpty ? null : out;
    } on Object {
      // A missing PowerShell, a timeout, a machine with no such WMI class —
      // all mean the same thing to the caller: brightness is not available.
      return null;
    }
  }
}
