import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_access.dart';
import 'package:thirty/core/analytics/usage_transport.dart';

/// A-51's non-UI half: the paged access protocol (`02_…` §8.1).

Map<String, Object?> row([String event = 'circle_offered']) => {
  'event': event,
  'date': '2027-01-09',
  'received': '2027-01-09',
  'app_version': '1.7.0+14',
  'channel': 'closed_test',
  'premium': 'unknown',
  if (event == 'circle_offered') ...{
    'time_window': 'about10',
    'circle_kind': 'free',
  },
};

String cursorId(int n) =>
    '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

UsageHttpResult page({
  required int rows,
  int? total,
  String asOf = '2027-01-10T09:00:00Z',
  int? next,
  String nextAt = '2027-01-10T08:00:00Z',
  Map<String, Object?>? rowOverride,
}) => UsageHttpResult(
  UsageHttpOutcome.response,
  status: 200,
  json: {
    'status': 'ok',
    'as_of': asOf,
    'total': total,
    'rows': [for (var i = 0; i < rows; i++) rowOverride ?? row()],
    'next': next == null
        ? null
        : {'received': nextAt, 'event_id': cursorId(next)},
  },
);

Future<UsageAccessResult> run(
  List<UsageHttpResult> answers, {
  List<Map<String, Object?>>? bodies,
}) {
  var i = 0;
  return fetchUsageAccess(
    launch: (body) async {
      bodies?.add(body);
      return answers[i++];
    },
    stillCurrent: () => true,
  );
}

void main() {
  test('2,500 rows: 3 pages, stable as_of, cursor forward, complete', () async {
    final bodies = <Map<String, Object?>>[];
    final r = await run([
      page(rows: 1000, total: 2500, next: 1),
      page(rows: 1000, next: 2, nextAt: '2027-01-10T08:30:00Z'),
      page(rows: 500),
    ], bodies: bodies);
    expect(r.outcome, UsageAccessOutcome.complete);
    expect(r.rows, hasLength(2500));
    expect(r.total, 2500);
    expect(bodies[0], isEmpty);
    expect(bodies[1]['as_of'], '2027-01-10T09:00:00Z');
    expect((bodies[2]['after'] as Map)['event_id'], cursorId(2));
  });

  test(
    'the daily budget runs out after page 2: "2,000 of 2,500", partial',
    () async {
      final r = await run([
        page(rows: 1000, total: 2500, next: 1),
        page(rows: 1000, next: 2, nextAt: '2027-01-10T08:30:00Z'),
        const UsageHttpResult(
          UsageHttpOutcome.response,
          status: 429,
          json: {'status': 'rate_limited', 'reason': 'daily_pages'},
        ),
      ]);
      expect(r.outcome, UsageAccessOutcome.partialBudget);
      expect(r.rows, hasLength(2000));
      expect(r.total, 2500);
      expect(r.isComplete, isFalse);
    },
  );

  test(
    'a count mismatch without an error is never presented as complete',
    () async {
      final r = await run([page(rows: 10, total: 12)]);
      expect(r.outcome, UsageAccessOutcome.countMismatch);
      expect(r.rows, isEmpty);
    },
  );

  test('protocol violations are explicit errors', () async {
    final cases = <String, List<UsageHttpResult>>{
      'as_of changes': [
        page(rows: 1000, total: 2000, next: 1),
        page(rows: 1000, asOf: '2027-01-11T00:00:00Z'),
      ],
      'cursor does not advance': [
        page(rows: 1000, total: 3000, next: 2),
        page(rows: 1000, next: 1),
      ],
      'next on a short page': [page(rows: 10, total: 20, next: 1)],
      'full page without next': [page(rows: 1000, total: 1500)],
      'more rows than total': [page(rows: 5, total: 3)],
      'no total on page 1': [page(rows: 1)],
      'unknown event': [
        page(rows: 1, total: 1, rowOverride: row('recommendation_shown')),
      ],
      'extra field': [
        page(rows: 1, total: 1, rowOverride: {...row(), 'intention': 'calm'}),
      ],
      'wrong field value': [
        page(
          rows: 1,
          total: 1,
          rowOverride: {...row(), 'circle_kind': 'paced'},
        ),
      ],
      'extra page key': [
        const UsageHttpResult(
          UsageHttpOutcome.response,
          status: 200,
          json: {
            'status': 'ok',
            'as_of': '2027-01-10T09:00:00Z',
            'total': 0,
            'rows': [],
            'next': null,
            'x': 1,
          },
        ),
      ],
      '1001 rows': [page(rows: 1001, total: 1001)],
    };
    for (final MapEntry(key: name, value: answers) in cases.entries) {
      final r = await run(answers);
      expect(r.outcome, UsageAccessOutcome.protocolError, reason: name);
      expect(r.rows, isEmpty, reason: name);
    }
  });

  test('401, network errors and server errors', () async {
    expect(
      (await run([
        const UsageHttpResult(UsageHttpOutcome.response, status: 401),
      ])).outcome,
      UsageAccessOutcome.unknownInstall,
    );
    final mid = await run([
      page(rows: 1000, total: 1500, next: 1),
      const UsageHttpResult(UsageHttpOutcome.networkError),
    ]);
    expect(mid.outcome, UsageAccessOutcome.partialInterrupted);
    expect(mid.rows, hasLength(1000));
    expect(
      (await run([
        const UsageHttpResult(UsageHttpOutcome.redirectRejected, status: 302),
      ])).outcome,
      UsageAccessOutcome.partialInterrupted,
    );
  });

  test(
    'not current any more after an answer: cancelled, results dropped',
    () async {
      var current = true;
      final r = await fetchUsageAccess(
        launch: (body) async {
          current = false;
          return page(rows: 3, total: 3);
        },
        stillCurrent: () => current,
      );
      expect(r.outcome, UsageAccessOutcome.cancelled);
      expect(r.rows, isEmpty);
    },
  );

  test('a refused launch stops paging', () async {
    final r = await fetchUsageAccess(
      launch: (_) async => null,
      stillCurrent: () => true,
    );
    expect(r.outcome, UsageAccessOutcome.cancelled);
  });
}
