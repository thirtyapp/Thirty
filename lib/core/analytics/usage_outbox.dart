import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../storage/confirmed_write.dart';
import 'usage_event_contract.dart';

/// The non-critical usage outbox (`02_…` §3.1, §4.4; `04_…` §3.5): the event
/// queue and the local marks, in one SharedPreferences value replaced whole.
///
/// **It is never an authority to send.** An event leaves the phone only if
/// the committed critical state, checked at the moment the request is
/// launched, says its own generation is ON (`02_…` §3.3, H1-2). So a stale,
/// partly purged or lost outbox can lose or repeat events, never send one
/// that must not be sent. It holds no key, no usage data ID and nothing
/// outside the event contract; anything malformed is discarded on load.

/// The SharedPreferences key. Classified C (internal) in the persisted-key
/// registry: never evidence of earlier use.
const usageOutboxKey = 'usage_outbox_v2';

/// Most events queued (`02_…` §4.4).
const usageOutboxCapacity = 200;

/// Most events per request.
const usageBatchSize = 25;

/// An event older than this many days at flush is dropped.
const usageEventMaxAgeDays = 7;

/// Observed Circles remembered; older marks are pruned first.
const usageObservedCircleCapacity = 31;

/// One queued event: its exact body, bound to the generation it was
/// recorded under.
final class UsageQueuedEvent {
  const UsageQueuedEvent({
    required this.eventId,
    required this.generation,
    required this.body,
  });

  final String eventId;
  final int generation;
  final Map<String, Object> body;

  bool get isAnchor => body['event_name'] == 'sharing_started';
  String get localDate => body['local_date']! as String;

  Map<String, Object> toJson() => {
    'event_id': eventId,
    'generation': generation,
    'body': body,
  };
}

/// What a Circle's chain has already emitted (`04_…` §3.5 R-1, R-2).
enum UsageCircleStep {
  offered,
  replaced,
  started,
  guided,
  closed,
  reflected,
  completed,
}

/// The local marks: never transmitted.
final class UsageMarks {
  const UsageMarks({
    required this.generation,
    this.appOpenedOn,
    this.insightsViewedOn,
    this.blockedCircle,
    this.circles = const {},
  });

  static const none = UsageMarks(generation: 0);

  /// The generation every mark belongs to; a different generation resets
  /// them all.
  final int generation;
  final String? appOpenedOn;
  final String? insightsViewedOn;

  /// The Circle of the opt-in day: possibly offered before consent, so never
  /// observed (`04_…` §3.5 R-3).
  final String? blockedCircle;

  /// Observed Circles (by `circleId`, a local date) and their emitted steps.
  final Map<String, Set<UsageCircleStep>> circles;

  UsageMarks copyWith({
    String? appOpenedOn,
    String? insightsViewedOn,
    Map<String, Set<UsageCircleStep>>? circles,
  }) => UsageMarks(
    generation: generation,
    appOpenedOn: appOpenedOn ?? this.appOpenedOn,
    insightsViewedOn: insightsViewedOn ?? this.insightsViewedOn,
    blockedCircle: blockedCircle,
    circles: circles ?? this.circles,
  );

  Map<String, Object?> toJson() => {
    'generation': generation,
    'app_opened': appOpenedOn,
    'insights_viewed': insightsViewedOn,
    'blocked': blockedCircle,
    'circles': {
      for (final MapEntry(:key, :value) in circles.entries)
        key: [
          for (final s in UsageCircleStep.values)
            if (value.contains(s)) s.name,
        ],
    },
  };
}

final class UsageOutboxData {
  const UsageOutboxData({required this.events, required this.marks});

  static const empty = UsageOutboxData(events: [], marks: UsageMarks.none);

  final List<UsageQueuedEvent> events;
  final UsageMarks marks;

  UsageOutboxData copyWith({
    List<UsageQueuedEvent>? events,
    UsageMarks? marks,
  }) => UsageOutboxData(
    events: List.unmodifiable(events ?? this.events),
    marks: marks ?? this.marks,
  );

  String encode() => jsonEncode({
    'format': 1,
    'events': [for (final e in events) e.toJson()],
    'marks': marks.toJson(),
  });

  /// Decodes leniently: anything malformed is dropped, never repaired into
  /// something sendable. A wholly unreadable value is [empty].
  static UsageOutboxData decode(String? raw) {
    if (raw == null) return empty;
    Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return empty;
    }
    if (json is! Map || json['format'] != 1) return empty;
    final events = <UsageQueuedEvent>[];
    final seen = <String>{};
    final rawEvents = json['events'];
    if (rawEvents is List) {
      for (final e in rawEvents.take(usageOutboxCapacity)) {
        if (e is! Map || e.length != 3) continue;
        final id = e['event_id'];
        final generation = e['generation'];
        final body = e['body'];
        if (generation is! int || generation < 1) continue;
        if (!isValidUsageEventBody(body)) continue;
        final typed = Map<String, Object>.from(body as Map);
        if (typed['event_id'] != id || !seen.add(id as String)) continue;
        events.add(
          UsageQueuedEvent(eventId: id, generation: generation, body: typed),
        );
      }
    }
    return UsageOutboxData(
      events: List.unmodifiable(events),
      marks: _marks(json['marks']),
    );
  }

  static UsageMarks _marks(Object? raw) {
    if (raw is! Map) return UsageMarks.none;
    final generation = raw['generation'];
    if (generation is! int || generation < 0) return UsageMarks.none;
    String? date(Object? v) => isUsageLocalDate(v) ? v as String : null;
    final circles = <String, Set<UsageCircleStep>>{};
    final rawCircles = raw['circles'];
    if (rawCircles is Map) {
      for (final MapEntry(:key, :value) in rawCircles.entries) {
        if (!isUsageLocalDate(key) || value is! List) continue;
        final steps = <UsageCircleStep>{};
        for (final s in value) {
          for (final step in UsageCircleStep.values) {
            if (step.name == s) steps.add(step);
          }
        }
        if (steps.contains(UsageCircleStep.offered)) circles[key] = steps;
      }
    }
    return UsageMarks(
      generation: generation,
      appOpenedOn: date(raw['app_opened']),
      insightsViewedOn: date(raw['insights_viewed']),
      blockedCircle: date(raw['blocked']),
      circles: pruneUsageCircles(circles),
    );
  }
}

/// Keeps the [usageObservedCircleCapacity] most recent Circles.
Map<String, Set<UsageCircleStep>> pruneUsageCircles(
  Map<String, Set<UsageCircleStep>> circles,
) {
  if (circles.length <= usageObservedCircleCapacity) return circles;
  final keys = circles.keys.toList()..sort();
  final keep = keys.sublist(keys.length - usageObservedCircleCapacity).toSet();
  return {
    for (final MapEntry(:key, :value) in circles.entries)
      if (keep.contains(key)) key: value,
  };
}

/// Where the outbox lives.
abstract interface class UsageOutboxStore {
  /// The stored outbox, or [UsageOutboxData.empty].
  UsageOutboxData load();

  /// Whether [data] was confirmed written. Never throws.
  Future<bool> save(UsageOutboxData data);
}

class SharedPreferencesUsageOutboxStore implements UsageOutboxStore {
  SharedPreferencesUsageOutboxStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  UsageOutboxData load() {
    try {
      final raw = _prefs.get(usageOutboxKey);
      return UsageOutboxData.decode(raw is String ? raw : null);
    } catch (_) {
      return UsageOutboxData.empty;
    }
  }

  @override
  Future<bool> save(UsageOutboxData data) async {
    try {
      final empty = data.events.isEmpty && data.marks.generation == 0;
      await writeConfirmed(
        _prefs,
        usageOutboxKey,
        empty ? null : data.encode(),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
