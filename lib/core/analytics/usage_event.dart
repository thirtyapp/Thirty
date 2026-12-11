/// The 18 usage events of P1 Option A (`04_EXACT_EVENT_CONTRACT_AND_KPI_SPEC`
/// Revision 2 §3), as closed types.
///
/// Every field is a closed enum: no event can carry text, a number, a map or
/// a list, so nothing the user types, no need, activity, Plan, Insight,
/// answer, name, billing identifier, product or price can be put in one
/// (`04_…` §4, §6.1; tests E-03…E-05). Each enum's [UsageWireValue.wire] is
/// the exact value sent; `usage_event_contract.dart` holds the frozen names
/// and key sets, and the two are checked against each other (E-02, E-24).
///
/// This slice (I-2) adds no producer: nothing in the app creates one of
/// these yet (I-3).
library;

/// A closed value with its exact wire spelling.
abstract interface class UsageWireValue {
  String get wire;
}

/// `time_window`: the window the user chose (`TimeWindow.name`).
enum UsageTimeWindow implements UsageWireValue {
  about10('about10'),
  about20('about20'),
  upTo30('upTo30');

  const UsageTimeWindow(this.wire);
  @override
  final String wire;
}

/// `circle_kind`: the structural kind of a Circle (`04_…` §3.4). There is
/// no Paced value (D-PACED-1).
enum UsageCircleKind implements UsageWireValue {
  free('free'),
  composed('composed'),
  stage('stage'),
  kept('kept');

  const UsageCircleKind(this.wire);
  @override
  final String wire;
}

/// `offer_entry`: where the Premium offer was opened from.
enum UsageOfferEntry implements UsageWireValue {
  today('today'),
  plans('plans'),
  insights('insights'),
  you('you'),
  other('other');

  const UsageOfferEntry(this.wire);
  @override
  final String wire;
}

/// `purchase_outcome`: exactly the `PurchaseOutcome` values, snake_case.
enum UsagePurchaseOutcome implements UsageWireValue {
  purchased('purchased'),
  confirming('confirming'),
  pending('pending'),
  userCancelled('user_cancelled'),
  unavailable('unavailable'),
  error('error');

  const UsagePurchaseOutcome(this.wire);
  @override
  final String wire;
}

/// `restore_outcome`: exactly the `RestoreOutcome` values, snake_case.
enum UsageRestoreOutcome implements UsageWireValue {
  restored('restored'),
  notFound('not_found'),
  unavailable('unavailable'),
  error('error');

  const UsageRestoreOutcome(this.wire);
  @override
  final String wire;
}

/// `voice_id`, `from_voice_id`, `to_voice_id`: the four shipped voices
/// (`ThirtyVoice.id`).
enum UsageVoice implements UsageWireValue {
  locke('voice_locke_v1'),
  heather('voice_heather_v1'),
  milo('voice_milo_v1'),
  brittney('voice_brittney_v1');

  const UsageVoice(this.wire);
  @override
  final String wire;
}

/// `voice_id` of a guided Circle: a voice, or `none` when nothing speaks.
enum UsageGuidedVoice implements UsageWireValue {
  locke('voice_locke_v1'),
  heather('voice_heather_v1'),
  milo('voice_milo_v1'),
  brittney('voice_brittney_v1'),
  none('none');

  const UsageGuidedVoice(this.wire);
  @override
  final String wire;
}

/// `premium_state` of the envelope. `unknown` is never Free (`04_…` §2).
enum UsagePremiumState implements UsageWireValue {
  active('active'),
  inactive('inactive'),
  unknown('unknown');

  const UsagePremiumState(this.wire);
  @override
  final String wire;
}

/// `build_channel` of the envelope.
enum UsageBuildChannel implements UsageWireValue {
  closedTest('closed_test'),
  production('production');

  const UsageBuildChannel(this.wire);
  @override
  final String wire;
}

/// One usage event: its name and its contract fields, never the envelope.
sealed class UsageEvent {
  const UsageEvent();

  /// The exact `event_name`.
  String get name;

  /// The contract fields, key → closed value. Empty for most events.
  Map<String, UsageWireValue> get fields => const {};
}

/// 1. The identity's day 0 (T3). Never produced outside the core.
final class SharingStarted extends UsageEvent {
  const SharingStarted();
  @override
  String get name => 'sharing_started';
}

/// 2. A day on which THIRTY was opened.
final class AppOpened extends UsageEvent {
  const AppOpened();
  @override
  String get name => 'app_opened';
}

/// 3. Today's offer became a new Circle.
final class CircleOffered extends UsageEvent {
  const CircleOffered(this.timeWindow, this.circleKind);
  final UsageTimeWindow timeWindow;
  final UsageCircleKind circleKind;
  @override
  String get name => 'circle_offered';
  @override
  Map<String, UsageWireValue> get fields => {
    'time_window': timeWindow,
    'circle_kind': circleKind,
  };
}

/// 4. "Not this one today" replaced the offer.
final class CircleReplaced extends UsageEvent {
  const CircleReplaced();
  @override
  String get name => 'circle_replaced';
}

/// 5. A Circle started.
final class CircleStarted extends UsageEvent {
  const CircleStarted(this.circleKind);
  final UsageCircleKind circleKind;
  @override
  String get name => 'circle_started';
  @override
  Map<String, UsageWireValue> get fields => {'circle_kind': circleKind};
}

/// 6. A started Circle was closed. Never evidence that anything was done.
final class CircleClosed extends UsageEvent {
  const CircleClosed(this.circleKind);
  final UsageCircleKind circleKind;
  @override
  String get name => 'circle_closed';
  @override
  Map<String, UsageWireValue> get fields => {'circle_kind': circleKind};
}

/// 7. The after-Circle question was answered — never which, never how.
final class ReflectionAnswered extends UsageEvent {
  const ReflectionAnswered();
  @override
  String get name => 'reflection_answered';
}

/// 8. The Premium offer page was opened.
final class PremiumOfferViewed extends UsageEvent {
  const PremiumOfferViewed(this.offerEntry);
  final UsageOfferEntry offerEntry;
  @override
  String get name => 'premium_offer_viewed';
  @override
  Map<String, UsageWireValue> get fields => {'offer_entry': offerEntry};
}

/// 9. A purchase attempt's outcome.
final class PurchaseResult extends UsageEvent {
  const PurchaseResult(this.outcome);
  final UsagePurchaseOutcome outcome;
  @override
  String get name => 'purchase_result';
  @override
  Map<String, UsageWireValue> get fields => {'purchase_outcome': outcome};
}

/// 10. A restore attempt's outcome.
final class RestoreResult extends UsageEvent {
  const RestoreResult(this.outcome);
  final UsageRestoreOutcome outcome;
  @override
  String get name => 'restore_result';
  @override
  Map<String, UsageWireValue> get fields => {'restore_outcome': outcome};
}

/// 11. A Plan was started — never which.
final class PlanStarted extends UsageEvent {
  const PlanStarted();
  @override
  String get name => 'plan_started';
}

/// 12. Insights were seen — never which family.
final class InsightsViewed extends UsageEvent {
  const InsightsViewed();
  @override
  String get name => 'insights_viewed';
}

/// 13. A suggested change was applied — never which.
final class InsightApplied extends UsageEvent {
  const InsightApplied();
  @override
  String get name => 'insight_applied';
}

/// 14. A voice was previewed.
final class VoicePreviewed extends UsageEvent {
  const VoicePreviewed(this.voice);
  final UsageVoice voice;
  @override
  String get name => 'voice_previewed';
  @override
  Map<String, UsageWireValue> get fields => {'voice_id': voice};
}

/// 15. The first explicit voice choice.
final class VoiceSelected extends UsageEvent {
  const VoiceSelected(this.voice);
  final UsageVoice voice;
  @override
  String get name => 'voice_selected';
  @override
  Map<String, UsageWireValue> get fields => {'voice_id': voice};
}

/// 16. A switch from one voice to a different one. The contract rejects an
/// event whose two voices are the same.
final class VoiceChanged extends UsageEvent {
  const VoiceChanged(this.fromVoice, this.toVoice);
  final UsageVoice fromVoice;
  final UsageVoice toVoice;
  @override
  String get name => 'voice_changed';
  @override
  Map<String, UsageWireValue> get fields => {
    'from_voice_id': fromVoice,
    'to_voice_id': toVoice,
  };
}

/// 17. A guided Circle started, with the voice that will speak or `none`.
final class GuidedCircleStarted extends UsageEvent {
  const GuidedCircleStarted(this.voice);
  final UsageGuidedVoice voice;
  @override
  String get name => 'guided_circle_started';
  @override
  Map<String, UsageWireValue> get fields => {'voice_id': voice};
}

/// 18. The guidance timeline reached its close cue. Not evidence that any
/// activity was done or was useful.
final class GuidedCircleCompleted extends UsageEvent {
  const GuidedCircleCompleted(this.voice);
  final UsageGuidedVoice voice;
  @override
  String get name => 'guided_circle_completed';
  @override
  Map<String, UsageWireValue> get fields => {'voice_id': voice};
}
