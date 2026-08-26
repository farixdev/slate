import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:slate_ui/slate_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A computer the phone has connected to before.
///
/// Kept separately from the pairing token: the token lives in the platform
/// keystore, this is only the address book. Storing the two apart means the
/// list can be read to render the UI without ever touching secure storage.
@immutable
class KnownComputer {
  const KnownComputer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.osLabel,
    required this.lastConnected,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String osLabel;
  final DateTime lastConnected;

  KnownComputer copyWith({
    String? name,
    String? host,
    int? port,
    DateTime? lastConnected,
  }) => KnownComputer(
    id: id,
    name: name ?? this.name,
    host: host ?? this.host,
    port: port ?? this.port,
    osLabel: osLabel,
    lastConnected: lastConnected ?? this.lastConnected,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'port': port,
    'os': osLabel,
    'lastConnected': lastConnected.toIso8601String(),
  };

  static KnownComputer? fromJson(Map<String, Object?> json) {
    final id = readString(json['id']);
    if (id.isEmpty) return null;

    return KnownComputer(
      id: id,
      name: readString(json['name'], 'Windows PC'),
      host: readString(json['host']),
      port: readIntInRange(
        json['port'],
        min: 1,
        max: 65535,
        fallback: kDefaultServerPort,
      ),
      osLabel: readString(json['os']),
      lastConnected:
          DateTime.tryParse(readString(json['lastConnected'])) ??
          DateTime.now(),
    );
  }
}

/// Everything the phone remembers locally.
///
/// Only [trackpad] is shared with the computer. Theme, accent, haptics and the
/// address book stay here — there is no reason for a phone's vibration
/// preference to travel to a PC.
class AppPreferences extends ChangeNotifier {
  AppPreferences(this._preferences);

  static const String _themeKey = 'slate.theme';
  static const String _accentKey = 'slate.accent';
  static const String _hapticsKey = 'slate.haptics';
  static const String _soundKey = 'slate.sound';
  static const String _onboardedKey = 'slate.onboarded';
  static const String _trackpadKey = 'slate.trackpad';
  static const String _computersKey = 'slate.computers';
  static const String _autoConnectKey = 'slate.autoConnect';
  static const String _keepAwakeKey = 'slate.keepAwake';

  final SharedPreferences _preferences;

  ThemeMode _themeMode = ThemeMode.system;
  SlateAccent _accent = SlateAccent.iris;
  bool _hapticsEnabled = true;
  bool _soundEnabled = false;
  bool _hasOnboarded = false;
  bool _autoConnect = true;
  bool _keepAwake = true;
  TrackpadSettings _trackpad = TrackpadSettings.defaults;
  List<KnownComputer> _computers = const [];

  ThemeMode get themeMode => _themeMode;
  SlateAccent get accent => _accent;
  bool get hapticsEnabled => _hapticsEnabled;
  bool get soundEnabled => _soundEnabled;
  bool get hasOnboarded => _hasOnboarded;
  bool get autoConnect => _autoConnect;

  /// Whether to hold the screen on while the trackpad is open. On by default —
  /// a trackpad that sleeps mid-use would be maddening.
  bool get keepAwake => _keepAwake;

  TrackpadSettings get trackpad => _trackpad;
  List<KnownComputer> get computers => _computers;

  KnownComputer? get lastComputer =>
      _computers.isEmpty ? null : _computers.first;

  void load() {
    _themeMode = switch (_preferences.getString(_themeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    _accent = SlateAccent.fromName(_preferences.getString(_accentKey));
    _hapticsEnabled = _preferences.getBool(_hapticsKey) ?? true;
    _soundEnabled = _preferences.getBool(_soundKey) ?? false;
    _hasOnboarded = _preferences.getBool(_onboardedKey) ?? false;
    _autoConnect = _preferences.getBool(_autoConnectKey) ?? true;
    _keepAwake = _preferences.getBool(_keepAwakeKey) ?? true;
    _trackpad = _readTrackpad();
    _computers = _readComputers();
    notifyListeners();
  }

  TrackpadSettings _readTrackpad() {
    final raw = _preferences.getString(_trackpadKey);
    if (raw == null) return TrackpadSettings.defaults;
    try {
      return TrackpadSettings.fromJson(readMap(jsonDecode(raw)));
    } on FormatException {
      return TrackpadSettings.defaults;
    }
  }

  List<KnownComputer> _readComputers() {
    final raw = _preferences.getString(_computersKey);
    if (raw == null) return const [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];

      final computers = <KnownComputer>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final computer = KnownComputer.fromJson(entry.cast<String, Object?>());
        if (computer != null) computers.add(computer);
      }
      computers.sort((a, b) => b.lastConnected.compareTo(a.lastConnected));
      return computers;
    } on FormatException {
      return const [];
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _preferences.setString(_themeKey, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
  }

  Future<void> setAccent(SlateAccent accent) async {
    if (_accent == accent) return;
    _accent = accent;
    notifyListeners();
    await _preferences.setString(_accentKey, accent.name);
  }

  Future<void> setHapticsEnabled(bool value) async {
    if (_hapticsEnabled == value) return;
    _hapticsEnabled = value;
    notifyListeners();
    await _preferences.setBool(_hapticsKey, value);
  }

  Future<void> setSoundEnabled(bool value) async {
    if (_soundEnabled == value) return;
    _soundEnabled = value;
    notifyListeners();
    await _preferences.setBool(_soundKey, value);
  }

  Future<void> setAutoConnect(bool value) async {
    if (_autoConnect == value) return;
    _autoConnect = value;
    notifyListeners();
    await _preferences.setBool(_autoConnectKey, value);
  }

  Future<void> setKeepAwake(bool value) async {
    if (_keepAwake == value) return;
    _keepAwake = value;
    notifyListeners();
    await _preferences.setBool(_keepAwakeKey, value);
  }

  Future<void> completeOnboarding() async {
    if (_hasOnboarded) return;
    _hasOnboarded = true;
    notifyListeners();
    await _preferences.setBool(_onboardedKey, true);
  }

  /// Applies a change made on this phone, advancing the revision so the
  /// computer adopts it rather than echoing an older copy back.
  Future<void> updateTrackpad(TrackpadSettings settings) async {
    _trackpad = settings.bumped();
    notifyListeners();
    await _saveTrackpad();
  }

  /// Applies settings that arrived from the computer.
  ///
  /// Returns whether they were newer than what is held here; older payloads are
  /// ignored so the two ends cannot trade the same value back and forth.
  Future<bool> adoptTrackpadFromPeer(TrackpadSettings settings) async {
    if (settings.revision <= _trackpad.revision) return false;

    _trackpad = settings;
    notifyListeners();
    await _saveTrackpad();
    return true;
  }

  Future<void> _saveTrackpad() =>
      _preferences.setString(_trackpadKey, jsonEncode(_trackpad.toJson()));

  /// Records a successful connection, moving that computer to the top.
  Future<void> rememberComputer(KnownComputer computer) async {
    final updated = <KnownComputer>[
      computer,
      for (final existing in _computers)
        if (existing.id != computer.id) existing,
    ];
    _computers = updated;
    notifyListeners();
    await _saveComputers();
  }

  Future<void> renameComputer(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    _computers = [
      for (final computer in _computers)
        if (computer.id == id) computer.copyWith(name: trimmed) else computer,
    ];
    notifyListeners();
    await _saveComputers();
  }

  Future<void> forgetComputer(String id) async {
    _computers = [
      for (final computer in _computers)
        if (computer.id != id) computer,
    ];
    notifyListeners();
    await _saveComputers();
  }

  Future<void> _saveComputers() => _preferences.setString(
    _computersKey,
    jsonEncode([for (final computer in _computers) computer.toJson()]),
  );
}
