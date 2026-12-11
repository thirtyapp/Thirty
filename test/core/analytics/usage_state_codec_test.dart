import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_outbox.dart';
import 'package:thirty/core/analytics/usage_state.dart';

import 'support/usage_fakes.dart';

/// The critical state's strict schema (`02_…` §3.2; I-2 mandate §5) and the
/// outbox's lenient decoding (`02_…` §3.3).

const id1 = '0f8fad5b-d9cb-469f-a165-70867728950e';
const id2 = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
const key1 = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
const key2 = '__________________________________________8';

Map<String, Object?> sharing({int generation = 3}) => {
  'phase': 'on',
  'consent_version': 2,
  'consented_on': '2027-01-01',
  'id_created_on': '2027-01-01',
  'endpoint': endpointA,
  'install_id': id1,
  'install_secret': key1,
  'generation': generation,
};

Map<String, Object?> erasure({String id = id2}) => {
  'install_id': id,
  'install_secret': key2,
  'id_created_on': '2026-12-01',
  'endpoint': endpointB,
  'requested_on': '2026-12-20',
  'reason': 'user',
  'attempts': 4,
  'rejections': 0,
  'first_failure_on': '2026-12-20',
};

Map<String, Object?> state() => {
  'format': 1,
  'seq': 17,
  'generation': 3,
  'sharing': sharing(),
  'erasures': [erasure()],
  'notice': {'code': 'erasure_pending', 'on': '2026-12-20'},
};

UsageStateDecodeStatus decode(Object json) =>
    decodeUsageState(jsonEncode(json)).status;

void main() {
  test('a valid state round-trips exactly', () {
    final d = decodeUsageState(jsonEncode(state()));
    expect(d.status, UsageStateDecodeStatus.ok);
    expect(jsonDecode(d.state!.encode()), state());
  });

  test('A-52 (Dart half): an unknown field anywhere is rejected', () {
    expect(decode({...state(), 'x': 1}), UsageStateDecodeStatus.corrupt);
    expect(
      decode({
        ...state(),
        'sharing': {...sharing(), 'x': 1},
      }),
      UsageStateDecodeStatus.corrupt,
    );
    expect(
      decode({
        ...state(),
        'erasures': [
          {...erasure(), 'x': 1},
        ],
      }),
      UsageStateDecodeStatus.corrupt,
    );
    expect(
      decode({
        ...state(),
        'notice': {'code': 'erased', 'on': '2027-01-01', 'x': 1},
      }),
      UsageStateDecodeStatus.corrupt,
    );
  });

  test('missing keys, wrong types and unsupported values are rejected', () {
    final bad = <Map<String, Object?>>[
      {...state()}..remove('seq'),
      {...state(), 'seq': -1},
      {...state(), 'seq': 1.5},
      {...state(), 'seq': '17'},
      {...state(), 'format': 0},
      {...state(), 'format': '1'},
      {...state(), 'erasures': 'none'},
      {
        ...state(),
        'sharing': {...sharing(), 'phase': 'off'},
      },
      {
        ...state(),
        'sharing': {...sharing(), 'install_id': 'ABC'},
      },
      {
        ...state(),
        'sharing': {...sharing(), 'install_id': id1.toUpperCase()},
      },
      {
        ...state(),
        'sharing': {...sharing(), 'install_secret': '$key1='},
      },
      {
        ...state(),
        'sharing': {...sharing(), 'consented_on': '2027-13-01'},
      },
      {
        ...state(),
        'sharing': {...sharing(), 'endpoint': '$endpointA/'},
      },
      {
        ...state(),
        'sharing': {
          ...sharing(),
          'endpoint': 'https://evil.example/functions/v1/usage',
        },
      },
      {
        ...state(),
        'sharing': {...sharing(), 'consent_version': 0},
      },
      {
        ...state(),
        'erasures': [
          {...erasure(), 'reason': 'expired'},
        ],
      },
      {
        ...state(),
        'erasures': [
          {...erasure(), 'first_failure_on': 3},
        ],
      },
      {
        ...state(),
        'notice': {'code': 'gone', 'on': '2027-01-01'},
      },
    ];
    for (final b in bad) {
      expect(decode(b), UsageStateDecodeStatus.corrupt, reason: '$b');
    }
    expect(decodeUsageState('not json').status, UsageStateDecodeStatus.corrupt);
    expect(decodeUsageState('[1]').status, UsageStateDecodeStatus.corrupt);
    expect(
      decodeUsageState('x' * 20000).status,
      UsageStateDecodeStatus.corrupt,
    );
  });

  test('inconsistent generations, duplicates and over-capacity are rejected', () {
    expect(
      decode({...state(), 'generation': 4}),
      UsageStateDecodeStatus.corrupt,
    );
    expect(
      decode({
        ...state(),
        'erasures': [erasure(), erasure()],
      }),
      UsageStateDecodeStatus.corrupt,
    );
    expect(
      decode({
        ...state(),
        'erasures': [erasure(id: id1)],
      }),
      UsageStateDecodeStatus.corrupt,
      reason: 'the active identity can\'t also be pending erasure',
    );
    String nth(int i) =>
        '7c9e6679-7425-40de-944b-e07fc1f90a${i.toRadixString(16).padLeft(2, '0')}';
    final seven = [for (var i = 0; i < 7; i++) erasure(id: nth(i))];
    final eight = [for (var i = 0; i < 8; i++) erasure(id: nth(i))];
    final nine = [for (var i = 0; i < 9; i++) erasure(id: nth(i))];
    expect(decode({...state(), 'erasures': seven}), UsageStateDecodeStatus.ok);
    expect(
      decode({...state(), 'erasures': eight}),
      UsageStateDecodeStatus.corrupt,
      reason: 'an active identity needs a free slot',
    );
    expect(
      decode({...state(), 'sharing': null, 'erasures': eight}),
      UsageStateDecodeStatus.ok,
    );
    expect(
      decode({...state(), 'sharing': null, 'erasures': nine}),
      UsageStateDecodeStatus.corrupt,
    );
  });

  test('a newer payload format is reported as newer, not corrupt', () {
    expect(decode({...state(), 'format': 2}), UsageStateDecodeStatus.newer);
    expect(
      decode({'format': 9, 'whatever': true}),
      UsageStateDecodeStatus.newer,
    );
  });

  group('outbox decoding is lenient and never invents a sendable event', () {
    test('garbage is an empty outbox', () {
      for (final raw in [null, '', 'x', '[]', '{"format":2}', '{"format":1}']) {
        expect(UsageOutboxData.decode(raw).events, isEmpty, reason: raw);
      }
    });

    test('invalid entries are dropped one by one; valid ones survive', () {
      final good = {
        'event_id': id1,
        'generation': 2,
        'body': {
          'event_id': id1,
          'event_name': 'plan_started',
          'schema_version': 1,
          'local_date': '2027-01-10',
          'app_version': '1.7.0+14',
          'build_channel': 'closed_test',
          'premium_state': 'active',
        },
      };
      final raw = jsonEncode({
        'format': 1,
        'events': [
          good,
          {...good, 'event_id': id2}, // id mismatch
          {...good, 'generation': 0},
          {
            ...good,
            'body': {...(good['body']! as Map), 'intention': 'calm'},
          },
          {...good, 'install_secret': key1},
          good, // duplicate
        ],
        'marks': {
          'generation': 2,
          'circles': {
            '2027-01-10': ['offered', 'bogus'],
            'x': ['offered'],
          },
        },
      });
      final o = UsageOutboxData.decode(raw);
      expect(o.events, hasLength(1));
      expect(o.marks.circles.keys, ['2027-01-10']);
      expect(o.marks.circles['2027-01-10'], {UsageCircleStep.offered});
    });
  });
}
