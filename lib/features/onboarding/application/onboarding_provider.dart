import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../../core/storage/confirmed_write.dart';
import 'onboarding_keys.dart';
import 'persisted_key_registry.dart';

/// Whether this start opens on the Welcome (G-01): it has not been passed
/// on this store, and nothing shows that this device used THIRTY before
/// ([hasExistingUserEvidence]). Decided once, after `main.dart`'s
/// bootstrap, by key presence alone: it reads no value and writes nothing.
bool welcomeNeeded(SharedPreferences prefs) =>
    !prefs.containsKey(onboardingWelcomeSeenKey) &&
    !hasExistingUserEvidence(prefs);

/// [welcomeNeeded] as `main.dart` decided it for this start. `false` unless
/// overridden, so a container built without that decision — tests, the
/// debug-only QA harness — behaves exactly as before the Welcome existed.
final welcomeNeededAtStartupProvider = Provider<bool>((ref) => false);

/// Whether the Welcome still stands between this start and the name
/// question.
class WelcomeNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(welcomeNeededAtStartupProvider);

  /// Continue: records the Welcome as passed, then lets the user on.
  ///
  /// The record follows the confirmed-write discipline ([writeConfirmed]):
  /// one the store doesn't confirm is not claimed — the Welcome shows again
  /// on the next start, exactly as after a kill before Continue. The user
  /// still goes on now: a pass-through screen never holds THIRTY back.
  Future<void> pass() async {
    try {
      await writeConfirmed(
        ref.read(sharedPreferencesProvider),
        onboardingWelcomeSeenKey,
        true,
      );
    } on StorageWriteFailed {
      // Not recorded; see above.
    }
    state = false;
  }
}

final welcomeProvider = NotifierProvider<WelcomeNotifier, bool>(
  WelcomeNotifier.new,
);
