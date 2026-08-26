import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:slate_client/slate_client.dart';
import 'package:slate_protocol/slate_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_preferences.dart';
import '../core/device_identity_store.dart';
import '../core/secure_credential_store.dart';
import '../features/connection/domain/connection_controller.dart';
import '../services/feedback_service.dart';

/// Everything resolved once, before the first frame.
///
/// Bundling the async setup into one object means the app has exactly one
/// loading state to render rather than four independent ones, and every
/// downstream provider can be synchronous.
class AppServices {
  const AppServices({
    required this.preferences,
    required this.identity,
    required this.identityStore,
    required this.credentials,
    required this.feedback,
  });

  final AppPreferences preferences;
  final DeviceIdentity identity;
  final DeviceIdentityStore identityStore;
  final CredentialStore credentials;
  final FeedbackService feedback;
}

/// Loads preferences and establishes this phone's identity.
final appServicesProvider = FutureProvider<AppServices>((ref) async {
  final rawPreferences = await SharedPreferences.getInstance();

  final preferences = AppPreferences(rawPreferences)..load();
  final identityStore = DeviceIdentityStore(rawPreferences);
  final identity = await identityStore.load();
  final feedback = FeedbackService(
    hapticsEnabled: preferences.hapticsEnabled,
    soundEnabled: preferences.soundEnabled,
  );

  // Keep feedback in step with the settings, so no caller has to remember to
  // push a change through.
  preferences.addListener(() {
    feedback
      ..hapticsEnabled = preferences.hapticsEnabled
      ..soundEnabled = preferences.soundEnabled;
  });

  return AppServices(
    preferences: preferences,
    identity: identity,
    identityStore: identityStore,
    credentials: SecureCredentialStore(),
    feedback: feedback,
  );
});

/// The resolved services. Only valid below the loading gate in the root widget.
final servicesProvider = Provider<AppServices>((ref) {
  final services = ref.watch(appServicesProvider).value;
  if (services == null) {
    throw StateError(
      'servicesProvider was read before appServicesProvider finished. '
      'It is only valid below the loading gate in SlateApp.',
    );
  }
  return services;
});

final preferencesProvider = Provider<AppPreferences>(
  (ref) => ref.watch(servicesProvider).preferences,
);

final feedbackProvider = Provider<FeedbackService>(
  (ref) => ref.watch(servicesProvider).feedback,
);

final credentialsProvider = Provider<CredentialStore>(
  (ref) => ref.watch(servicesProvider).credentials,
);

final deviceIdentityProvider = Provider<DeviceIdentity>(
  (ref) => ref.watch(servicesProvider).identity,
);

/// The link. Created once and kept for the life of the app, so a connection
/// survives moving between screens.
final connectionProvider = Provider<ConnectionController>((ref) {
  final services = ref.watch(servicesProvider);
  final controller = ConnectionController(
    identity: services.identity,
    credentials: services.credentials,
    preferences: services.preferences,
    feedback: services.feedback,
  );
  ref.onDispose(controller.dispose);
  return controller;
});
