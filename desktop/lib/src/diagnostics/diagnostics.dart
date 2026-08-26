import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Severity of a diagnostic entry.
///
/// Named `LogLevel` rather than `DiagnosticLevel` because Flutter's foundation
/// library already exports a type by that name, and a collision in every file
/// that imports both is not worth the nicer word.
enum LogLevel { info, warning, error }

/// One line in the diagnostics log.
@immutable
class DiagnosticEntry {
  const DiagnosticEntry({
    required this.level,
    required this.message,
    required this.timestamp,
  });

  final LogLevel level;
  final String message;
  final DateTime timestamp;

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

/// Rolling log and counters behind the diagnostics page.
///
/// Two rules keep this from becoming the thing that makes the trackpad feel
/// slow:
///
///  * [countEvent] only increments an integer. Logging every motion packet
///    would allocate a string and notify the UI 120 times a second, which is
///    exactly the kind of work that turns a smooth cursor into a stuttering
///    one.
///  * The log is a fixed-size ring. An app that runs for days in the tray must
///    not accumulate an unbounded list.
class Diagnostics extends ChangeNotifier {
  /// Entries retained. Enough to explain a failure, small enough to ignore.
  static const int maxEntries = 200;

  final Queue<DiagnosticEntry> _entries = Queue<DiagnosticEntry>();

  int _totalEvents = 0;
  int _sessionsAccepted = 0;
  int _sessionsRejected = 0;

  /// Total input events forwarded to Windows since launch.
  int get totalEvents => _totalEvents;

  int get sessionsAccepted => _sessionsAccepted;
  int get sessionsRejected => _sessionsRejected;

  List<DiagnosticEntry> get entries => _entries.toList(growable: false);

  /// Newest first, for display.
  List<DiagnosticEntry> get recentEntries =>
      _entries.toList(growable: false).reversed.toList(growable: false);

  /// Counts one forwarded input event.
  ///
  /// Called on the hot path, so it does nothing but add one to an int. No
  /// allocation, no notification.
  void countEvent() => _totalEvents++;

  void countSessionAccepted() {
    _sessionsAccepted++;
    notifyListeners();
  }

  void countSessionRejected() {
    _sessionsRejected++;
    notifyListeners();
  }

  /// Appends a line to the log.
  ///
  /// Only for events a human would care about: connections, failures, state
  /// changes. Never per-packet.
  void log(LogLevel level, String message) {
    _entries.add(
      DiagnosticEntry(
        level: level,
        message: message,
        timestamp: DateTime.now(),
      ),
    );
    while (_entries.length > maxEntries) {
      _entries.removeFirst();
    }
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  /// The log as text, for copying into a bug report.
  String exportAsText() {
    final buffer = StringBuffer();
    for (final entry in _entries) {
      buffer.writeln(
        '${entry.formattedTime}  ${entry.level.name.toUpperCase().padRight(7)}'
        '  ${entry.message}',
      );
    }
    return buffer.toString();
  }
}
