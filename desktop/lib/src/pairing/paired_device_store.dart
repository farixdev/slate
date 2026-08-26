import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:slate_protocol/slate_protocol.dart';

import 'paired_device.dart';

/// Persists the list of authorised phones.
///
/// Backed by a single JSON file so the whole set can be inspected, backed up,
/// or deleted by hand. The file holds pairing tokens, so it lives under the
/// user's roaming profile where Windows already applies per-user ACLs, rather
/// than anywhere world-readable.
///
/// Writes go to a temporary file which is then renamed over the original. A
/// rename is atomic on NTFS, so a crash mid-write can never leave a truncated
/// file that would silently unpair every device.
class PairedDeviceStore {
  PairedDeviceStore(this._file);

  final File _file;

  final Map<String, PairedDevice> _devices = {};

  /// Serialises writes so two rapid pairings cannot interleave.
  Future<void> _pendingWrite = Future<void>.value();

  List<PairedDevice> get devices =>
      _devices.values.toList(growable: false)
        ..sort((a, b) => b.lastSeenAt.compareTo(a.lastSeenAt));

  int get count => _devices.length;

  bool get isEmpty => _devices.isEmpty;

  /// Loads from disk. A missing or damaged file yields an empty store.
  Future<void> load() async {
    _devices.clear();
    try {
      if (!await _file.exists()) return;

      final raw = jsonDecode(await _file.readAsString());
      if (raw is! List) return;

      for (final entry in raw) {
        if (entry is! Map) continue;
        final device = PairedDevice.fromJson(entry.cast<String, Object?>());
        if (device != null) _devices[device.id] = device;
      }
    } on FormatException {
      // A hand-edited or truncated file costs one re-pair, not a failed start.
      _devices.clear();
    } on FileSystemException {
      _devices.clear();
    }
  }

  PairedDevice? byId(String id) => _devices[id];

  /// The token to verify a device's proof against, or `null` if not paired.
  String? tokenFor(String deviceId) => _devices[deviceId]?.token;

  bool isPaired(String deviceId) => _devices.containsKey(deviceId);

  /// Records a newly paired device, replacing any earlier pairing for the
  /// same id so re-pairing always issues a fresh token.
  Future<PairedDevice> add({
    required DeviceIdentity identity,
    required String token,
  }) async {
    final now = DateTime.now();
    final device = PairedDevice(
      id: identity.id,
      name: identity.name,
      platform: identity.platform,
      token: token,
      pairedAt: now,
      lastSeenAt: now,
      osLabel: identity.osLabel,
    );

    _devices[device.id] = device;
    await _persist();
    return device;
  }

  /// Revokes a device. Its token stops verifying immediately.
  Future<bool> remove(String deviceId) async {
    if (_devices.remove(deviceId) == null) return false;
    await _persist();
    return true;
  }

  Future<bool> rename(String deviceId, String name) async {
    final device = _devices[deviceId];
    final trimmed = name.trim();
    if (device == null || trimmed.isEmpty) return false;

    _devices[deviceId] = device.copyWith(name: trimmed);
    await _persist();
    return true;
  }

  /// Stamps the last-seen time. Called on a successful connection.
  Future<void> touch(String deviceId) async {
    final device = _devices[deviceId];
    if (device == null) return;

    _devices[deviceId] = device.copyWith(lastSeenAt: DateTime.now());
    await _persist();
  }

  Future<void> removeAll() async {
    _devices.clear();
    await _persist();
  }

  Future<void> _persist() {
    // Chain onto the previous write so concurrent callers cannot interleave
    // two rename-into-place sequences over the same path.
    _pendingWrite = _pendingWrite.then((_) => _writeToDisk());
    return _pendingWrite;
  }

  Future<void> _writeToDisk() async {
    final payload = jsonEncode([
      for (final device in _devices.values) device.toJson(),
    ]);

    try {
      await _file.parent.create(recursive: true);
      final temporary = File('${_file.path}.tmp');
      await temporary.writeAsString(payload, flush: true);
      await temporary.rename(_file.path);
    } on FileSystemException {
      // Losing the ability to persist should not stop the running session;
      // the in-memory list stays authoritative until the next launch.
    }
  }
}
