import 'dart:convert';

import '../config/telemetry_config.dart';
import 'usage_event_contract.dart';
import 'usage_identity.dart';

/// The critical usage-data state (`02_…` §3.2, payload `format: 1`): the
/// sharing record, the pending erasures and the one notice — one document,
/// always written whole through the native durable store.
///
/// The codec is strict: an unknown or missing key, a wrong type, an
/// unsupported value, an inconsistent generation, a non-canonical endpoint,
/// a duplicated identity or an over-full erasure list makes the payload
/// [UsageStateDecode.corrupt]. A `format` newer than [usageStateFormat] is
/// [UsageStateDecode.newer], and is never rewritten.

/// The payload format this build reads and writes.
const usageStateFormat = 1;

/// Consent version this build requires (`02_…` §3.6).
const usageRequiredConsentVersion = 2;

/// Most pending erasures ever held (`02_…` §3.4).
const usageErasureCapacity = 8;

/// The largest payload accepted, in UTF-8 bytes. A full state is far
/// smaller (about 3 KiB); the native store bounds the file before reading.
const usageStateMaxPayloadBytes = 16384;

enum UsageSharingPhase {
  onUnregistered('on_unregistered'),
  on('on');

  const UsageSharingPhase(this.wire);
  final String wire;
}

enum UsageErasureReason {
  user('user'),
  system('system');

  const UsageErasureReason(this.wire);
  final String wire;
}

/// The one user-visible notice (`02_…` §10.4). Its copy is I-5's.
enum UsageNoticeCode {
  erasurePending('erasure_pending'),
  erased('erased'),

  /// Deletion is not confirmed yet: rejected, or failing for 7 days or more,
  /// or addressed to an endpoint this build may not contact. The request is
  /// kept (H1-3); it is not a statement that anything was deleted.
  unconfirmed('unconfirmed'),
  systemOffInterrupted('system_off_interrupted'),
  systemOffTermsChanged('system_off_terms_changed'),
  systemOffUnrecognised('system_off_unrecognised'),
  systemOffIdUnavailable('system_off_id_unavailable'),

  /// I2-W1-B: a restored ON_UNREGISTERED record was withdrawn at start; a
  /// new explicit opt-in is needed.
  systemOffUnconfirmedOptIn('system_off_unconfirmed_opt_in'),
  unreadable('unreadable');

  const UsageNoticeCode(this.wire);
  final String wire;
}

/// The committed sharing record.
final class UsageSharingRecord {
  const UsageSharingRecord({
    required this.phase,
    required this.consentVersion,
    required this.consentedOn,
    required this.idCreatedOn,
    required this.endpoint,
    required this.installId,
    required this.installSecret,
    required this.generation,
  });

  final UsageSharingPhase phase;
  final int consentVersion;
  final String consentedOn;
  final String idCreatedOn;

  /// Canonical in shape; **not** authorized until checked.
  final String endpoint;
  final String installId;
  final String installSecret;
  final int generation;

  UsageSharingRecord withPhase(UsageSharingPhase phase) => UsageSharingRecord(
    phase: phase,
    consentVersion: consentVersion,
    consentedOn: consentedOn,
    idCreatedOn: idCreatedOn,
    endpoint: endpoint,
    installId: installId,
    installSecret: installSecret,
    generation: generation,
  );

  /// The erasure request that withdraws this identity, addressed to its own
  /// stored endpoint.
  UsageErasureEntry toErasure(UsageErasureReason reason, String today) =>
      UsageErasureEntry(
        installId: installId,
        installSecret: installSecret,
        idCreatedOn: idCreatedOn,
        endpoint: endpoint,
        requestedOn: today,
        reason: reason,
        attempts: 0,
        rejections: 0,
        firstFailureOn: null,
      );

  Map<String, Object?> toJson() => {
    'phase': phase.wire,
    'consent_version': consentVersion,
    'consented_on': consentedOn,
    'id_created_on': idCreatedOn,
    'endpoint': endpoint,
    'install_id': installId,
    'install_secret': installSecret,
    'generation': generation,
  };

  @override
  String toString() => 'UsageSharingRecord(${phase.wire}, gen $generation)';
}

/// One pending erasure: the only reason a key outlives sharing.
final class UsageErasureEntry {
  const UsageErasureEntry({
    required this.installId,
    required this.installSecret,
    required this.idCreatedOn,
    required this.endpoint,
    required this.requestedOn,
    required this.reason,
    required this.attempts,
    required this.rejections,
    required this.firstFailureOn,
  });

  final String installId;
  final String installSecret;
  final String idCreatedOn;

  /// Canonical in shape; **not** authorized until checked.
  final String endpoint;
  final String requestedOn;
  final UsageErasureReason reason;
  final int attempts;
  final int rejections;
  final String? firstFailureOn;

  UsageErasureEntry copyWith({
    int? attempts,
    int? rejections,
    String? firstFailureOn,
  }) => UsageErasureEntry(
    installId: installId,
    installSecret: installSecret,
    idCreatedOn: idCreatedOn,
    endpoint: endpoint,
    requestedOn: requestedOn,
    reason: reason,
    attempts: attempts ?? this.attempts,
    rejections: rejections ?? this.rejections,
    firstFailureOn: firstFailureOn ?? this.firstFailureOn,
  );

  Map<String, Object?> toJson() => {
    'install_id': installId,
    'install_secret': installSecret,
    'id_created_on': idCreatedOn,
    'endpoint': endpoint,
    'requested_on': requestedOn,
    'reason': reason.wire,
    'attempts': attempts,
    'rejections': rejections,
    'first_failure_on': firstFailureOn,
  };

  @override
  String toString() => 'UsageErasureEntry(${reason.wire}, $requestedOn)';
}

final class UsageNotice {
  const UsageNotice(this.code, this.on);
  final UsageNoticeCode code;
  final String on;

  Map<String, Object?> toJson() => {'code': code.wire, 'on': on};
}

/// The whole critical state.
final class UsageCriticalState {
  const UsageCriticalState({
    required this.seq,
    required this.generation,
    required this.sharing,
    required this.erasures,
    required this.notice,
  });

  /// The state before anything was ever committed: no file exists.
  static const empty = UsageCriticalState(
    seq: 0,
    generation: 0,
    sharing: null,
    erasures: [],
    notice: null,
  );

  final int seq;
  final int generation;
  final UsageSharingRecord? sharing;
  final List<UsageErasureEntry> erasures;
  final UsageNotice? notice;

  UsageCriticalState copyWith({
    int? seq,
    int? generation,
    UsageSharingRecord? Function()? sharing,
    List<UsageErasureEntry>? erasures,
    UsageNotice? Function()? notice,
  }) => UsageCriticalState(
    seq: seq ?? this.seq,
    generation: generation ?? this.generation,
    sharing: sharing != null ? sharing() : this.sharing,
    erasures: List.unmodifiable(erasures ?? this.erasures),
    notice: notice != null ? notice() : this.notice,
  );

  Map<String, Object?> toJson() => {
    'format': usageStateFormat,
    'seq': seq,
    'generation': generation,
    'sharing': sharing?.toJson(),
    'erasures': [for (final e in erasures) e.toJson()],
    'notice': notice?.toJson(),
  };

  /// The payload written to the native store.
  String encode() => jsonEncode(toJson());

  /// Whether this state satisfies every invariant the codec enforces.
  bool get isValid => decodeUsageState(encode()).state != null;
}

enum UsageStateDecodeStatus { ok, corrupt, newer }

final class UsageStateDecode {
  const UsageStateDecode._(this.status, [this.state]);
  static const corrupt = UsageStateDecode._(UsageStateDecodeStatus.corrupt);
  static const newer = UsageStateDecode._(UsageStateDecodeStatus.newer);

  final UsageStateDecodeStatus status;
  final UsageCriticalState? state;
}

/// Strictly decodes a payload (`02_…` §3.2).
UsageStateDecode decodeUsageState(String payload) {
  if (utf8.encode(payload).length > usageStateMaxPayloadBytes) {
    return UsageStateDecode.corrupt;
  }
  Object? json;
  try {
    json = jsonDecode(payload);
  } on FormatException {
    return UsageStateDecode.corrupt;
  }
  if (json is! Map<String, Object?>) return UsageStateDecode.corrupt;
  final format = json['format'];
  if (format is int && format > usageStateFormat) return UsageStateDecode.newer;
  try {
    return UsageStateDecode._(UsageStateDecodeStatus.ok, _state(json));
  } on _Invalid {
    return UsageStateDecode.corrupt;
  }
}

final class _Invalid implements Exception {
  const _Invalid();
}

void _require(bool ok) {
  if (!ok) throw const _Invalid();
}

void _exactKeys(Map<String, Object?> map, Set<String> keys) {
  _require(map.length == keys.length && map.keys.every(keys.contains));
}

const _maxCounter = 1 << 40;

int _int(Object? v, {int min = 0, int max = _maxCounter}) {
  _require(v is int && v >= min && v <= max);
  return v as int;
}

String _date(Object? v) {
  _require(isUsageLocalDate(v));
  return v as String;
}

String _endpoint(Object? v) {
  _require(UsageEndpoint.parse(v) != null);
  return v as String;
}

T _enum<T>(Object? v, List<T> values, String Function(T) wire) {
  for (final x in values) {
    if (wire(x) == v) return x;
  }
  throw const _Invalid();
}

Map<String, Object?> _map(Object? v) {
  _require(v is Map<String, Object?>);
  return v as Map<String, Object?>;
}

UsageCriticalState _state(Map<String, Object?> json) {
  _exactKeys(json, {
    'format',
    'seq',
    'generation',
    'sharing',
    'erasures',
    'notice',
  });
  _require(json['format'] == usageStateFormat);
  final generation = _int(json['generation']);
  final sharing = json['sharing'] == null
      ? null
      : _sharing(_map(json['sharing']));
  if (sharing != null) _require(sharing.generation == generation);
  final rawErasures = json['erasures'];
  _require(rawErasures is List);
  final erasures = [for (final e in rawErasures as List) _erasure(_map(e))];
  _require(erasures.length <= usageErasureCapacity);
  // An active identity always leaves a slot for its own withdrawal.
  if (sharing != null) _require(erasures.length < usageErasureCapacity);
  final ids = {for (final e in erasures) e.installId};
  _require(ids.length == erasures.length);
  if (sharing != null) _require(!ids.contains(sharing.installId));
  final notice = json['notice'] == null ? null : _notice(_map(json['notice']));
  return UsageCriticalState(
    seq: _int(json['seq']),
    generation: generation,
    sharing: sharing,
    erasures: List.unmodifiable(erasures),
    notice: notice,
  );
}

UsageSharingRecord _sharing(Map<String, Object?> m) {
  _exactKeys(m, {
    'phase',
    'consent_version',
    'consented_on',
    'id_created_on',
    'endpoint',
    'install_id',
    'install_secret',
    'generation',
  });
  _require(isUsageUuidV4(m['install_id']));
  _require(isUsageSecret(m['install_secret']));
  return UsageSharingRecord(
    phase: _enum(m['phase'], UsageSharingPhase.values, (p) => p.wire),
    consentVersion: _int(m['consent_version'], min: 1, max: 1000),
    consentedOn: _date(m['consented_on']),
    idCreatedOn: _date(m['id_created_on']),
    endpoint: _endpoint(m['endpoint']),
    installId: m['install_id']! as String,
    installSecret: m['install_secret']! as String,
    generation: _int(m['generation'], min: 1),
  );
}

UsageErasureEntry _erasure(Map<String, Object?> m) {
  _exactKeys(m, {
    'install_id',
    'install_secret',
    'id_created_on',
    'endpoint',
    'requested_on',
    'reason',
    'attempts',
    'rejections',
    'first_failure_on',
  });
  _require(isUsageUuidV4(m['install_id']));
  _require(isUsageSecret(m['install_secret']));
  final firstFailure = m['first_failure_on'];
  return UsageErasureEntry(
    installId: m['install_id']! as String,
    installSecret: m['install_secret']! as String,
    idCreatedOn: _date(m['id_created_on']),
    endpoint: _endpoint(m['endpoint']),
    requestedOn: _date(m['requested_on']),
    reason: _enum(m['reason'], UsageErasureReason.values, (r) => r.wire),
    attempts: _int(m['attempts']),
    rejections: _int(m['rejections']),
    firstFailureOn: firstFailure == null ? null : _date(firstFailure),
  );
}

UsageNotice _notice(Map<String, Object?> m) {
  _exactKeys(m, {'code', 'on'});
  return UsageNotice(
    _enum(m['code'], UsageNoticeCode.values, (c) => c.wire),
    _date(m['on']),
  );
}
