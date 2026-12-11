import 'usage_event_contract.dart';
import 'usage_identity.dart';
import 'usage_transport.dart';

/// "See what was sent" — the paged access protocol (`02_…` §8.1,
/// `03_…` §5.7), as data only: the screen, its copy and Copy as text are
/// I-5's.
///
/// Rules:
/// - page 1 fixes `as_of` and `total`; every later page must repeat the same
///   `as_of`, and its cursor must move strictly forward;
/// - a page holds at most [usageAccessPageSize] rows, and a full page must
///   name the next cursor;
/// - every row must be exactly one contract event, as the server returns it;
/// - the result is [UsageAccessOutcome.complete] **only** when the last page
///   has no cursor and the rows fetched equal `total`. Anything else is an
///   explicit partial or error outcome — never a silent completeness claim.
/// - Before each page the caller re-checks that access is still authorized
///   (sharing ON, same generation, no withdrawal); after each answer it
///   checks again, and a stale answer is dropped.

const usageAccessPageSize = 1000;

/// The server's daily page budget (`03_…` §5.7).
const usageAccessDailyPages = 30;

/// A hard stop on runaway paging, above the budget.
const usageAccessMaxPages = usageAccessDailyPages + 5;

enum UsageAccessOutcome {
  /// Every row up to `as_of`, verified against `total`.
  complete,

  /// The daily page budget ran out: some rows, the rest tomorrow.
  partialBudget,

  /// Stopped part-way by the network, a rate limit or a server error.
  partialInterrupted,

  /// No error, but the rows fetched don't equal `total`.
  countMismatch,

  /// An answer broke the protocol (bad shape, cursor, row or `as_of`).
  protocolError,

  /// `401`: the server doesn't recognise this identity (T12).
  unknownInstall,

  /// Not available: sharing isn't ON (or access isn't authorized now).
  unavailable,

  /// Withdrawal or a generation change happened while paging: results
  /// dropped.
  cancelled,
}

/// One row as the server returns it: `event`, `date`, `received`,
/// `app_version`, `channel`, `premium`, plus the event's own fields.
final class UsageAccessRow {
  const UsageAccessRow(this.values);
  final Map<String, String> values;

  String get event => values['event']!;
}

final class UsageAccessResult {
  const UsageAccessResult(
    this.outcome, {
    this.rows = const [],
    this.total,
    this.asOf,
  });

  final UsageAccessOutcome outcome;
  final List<UsageAccessRow> rows;
  final int? total;
  final String? asOf;

  bool get isComplete => outcome == UsageAccessOutcome.complete;
}

/// Launches one access page request with [body] (the caller adds the
/// credentials), or returns `null` if access is no longer authorized.
typedef UsageAccessLaunch =
    Future<UsageHttpResult?> Function(Map<String, Object?> pageBody);

const _rowBaseKeys = {
  'event',
  'date',
  'received',
  'app_version',
  'channel',
  'premium',
};

const _rowFieldKeys = {
  'time_window': 'time_window',
  'circle_kind': 'circle_kind',
  'offer_entry': 'offer_entry',
  'purchase_outcome': 'purchase_outcome',
  'restore_outcome': 'restore_outcome',
  'voice_id': 'voice_id',
  'from_voice_id': 'from_voice_id',
  'to_voice_id': 'to_voice_id',
};

/// One validated row, or `null`.
UsageAccessRow? parseUsageAccessRow(Object? raw) {
  if (raw is! Map) return null;
  final event = raw['event'];
  if (event is! String) return null;
  final keys = usageEventContract[event];
  if (keys == null) return null;
  final expected = {..._rowBaseKeys, ...keys};
  if (raw.length != expected.length || !raw.keys.every(expected.contains)) {
    return null;
  }
  final values = <String, String>{};
  for (final key in expected) {
    final v = raw[key];
    if (v is! String) return null;
    values[key] = v;
  }
  if (!isUsageLocalDate(values['date']) ||
      !isUsageLocalDate(values['received']) ||
      !isUsageAppVersion(values['app_version']) ||
      !const {'closed_test', 'production'}.contains(values['channel']) ||
      !const {'active', 'inactive', 'unknown'}.contains(values['premium'])) {
    return null;
  }
  // The event's own fields, checked as a body would be.
  final body = <String, Object>{
    'event_id': '00000000-0000-4000-8000-000000000000',
    'event_name': event,
    'schema_version': usageSchemaVersion,
    'local_date': values['date']!,
    'app_version': values['app_version']!,
    'build_channel': values['channel']!,
    'premium_state': values['premium']!,
    for (final k in keys) _rowFieldKeys[k]!: values[k]!,
  };
  if (!isValidUsageEventBody(body)) return null;
  return UsageAccessRow(Map.unmodifiable(values));
}

final class _Cursor {
  const _Cursor(this.raw, this.received, this.eventId);
  final Map<String, Object?> raw;
  final DateTime received;
  final String eventId;

  bool isAfter(_Cursor other) {
    final c = received.compareTo(other.received);
    return c > 0 || (c == 0 && eventId.compareTo(other.eventId) > 0);
  }
}

_Cursor? _cursor(Object? raw) {
  if (raw is! Map || raw.length != 2) return null;
  final received = raw['received'];
  final eventId = raw['event_id'];
  if (received is! String || !isUsageUuidV4(eventId)) return null;
  final time = DateTime.tryParse(received);
  if (time == null) return null;
  return _Cursor(
    {'received': received, 'event_id': eventId},
    time,
    eventId as String,
  );
}

/// Fetches every page through [launch]. [stillCurrent] is checked after each
/// answer: if it says no, everything fetched is dropped ([cancelled]).
Future<UsageAccessResult> fetchUsageAccess({
  required UsageAccessLaunch launch,
  required bool Function() stillCurrent,
}) async {
  final rows = <UsageAccessRow>[];
  String? asOf;
  int? total;
  _Cursor? previous;
  for (var page = 0; page < usageAccessMaxPages; page++) {
    final body = <String, Object?>{'as_of': ?asOf, 'after': ?previous?.raw};
    final result = await launch(body);
    if (result == null || !stillCurrent()) {
      return const UsageAccessResult(UsageAccessOutcome.cancelled);
    }
    UsageAccessResult partial(UsageAccessOutcome o) => page == 0
        ? UsageAccessResult(o)
        : UsageAccessResult(
            o,
            rows: List.unmodifiable(rows),
            total: total,
            asOf: asOf,
          );
    if (!result.isResponse) {
      return partial(UsageAccessOutcome.partialInterrupted);
    }
    final status = result.status!;
    final json = result.json;
    if (status == 401) {
      return const UsageAccessResult(UsageAccessOutcome.unknownInstall);
    }
    if (status == 429) {
      final budget = json?['reason'] == 'daily_pages';
      return page == 0
          ? const UsageAccessResult(UsageAccessOutcome.partialInterrupted)
          : partial(
              budget
                  ? UsageAccessOutcome.partialBudget
                  : UsageAccessOutcome.partialInterrupted,
            );
    }
    if (status != 200 || json == null || json['status'] != 'ok') {
      return status >= 500
          ? partial(UsageAccessOutcome.partialInterrupted)
          : const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    const pageKeys = {'status', 'as_of', 'total', 'rows', 'next'};
    if (json.length != pageKeys.length || !json.keys.every(pageKeys.contains)) {
      return const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    final pageAsOf = json['as_of'];
    if (pageAsOf is! String || DateTime.tryParse(pageAsOf) == null) {
      return const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    final pageTotal = json['total'];
    if (page == 0) {
      if (pageTotal is! int || pageTotal < 0) {
        return const UsageAccessResult(UsageAccessOutcome.protocolError);
      }
      asOf = pageAsOf;
      total = pageTotal;
    } else if (pageAsOf != asOf || (pageTotal != null && pageTotal != total)) {
      return const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    final pageRows = json['rows'];
    if (pageRows is! List || pageRows.length > usageAccessPageSize) {
      return const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    for (final raw in pageRows) {
      final row = parseUsageAccessRow(raw);
      if (row == null) {
        return const UsageAccessResult(UsageAccessOutcome.protocolError);
      }
      rows.add(row);
    }
    if (rows.length > total!) {
      return const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    final next = json['next'];
    if (next == null) {
      if (pageRows.length == usageAccessPageSize && rows.length < total) {
        return const UsageAccessResult(UsageAccessOutcome.protocolError);
      }
      final outcome = rows.length == total
          ? UsageAccessOutcome.complete
          : UsageAccessOutcome.countMismatch;
      return UsageAccessResult(
        outcome,
        // A mismatch is never presented as a list.
        rows: outcome == UsageAccessOutcome.complete
            ? List.unmodifiable(rows)
            : const [],
        total: total,
        asOf: asOf,
      );
    }
    final cursor = _cursor(next);
    if (cursor == null ||
        pageRows.length != usageAccessPageSize ||
        (previous != null && !cursor.isAfter(previous))) {
      return const UsageAccessResult(UsageAccessOutcome.protocolError);
    }
    previous = cursor;
  }
  return const UsageAccessResult(UsageAccessOutcome.protocolError);
}
