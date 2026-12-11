import '../premium/entitlement_status.dart';
import 'usage_event.dart';
import 'usage_identity.dart';

/// The frozen usage-event contract (`04_EXACT_EVENT_CONTRACT_AND_KPI_SPEC`
/// Revision 2): the single source of truth for the 18 event names, their
/// exact field keys, every field's allowed values and the envelope.
///
/// A body is sent only if [isValidUsageEventBody] accepts it. The backend
/// copies (`contract.json`, the SQL `event_contract` rows) are generated
/// from this file in I-4, where their parity is tested (E-02 cross-layer);
/// here the Dart model is checked against it (E-02 Dart half, E-24 freeze).

/// `schema_version` of every body.
const usageSchemaVersion = 1;

/// The envelope keys of every body, in their order.
const usageEnvelopeFields = [
  'event_id',
  'event_name',
  'schema_version',
  'local_date',
  'app_version',
  'build_channel',
  'premium_state',
];

/// The 18 event names and their exact field keys (`04_…` §3).
const usageEventContract = <String, List<String>>{
  'sharing_started': [],
  'app_opened': [],
  'circle_offered': ['time_window', 'circle_kind'],
  'circle_replaced': [],
  'circle_started': ['circle_kind'],
  'circle_closed': ['circle_kind'],
  'reflection_answered': [],
  'premium_offer_viewed': ['offer_entry'],
  'purchase_result': ['purchase_outcome'],
  'restore_result': ['restore_outcome'],
  'plan_started': [],
  'insights_viewed': [],
  'insight_applied': [],
  'voice_previewed': ['voice_id'],
  'voice_selected': ['voice_id'],
  'voice_changed': ['from_voice_id', 'to_voice_id'],
  'guided_circle_started': ['voice_id'],
  'guided_circle_completed': ['voice_id'],
};

/// The voice-ID keys whose values include `none` (a guided Circle without
/// a voice), by event.
const _guidedVoiceEvents = {'guided_circle_started', 'guided_circle_completed'};

Set<String> _wires(List<UsageWireValue> values) => {
  for (final v in values) v.wire,
};

/// Every field key's allowed values.
final Map<String, Set<String>> usageFieldValues = Map.unmodifiable({
  'time_window': _wires(UsageTimeWindow.values),
  'circle_kind': _wires(UsageCircleKind.values),
  'offer_entry': _wires(UsageOfferEntry.values),
  'purchase_outcome': _wires(UsagePurchaseOutcome.values),
  'restore_outcome': _wires(UsageRestoreOutcome.values),
  'voice_id': _wires(UsageVoice.values),
  'from_voice_id': _wires(UsageVoice.values),
  'to_voice_id': _wires(UsageVoice.values),
});

final _guidedVoiceValues = _wires(UsageGuidedVoice.values);
final _premiumValues = _wires(UsagePremiumState.values);
final _channelValues = _wires(UsageBuildChannel.values);

final _localDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _appVersion = RegExp(r'^\d{1,4}\.\d{1,4}\.\d{1,4}\+\d{1,9}$');

/// Whether [value] is a real calendar date written `YYYY-MM-DD`.
bool isUsageLocalDate(Object? value) {
  if (value is! String || !_localDate.hasMatch(value)) return false;
  final parsed = DateTime.tryParse('${value}T00:00:00Z');
  if (parsed == null) return false;
  return usageDateKey(parsed) == value;
}

/// `YYYY-MM-DD` of [time]'s own calendar fields.
String usageDateKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')}';

bool isUsageAppVersion(Object? value) =>
    value is String && _appVersion.hasMatch(value);

/// The envelope of one body. Nothing in it identifies the person; the usage
/// data ID and key travel once per batch, never per event.
class UsageEnvelope {
  const UsageEnvelope({
    required this.eventId,
    required this.localDate,
    required this.appVersion,
    required this.buildChannel,
    required this.premiumState,
  });

  final String eventId;
  final String localDate;
  final String appVersion;
  final UsageBuildChannel buildChannel;
  final UsagePremiumState premiumState;
}

/// The exact body sent for [event]: the envelope keys, then its contract
/// fields. Nothing else can be added.
Map<String, Object> usageEventBody(
  UsageEvent event,
  UsageEnvelope envelope,
) => {
  'event_id': envelope.eventId,
  'event_name': event.name,
  'schema_version': usageSchemaVersion,
  'local_date': envelope.localDate,
  'app_version': envelope.appVersion,
  'build_channel': envelope.buildChannel.wire,
  'premium_state': envelope.premiumState.wire,
  for (final MapEntry(:key, :value) in event.fields.entries) key: value.wire,
};

/// Whether [body] is exactly one valid event body: the envelope keys plus
/// its event's contract keys and no other key; every value of the right
/// type and in its closed set. Anything else is never sent.
bool isValidUsageEventBody(Object? body) {
  if (body is! Map) return false;
  final name = body['event_name'];
  if (name is! String) return false;
  final keys = usageEventContract[name];
  if (keys == null) return false;
  final expected = {...usageEnvelopeFields, ...keys};
  if (body.length != expected.length) return false;
  if (!body.keys.every(expected.contains)) return false;
  if (!isUsageUuidV4(body['event_id'])) return false;
  final version = body['schema_version'];
  if (version is! int || version != usageSchemaVersion) return false;
  if (!isUsageLocalDate(body['local_date'])) return false;
  if (!isUsageAppVersion(body['app_version'])) return false;
  if (!_channelValues.contains(body['build_channel'])) return false;
  if (!_premiumValues.contains(body['premium_state'])) return false;
  for (final key in keys) {
    final value = body[key];
    if (value is! String) return false;
    final allowed = key == 'voice_id' && _guidedVoiceEvents.contains(name)
        ? _guidedVoiceValues
        : usageFieldValues[key]!;
    if (!allowed.contains(value)) return false;
  }
  if (name == 'voice_changed' && body['from_voice_id'] == body['to_voice_id']) {
    return false;
  }
  return true;
}

/// `premium_state` from the entitlement (`04_…` §2, E-11). Unresolved —
/// `initializing` or `unavailable` — is `unknown`, never Free.
UsagePremiumState usagePremiumState(EntitlementStatus status) =>
    switch (status) {
      EntitlementStatus.active => UsagePremiumState.active,
      EntitlementStatus.inactive => UsagePremiumState.inactive,
      EntitlementStatus.initializing => UsagePremiumState.unknown,
      EntitlementStatus.unavailable => UsagePremiumState.unknown,
    };

/// `purchase_outcome` from a purchase attempt's [PurchaseOutcome].
UsagePurchaseOutcome usagePurchaseOutcome(PurchaseOutcome outcome) =>
    switch (outcome) {
      PurchaseOutcome.purchased => UsagePurchaseOutcome.purchased,
      PurchaseOutcome.confirming => UsagePurchaseOutcome.confirming,
      PurchaseOutcome.pending => UsagePurchaseOutcome.pending,
      PurchaseOutcome.userCancelled => UsagePurchaseOutcome.userCancelled,
      PurchaseOutcome.unavailable => UsagePurchaseOutcome.unavailable,
      PurchaseOutcome.error => UsagePurchaseOutcome.error,
    };

/// `restore_outcome` from a restore attempt's [RestoreOutcome].
UsageRestoreOutcome usageRestoreOutcome(RestoreOutcome outcome) =>
    switch (outcome) {
      RestoreOutcome.restored => UsageRestoreOutcome.restored,
      RestoreOutcome.notFound => UsageRestoreOutcome.notFound,
      RestoreOutcome.unavailable => UsageRestoreOutcome.unavailable,
      RestoreOutcome.error => UsageRestoreOutcome.error,
    };
