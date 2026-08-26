/// The phone's side of the slate link.
///
/// Pure `dart:io`, with no Flutter dependency, so the mobile app, a headless
/// test harness, and any future client all drive the same implementation of
/// discovery, pairing, authentication, and reconnect. Behaviour that is
/// exercised by the test suite is therefore the behaviour that actually ships.
library;

export 'src/credential_store.dart';
export 'src/discovery_client.dart';
export 'src/link_state.dart';
export 'src/slate_connection.dart';
