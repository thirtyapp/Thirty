import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/storage/legacy_telemetry_retirement.dart';
import '../../home/application/circle_history_deletion.dart';
import '../../home/application/circle_journal.dart';
import '../../home/application/first_breath_provider.dart';
import '../../home/application/phase_d_retirement.dart';
import '../../home/application/recommendation_provider.dart';
import '../../home/application/suggestion_preferences.dart';
import '../../home/application/v1_premium_retirement.dart';
import '../../insights/application/insights_provider.dart';
import '../../personal_circle/application/guidance_voice.dart';
import '../../personal_circle/application/kept_circles_provider.dart';
import '../../plans/application/circle_plans_provider.dart';
import '../../premium/application/premium_offer_provider.dart';
import '../../reminder/application/reminder_invitation_provider.dart';
import '../../reminder/application/reminder_provider.dart';
import '../../settings/application/first_name_provider.dart';
import 'onboarding_keys.dart';

/// What a persisted key says about whether this device has used THIRTY
/// before (G-01, pre-release product gap register §2, "Existing-user
/// detection"). A key not in [persistedKeyRegistry] is class D — unknown,
/// SDK or third-party storage — and is never evidence: its origin is never
/// guessed from its presence.
enum PersistedKeyClass {
  /// A. A durable user-owned or product record, readable or not.
  userRecord,

  /// B. Earlier first-use evidence, or a choice the user made explicitly.
  priorUse,

  /// C. Bootstrap, migration or internal housekeeping: written without any
  /// user action — on a clean install too — or debug-only.
  internal,

  /// Onboarding's own progress: the Welcome's flag is the gate itself, not
  /// evidence.
  onboardingProgress,
}

/// Every key THIRTY persists in SharedPreferences, in exactly one class.
/// A guard test fails when a persisted-key constant declared in `lib/` is
/// missing here, so a future user-data key can never fall into class D.
///
/// A language preference is never existence evidence (D-ON-3, founder
/// decision 2026-11-12). The initial release is English-only and stores
/// none (Amendment 4); one added under `L-UPD` belongs in
/// [PersistedKeyClass.internal].
const persistedKeyRegistry = <String, PersistedKeyClass>{
  // A — the journal and every user-owned store, readable or set aside.
  circleJournalKey: PersistedKeyClass.userRecord,
  circleJournalPreservedKey: PersistedKeyClass.userRecord,
  historyDeletionPendingKey: PersistedKeyClass.userRecord,
  keptCirclesKey: PersistedKeyClass.userRecord,
  keptCirclesUnreadableKey: PersistedKeyClass.userRecord,
  circlePlansKey: PersistedKeyClass.userRecord,
  circlePlansUnreadableKey: PersistedKeyClass.userRecord,
  insightsKey: PersistedKeyClass.userRecord,
  insightsUnreadableKey: PersistedKeyClass.userRecord,
  suggestionPreferencesKey: PersistedKeyClass.userRecord,
  // V1's retired Plan state and Insight snapshots: removed by the bootstrap
  // before detection runs, but user records while they exist.
  'plans_state_v1': PersistedKeyClass.userRecord,
  'insight_snapshots_v1': PersistedKeyClass.userRecord,

  // B — first-use evidence and explicit choices.
  firstNamePromptSeenKey: PersistedKeyClass.priorUse,
  firstNameKey: PersistedKeyClass.priorUse,
  reminderInvitationShownKey: PersistedKeyClass.priorUse,
  premiumOfferInvitationShownKey: PersistedKeyClass.priorUse,
  reminderEnabledKey: PersistedKeyClass.priorUse,
  reminderHourKey: PersistedKeyClass.priorUse,
  reminderMinuteKey: PersistedKeyClass.priorUse,
  themeModeKey: PersistedKeyClass.priorUse,
  spokenGuidanceEnabledKey: PersistedKeyClass.priorUse,
  thirtyVoiceKey: PersistedKeyClass.priorUse,
  // The retired telemetry's usage-data choice (I-1): removed by the
  // bootstrap, but an explicit choice while it exists.
  legacyTelemetryConsentKey: PersistedKeyClass.priorUse,
  // Today's Circle: every key is first written by the user's own choice of
  // a need (then Start, Pause, Close and the reflection) — none by Today's
  // build or by start-up.
  recommendationPendingWriteKey: PersistedKeyClass.priorUse,
  recommendationDayKey: PersistedKeyClass.priorUse,
  recommendationIntentionKey: PersistedKeyClass.priorUse,
  recommendationActivityIdKey: PersistedKeyClass.priorUse,
  recommendationStatusKey: PersistedKeyClass.priorUse,
  recommendationStartedAtKey: PersistedKeyClass.priorUse,
  recommendationClosedAtKey: PersistedKeyClass.priorUse,
  recommendationAttemptResponseKey: PersistedKeyClass.priorUse,
  recommendationUsefulnessResponseKey: PersistedKeyClass.priorUse,
  recommendationReflectionFinishedKey: PersistedKeyClass.priorUse,
  recommendationLastFamilyKey: PersistedKeyClass.priorUse,
  recommendationPlanIdKey: PersistedKeyClass.priorUse,
  recommendationStageIdKey: PersistedKeyClass.priorUse,
  recommendationPlanCycleIdKey: PersistedKeyClass.priorUse,
  recommendationPlanVersionKey: PersistedKeyClass.priorUse,
  recommendationIsPlanRevisitKey: PersistedKeyClass.priorUse,
  recommendationTreatmentKey: PersistedKeyClass.priorUse,
  recommendationTreatmentSourceKey: PersistedKeyClass.priorUse,
  recommendationTimeWindowKey: PersistedKeyClass.priorUse,
  recommendationOfferedMinutesKey: PersistedKeyClass.priorUse,
  recommendationReasonKey: PersistedKeyClass.priorUse,
  recommendationReplacedFromKey: PersistedKeyClass.priorUse,
  recommendationReplacementReasonKey: PersistedKeyClass.priorUse,
  recommendationPausedAtKey: PersistedKeyClass.priorUse,
  recommendationPausedMsKey: PersistedKeyClass.priorUse,
  recommendationGuidedPositionKey: PersistedKeyClass.priorUse,
  recommendationSessionKey: PersistedKeyClass.priorUse,
  recommendationReplacedTitleKey: PersistedKeyClass.priorUse,
  recommendationReplacedRoutineKey: PersistedKeyClass.priorUse,
  recommendationComposedKey: PersistedKeyClass.priorUse,
  recommendationComposerFallbackKey: PersistedKeyClass.priorUse,
  recommendationPartAnchorMsKey: PersistedKeyClass.priorUse,
  recommendationSkippedKey: PersistedKeyClass.priorUse,

  // C — written without a user action, a clean install included.
  v1PremiumRetiredKey: PersistedKeyClass.internal,
  phaseDPremiumRetiredKey: PersistedKeyClass.internal,
  // The retired telemetry's housekeeping (I-1): removed by the bootstrap.
  legacyTelemetryIdentifierKey: PersistedKeyClass.internal,
  legacyTelemetryLabelKey: PersistedKeyClass.internal,
  firstBreathLastPlayedDateKey: PersistedKeyClass.internal,
  'qa_paced_started_at': PersistedKeyClass.internal,
  'qa_paced_paused_at': PersistedKeyClass.internal,
  'qa_paced_paused_ms': PersistedKeyClass.internal,
  // The usage-data outbox (P1 Option A, I-2): non-critical, and inactive
  // until sharing exists. Never existence evidence.
  'usage_outbox_v2': PersistedKeyClass.internal,

  // Onboarding's own progress.
  onboardingWelcomeSeenKey: PersistedKeyClass.onboardingProgress,
};

/// Whether [prefs] holds evidence that this device used THIRTY before: at
/// least one class A or class B key.
///
/// Read-only and presence-based: only [SharedPreferences.containsKey], on
/// the registry's own keys. No value is read, parsed, type-checked,
/// migrated, repaired or rewritten — so an unreadable, wrong-type or
/// newer-schema record counts safely, untouched.
///
/// Keys in [except] are left out of the answer (G01-01: whether evidence
/// survives the start-up bootstrap's retirements).
bool hasExistingUserEvidence(
  SharedPreferences prefs, {
  Iterable<String> except = const [],
}) {
  for (final MapEntry(:key, :value) in persistedKeyRegistry.entries) {
    final evidence =
        value == PersistedKeyClass.userRecord ||
        value == PersistedKeyClass.priorUse;
    if (evidence && !except.contains(key) && prefs.containsKey(key)) {
      return true;
    }
  }
  return false;
}
