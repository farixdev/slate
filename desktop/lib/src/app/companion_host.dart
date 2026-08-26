import 'dart:io';

import 'package:slate_protocol/slate_protocol.dart';
import 'package:path_provider/path_provider.dart';

import '../diagnostics/diagnostics.dart';
import '../discovery/discovery_responder.dart';
import '../input/gesture_bindings.dart';
import '../input/input_injector.dart';
import '../networking/trackpad_server.dart';
import '../pairing/paired_device_store.dart';
import '../pairing/pairing_service.dart';
import '../settings/desktop_settings.dart';
import '../input/input_sink.dart';

/// Owns every long-lived service and the wiring between them.
///
/// The UI talks to this and nothing else, which keeps the widget tree free of
/// sockets, registry access, and FFI. It also means the whole companion can be
/// started headless in a test with a temporary directory and no Flutter window
/// anywhere in sight.
class CompanionHost {
  CompanionHost({
    required this.settings,
    required this.pairing,
    required this.diagnostics,
    required this.injector,
    required this.server,
    required this.discovery,
  });

  /// Builds the full stack rooted at [directory], creating real services.
  ///
  /// [directory] is injected rather than resolved internally so a test can
  /// point it at a temporary folder and never touch the user's real pairings.
  factory CompanionHost.create({
    required Directory directory,
    InputSink? input,
  }) {
    final diagnostics = Diagnostics();
    final settings = DesktopSettings(
      File('${directory.path}${Platform.pathSeparator}settings.json'),
    );
    final pairing = PairingService(
      PairedDeviceStore(
        File('${directory.path}${Platform.pathSeparator}devices.json'),
      ),
    );
    final injector = InputInjector(input: input);

    late final TrackpadServer server;
    server = TrackpadServer(
      pairing: pairing,
      injector: injector,
      diagnostics: diagnostics,
      readServerIdentity: () => settings.identity,
      readSettings: () => settings.trackpad,
      onSettingsFromClient: (incoming) {
        // Only adopt a strictly newer revision, then let the injector see it.
        if (settings.adoptFromPeer(incoming)) {
          injector.updateSettings(incoming);
        }
      },
    );

    final discovery = DiscoveryResponder(
      diagnostics: diagnostics,
      readIdentity: () => settings.identity,
      readServerPort: () => server.status.port,
      readPairingOpen: () => pairing.isOpen,
    );

    return CompanionHost(
      settings: settings,
      pairing: pairing,
      diagnostics: diagnostics,
      injector: injector,
      server: server,
      discovery: discovery,
    );
  }

  /// Resolves the per-user data directory, e.g.
  /// `%APPDATA%\com.slateapp\slate_desktop`.
  static Future<Directory> resolveDataDirectory() async {
    try {
      return await getApplicationSupportDirectory();
    } on MissingPlatformDirectoryException {
      // Fall back to the temp directory rather than refusing to start. The
      // user loses persistence across reboots, which is far better than an app
      // that will not open.
      return Directory.systemTemp.createTemp('slate');
    }
  }

  final DesktopSettings settings;
  final PairingService pairing;
  final Diagnostics diagnostics;
  final InputInjector injector;
  final TrackpadServer server;
  final DiscoveryResponder discovery;

  bool _started = false;

  /// Loads persisted state and begins listening.
  Future<void> start({int port = kDefaultServerPort}) async {
    if (_started) return;
    _started = true;

    await settings.load();
    await pairing.load();

    injector.updateSettings(settings.trackpad);
    injector.updateBindings(settings.gestures);

    // Pairing opens automatically only when nothing is paired yet, so a
    // first launch is ready to go while an established setup does not sit
    // there indefinitely accepting new devices.
    if (pairing.store.isEmpty) {
      pairing.openPairing();
    } else {
      pairing.closePairing();
    }

    await server.start(port: port);
    if (server.status.isListening) {
      await discovery.start();
    }

    diagnostics.log(
      LogLevel.info,
      'slate companion ready as "${settings.computerName}"',
    );
  }

  /// Applies a trackpad settings change made on this machine, saving it and
  /// pushing it to the connected phone.
  void applyTrackpadSettings(TrackpadSettings updated) {
    settings.updateTrackpad(updated);
    injector.updateSettings(settings.trackpad);
    server.broadcastSettings(settings.trackpad);
  }

  void applyGestureBindings(GestureBindings bindings) {
    settings.updateGestures(bindings);
    injector.updateBindings(bindings);
  }

  /// Revokes a device and drops it if it is currently connected.
  Future<void> forgetDevice(String deviceId) async {
    await server.disconnectDevice(deviceId);
    await pairing.forget(deviceId);
    diagnostics.log(LogLevel.info, 'Device revoked');
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;

    await discovery.stop();
    await server.stop();
    // Release anything the phone was holding before the process exits.
    injector.releaseAll();
  }

  /// Releases everything. Call [stop] and await it first; this only tears down
  /// the notifiers and native buffers.
  void dispose() {
    injector.dispose();
    server.dispose();
    pairing.dispose();
    diagnostics.dispose();
    settings.dispose();
  }
}
