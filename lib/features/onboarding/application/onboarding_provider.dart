import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../../core/storage/confirmed_write.dart';
import '../../home/application/recommendation_provider.dart';
import '../../home/application/v1_premium_retirement.dart';
import 'onboarding_keys.dart';
import 'persisted_key_registry.dart';

/// The class A and B keys that `main.dart`'s bootstrap removes before the
/// Welcome is decided: V1's retired Plan state and Insight snapshots, and
/// its retired Plan-day keys (`retireV1Premium`, G01-01).
const evidenceRetiredAtStartupKeys = [
  ...retiredV1PremiumKeys,
  ...retiredPlanDayKeys,
];

/// G01-01: keeps V1's retired records counting as evidence of an earlier
/// user once their retirement has removed them. Run by `main.dart` before
/// the bootstrap, which stays exactly as it was; [keepEvidenceRetiredAtStartupAfter]
/// follows it.
///
/// By key presence alone: no retired value or marker is read, parsed,
/// rewritten or restored. While the retirement has never recorded itself
/// (no [v1PremiumRetiredKey] at all), it removes these keys on this start:
/// if one is present and nothing else would show this device used THIRTY
/// before, the Welcome is recorded as passed with its own existing flag
/// ([onboardingWelcomeSeenKey]) first, confirmed before anything is
/// retired, so this start and every later one recognise the user. No user
/// record is ever written. A write the store refuses is not claimed; this
/// start still recognises the user.
///
/// Returns whether a retired key was present, for [welcomeNeeded].
Future<bool> keepEvidenceRetiredAtStartup(SharedPreferences prefs) async {
  if (prefs.containsKey(onboardingWelcomeSeenKey)) return false;
  if (!evidenceRetiredAtStartupKeys.any(prefs.containsKey)) return false;
  if (!prefs.containsKey(v1PremiumRetiredKey)) {
    await _passWelcomeUnlessOtherEvidence(
      prefs,
      except: evidenceRetiredAtStartupKeys,
    );
  }
  return true;
}

/// After the bootstrap, when [keepEvidenceRetiredAtStartup] saw a retired
/// key: if it is gone now and nothing else shows an earlier user — the
/// retirement ran under a marker of another type, which records none — the
/// Welcome is recorded as passed in the same way. Nothing is written while
/// any evidence remains, or once the Welcome is passed.
Future<void> keepEvidenceRetiredAtStartupAfter(SharedPreferences prefs) =>
    _passWelcomeUnlessOtherEvidence(prefs);

Future<void> _passWelcomeUnlessOtherEvidence(
  SharedPreferences prefs, {
  Iterable<String> except = const [],
}) async {
  if (prefs.containsKey(onboardingWelcomeSeenKey) ||
      hasExistingUserEvidence(prefs, except: except)) {
    return;
  }
  try {
    await writeConfirmed(prefs, onboardingWelcomeSeenKey, true);
  } on StorageWriteFailed {
    // Not recorded; see above.
  }
}

/// Whether this start opens on the Welcome (G-01): it has not been passed
/// on this store, and nothing shows that this device used THIRTY before:
/// neither [evidenceBeforeBootstrap] ([keepEvidenceRetiredAtStartup]) nor
/// what the store holds now ([hasExistingUserEvidence]). Decided once,
/// after `main.dart`'s bootstrap, by key presence alone: it reads no value
/// and writes nothing.
bool welcomeNeeded(
  SharedPreferences prefs, {
  bool evidenceBeforeBootstrap = false,
}) =>
    !prefs.containsKey(onboardingWelcomeSeenKey) &&
    !evidenceBeforeBootstrap &&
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
