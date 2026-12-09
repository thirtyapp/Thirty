import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/storage/confirmed_write.dart';
import '../../../core/storage/legacy_telemetry_retirement.dart';
import '../../home/application/circle_history_deletion.dart';
import '../../home/application/recommendation_provider.dart';
import '../../home/application/v1_premium_retirement.dart';
import '../../personal_circle/application/guidance_voice.dart';
import '../../personal_circle/application/kept_circles_provider.dart';
import '../../plans/application/circle_plans_provider.dart';
import '../../premium/application/premium_offer_provider.dart';
import '../../reminder/application/reminder_invitation_provider.dart';
import '../../reminder/application/reminder_provider.dart';
import '../../settings/application/first_name_provider.dart';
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
/// any evidence remains, or once the Welcome is passed. It follows a
/// pending Delete Circle history's completion in the same way (G01-02,
/// `keepEvidenceAcrossPendingDeletion`).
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

/// I1-W1: what the store held when `main.dart`'s start-up began — read once,
/// before anything in it runs, by key presence alone (no value is read).
/// The retired telemetry's usage-data choice is judged against it, never
/// against what the start-up's own writes left in memory.
class PriorUseAtStartup {
  PriorUseAtStartup.of(SharedPreferences prefs)
    : _keys = Set.of(prefs.getKeys());

  final Set<String> _keys;

  /// The Welcome was already passed on this store.
  bool get welcomePassed => _keys.contains(onboardingWelcomeSeenKey);

  /// The retired telemetry's usage-data choice is stored (its value unread).
  bool get retiredChoice => _keys.contains(legacyTelemetryConsentKey);

  /// Whether another class A or B record was stored that nothing in this
  /// start-up can remove. Never one of V1's retired records
  /// ([evidenceRetiredAtStartupKeys]), nor a Delete Circle history's own
  /// marker; and while that marker is stored, only a record the deletion
  /// never removes ([evidenceSurvivingHistoryDeletionKeys]). By presence
  /// alone, so whatever might go on this start is never what keeps an
  /// earlier user recognised.
  bool get survivingEvidence {
    final deletionRecorded = _keys.contains(historyDeletionPendingKey);
    for (final MapEntry(:key, :value) in persistedKeyRegistry.entries) {
      if (value != PersistedKeyClass.userRecord &&
          value != PersistedKeyClass.priorUse) {
        continue;
      }
      if (key == legacyTelemetryConsentKey || !_keys.contains(key)) continue;
      if (evidenceRetiredAtStartupKeys.contains(key)) continue;
      if (key == historyDeletionPendingKey) continue;
      if (deletionRecorded &&
          !evidenceSurvivingHistoryDeletionKeys.contains(key)) {
        continue;
      }
      return true;
    }
    return false;
  }
}

/// I1-W1: retires the retired telemetry's usage-data choice
/// ([legacyTelemetryConsentKey], class B: a choice the user made) only once
/// this device's earlier use no longer depends on it. Run by `main.dart`
/// last, after every other retirement and a pending Delete Circle history's
/// completion, judged on [start] — what the store held before any of them.
///
/// The choice is removed when the Welcome was already passed, or when
/// another record shows the earlier user and survives this start-up
/// ([PriorUseAtStartup.survivingEvidence]). Otherwise the Welcome is first
/// recorded as passed with its own existing flag, by the confirmed-write
/// discipline ([writeConfirmed]); only once that write is confirmed is the
/// choice removed. If it isn't, the choice stays — never read, never taken
/// as consent — so this start and the next still recognise the user, and
/// the next start tries again. By key presence alone; nothing new is stored.
Future<void> retireLegacyTelemetryChoiceKeepingEvidence(
  SharedPreferences prefs,
  PriorUseAtStartup start,
) async {
  if (!start.retiredChoice) return;
  if (!start.welcomePassed && !start.survivingEvidence) {
    try {
      await writeConfirmed(prefs, onboardingWelcomeSeenKey, true);
    } on StorageWriteFailed {
      return; // Kept for the next start; see above.
    }
  }
  await retireLegacyTelemetryChoice(prefs);
}

/// The class A and B records that finishing an interrupted Delete Circle
/// history (`completeInterruptedHistoryDeletion`) never removes:
/// preferences, first-use choices and kept Circles are not Circle history,
/// and the Plans keep their place (G01-02). Every other class A or B key
/// may be removed by it, so a key added later errs towards a Welcome flag
/// written, never towards a Welcome shown. A test pins this list against
/// the deletion itself.
const evidenceSurvivingHistoryDeletionKeys = [
  circlePlansKey,
  keptCirclesKey,
  keptCirclesUnreadableKey,
  firstNamePromptSeenKey,
  firstNameKey,
  reminderInvitationShownKey,
  premiumOfferInvitationShownKey,
  reminderEnabledKey,
  reminderHourKey,
  reminderMinuteKey,
  themeModeKey,
  spokenGuidanceEnabledKey,
  thirtyVoiceKey,
  legacyTelemetryConsentKey,
];

/// G01-02: keeps a pending Delete Circle history counting as evidence of an
/// earlier user once its completion has removed the records and its own
/// marker. Run by `main.dart` before the bootstrap, which stays exactly as
/// it was; `keepEvidenceRetiredAtStartupAfter` follows it.
///
/// The marker is read exactly as the deletion's own resolver reads it: only
/// THIRTY's own `true` records a deletion. Any other value records none —
/// the deletion does not run, the marker stays and counts by its presence,
/// as before — and nothing is written here. No deleted or surviving record
/// is read.
///
/// When a deletion is recorded and none of
/// [evidenceSurvivingHistoryDeletionKeys] is present, the Welcome is
/// recorded as passed with its own existing flag ([onboardingWelcomeSeenKey])
/// first, confirmed before anything is deleted, so this start and every
/// later one recognise the user, however the deletion ends. Nothing is
/// written when such a record is present, or once the Welcome is passed. A
/// write the store refuses is not claimed; this start still recognises the
/// user.
///
/// Returns whether a deletion was recorded, for `welcomeNeeded`.
Future<bool> keepEvidenceAcrossPendingDeletion(SharedPreferences prefs) async {
  if (prefs.get(historyDeletionPendingKey) != true) return false;
  if (prefs.containsKey(onboardingWelcomeSeenKey)) return true;
  if (!evidenceSurvivingHistoryDeletionKeys.any(prefs.containsKey)) {
    try {
      await writeConfirmed(prefs, onboardingWelcomeSeenKey, true);
    } on StorageWriteFailed {
      // Not recorded; see above.
    }
  }
  return true;
}
