import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/features/personal_circle/domain/stage_brief.dart';
import 'package:thirty/features/plans/application/circle_plans_provider.dart';
import 'package:thirty/features/plans/domain/circle_plan.dart';
import 'package:thirty/features/plans/domain/plan_stage_provenance.dart';

/// G-02 Batch 9: Plans identity and persistence are untouched by moving the
/// Plans words into the catalogue.
///
/// Recorded at the baseline `deae56a0`, from the unchanged code, before any
/// extraction:
/// - **identity:** the three Plan ids, their needs, the fifteen stages'
///   numbers, ids and roles, the stage-1–4 StageBrief ids, the StageBrief
///   library's ids and the storage key;
/// - **persistence:** the exact stored JSON of eleven Plan states reached
///   through the public rules (start, guided stages, pause, resume, switch,
///   leave, the end and another cycle, a revisit, the gentler setting,
///   deleted evidence), and the same JSON read back and written again.
///
/// After the extraction both must be identical, byte for byte. No stored
/// value is a display name.
///
/// Record (baseline only):
/// `flutter test test/features/plans/plans_identity_persistence_test.dart
///  --dart-define=WRITE_PLANS_PERSISTENCE_GOLDEN=true`
const _golden = 'test/features/plans/plans_persistence_golden_deae56a0.json';
const _write = bool.fromEnvironment('WRITE_PLANS_PERSISTENCE_GOLDEN');

/// The eighteen English display names at the baseline (ADR-024 §4).
const _displayNames = [
  'Getting going',
  'Making room',
  'Slowing down',
  'Loosen up',
  'On your feet',
  'Two together',
  'Fresh air',
  'Your mix',
  'Out of your head',
  'Room around you',
  'Down to one',
  'Less coming in',
  'Your way',
  'Slow hands',
  'Ease the body',
  'Something quiet',
  'Somewhere slower',
  'Your pace',
];

CirclePlansState _guided(CirclePlansState s, String planId, int through) {
  for (var n = s.plans[planId]!.current.cursor; n <= through; n++) {
    s = s.recordGuided(
      PlanStageProvenance(
        planId: planId,
        cycleId: s.plans[planId]!.current.id,
        stageNumber: n,
        stageId: '$planId.$n',
      ),
      circleId: '2026-10-0$n',
      today: '2026-10-0$n',
      parts: const ['getItOut:6', 'chooseOne:1', 'clearCorner:8'],
      skipped: n == 2 ? const ['chooseOne'] : const [],
    );
  }
  return s;
}

CirclePlansState _started(String planId) =>
    CirclePlansState.empty.start(planId, today: '2026-10-01')!;

Map<String, CirclePlansState> _states() {
  final room2 = _guided(_started('making_room'), 'making_room', 2);
  final going2 = _guided(_started('getting_going'), 'getting_going', 2);
  final slowing5 = _guided(_started('slowing_down'), 'slowing_down', 5);
  final room3 = _guided(_started('making_room'), 'making_room', 3);
  return {
    'empty': CirclePlansState.empty,
    'started': _started('getting_going'),
    'guided2': room2,
    'paused': room2.pause('making_room')!,
    'resumed': room2.pause('making_room')!.resume('making_room')!,
    'switched': going2.start('making_room', today: '2026-10-05')!,
    'left': room2.leave('making_room', today: '2026-10-05')!,
    'ended': slowing5,
    'again': slowing5.goThroughAgain('slowing_down', today: '2026-10-09')!,
    'revisit': room3.requestRevisit('making_room', 2)!,
    'gentler': room3.keepGentler('making_room', today: '2026-10-04')!,
    'evidenceDeleted': room3.forgetStageEvidence(),
  };
}

Map<String, Object?> _identity() => {
  'storageKey': circlePlansKey,
  'plans': [
    for (final plan in launchCirclePlans)
      {
        'id': plan.id,
        'need': plan.need.name,
        'stages': [
          for (final s in plan.stages)
            {
              'number': s.number,
              'id': s.id,
              'role': s.role.name,
              'briefId': plan.briefFor(s.number)?.id,
            },
        ],
      },
  ],
  'circlePlanById': circlePlanById.keys.toList(),
  'stageBriefIds': stageBriefById.keys.toList(),
};

Map<String, Object?> _persistence() => {
  for (final MapEntry(:key, :value) in _states().entries)
    key: {
      'stored': jsonEncode(value.toJson()),
      'readBack': jsonEncode(
        CirclePlansState.fromJson(
          jsonDecode(jsonEncode(value.toJson())),
        )?.toJson(),
      ),
    },
};

void main() {
  test('identity, the stored JSON and its read-back are unchanged', () {
    final captured = {'identity': _identity(), 'persistence': _persistence()};
    if (_write) {
      File(
        _golden,
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(captured));
    }
    final recorded = jsonDecode(File(_golden).readAsStringSync());
    expect(
      const JsonEncoder.withIndent('  ').convert(captured),
      const JsonEncoder.withIndent('  ').convert(recorded),
    );
  });

  test('no stored Plan state holds a display name: Plans are kept by id', () {
    for (final MapEntry(:key, :value) in _persistence().entries) {
      final stored = (value as Map<String, Object?>)['stored']! as String;
      for (final name in _displayNames) {
        expect(stored, isNot(contains(name)), reason: '$key holds "$name"');
      }
    }
  });

  test('every state reads back to exactly what was stored', () {
    for (final MapEntry(:key, :value) in _persistence().entries) {
      final m = value as Map<String, Object?>;
      expect(m['readBack'], m['stored'], reason: key);
    }
  });
}
