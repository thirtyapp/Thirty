import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty/core/app/thirty_app.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/core/premium/premium_access.dart';
import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/routing/app_router.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/domain/recommendation_engine.dart';
import 'package:thirty/features/plans/application/circle_plans_provider.dart';
import 'package:thirty/features/plans/domain/circle_plan.dart';
import 'package:thirty/features/plans/domain/plan_copy.dart';
import 'package:thirty/features/plans/domain/plan_stage_provenance.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';

/// G-02 / L-CNT-EN / Batch 9 (the Plans feature): the English output
/// freeze.
///
/// Recorded at the baseline `deae56a0`, before any extraction, from the
/// unchanged code. It holds:
/// - **domain:** every word the Plans domain API produces (`PlanCopy`, the
///   three Plan names and fifteen stage names, `planShortDate`), over an
///   exhaustive probe set: each need, each stage, zero/one/many counts,
///   empty, one-, two- and longer lists, every answer and answer pair, and
///   normal, irregular and malformed stored dates;
/// - **ui:** for twelve Plans screens and dialogs through the real app,
///   every visible paragraph and the whole semantics tree in traversal
///   order.
///
/// After the extraction the same capture must be identical, byte for byte.
///
/// E2 (2026-12-03, ADR-024 "Amendment 2026-12-03 — E2 Plans and Insights
/// copy"): re-recorded once for the eight founder-approved Plans lines.
/// It differs from the deae56a0 recording only in those lines and the
/// layout (rects, wrapping) they cause; the file keeps its name.
///
/// Record (baseline only):
/// `flutter test test/l10n/plans_en_golden_test.dart
///  --dart-define=WRITE_PLANS_GOLDEN=true`
const _golden = 'test/l10n/plans_en_golden_deae56a0.json';
const _write = bool.fromEnvironment('WRITE_PLANS_GOLDEN');

class _SettledEntitlement extends EntitlementNotifier {
  _SettledEntitlement(this._status);
  final EntitlementStatus _status;
  @override
  EntitlementStatus build() => _status;
}

/// The Plans domain's words over the probe set, in a fixed order.
Map<String, String> domainProbes() {
  final out = <String, String>{};
  void put(String key, String value) {
    if (out.containsKey(key)) throw StateError('duplicate probe $key');
    out[key] = value;
  }

  const parts = ['A brisk walk', 'Write it down'];
  const stageNames = [
    'Loosen up',
    'On your feet',
    'Two together',
    'Fresh air',
    'Your mix',
  ];

  // Names.
  for (final plan in launchCirclePlans) {
    put('name/${plan.id}', plan.name);
    for (final s in plan.stages) {
      put('stage/${s.id}', s.name);
    }
  }

  // Fixed words.
  for (final (k, v) in [
    ('title', PlanCopy.title),
    ('subtitle', PlanCopy.subtitle),
    ('intro', PlanCopy.intro),
    ('yourPlan', PlanCopy.yourPlan),
    ('otherPlans', PlanCopy.otherPlans),
    ('allPlans', PlanCopy.allPlans),
    ('stagesHeading', PlanCopy.stagesHeading),
    ('free', PlanCopy.free),
    ('stageFiveMix', PlanCopy.stageFiveMix),
    ('stageFiveTogether', PlanCopy.stageFiveTogether),
    ('today', PlanCopy.today),
    ('waitingFit', PlanCopy.waitingFit),
    ('endedWithoutRecord', PlanCopy.endedWithoutRecord),
    ('allSetAside', PlanCopy.allSetAside),
    ('start', PlanCopy.start),
    ('startWithPremium', PlanCopy.startWithPremium),
    ('continueWithPremium', PlanCopy.continueWithPremium),
    ('carryOn', PlanCopy.carryOn),
    ('pause', PlanCopy.pause),
    ('leave', PlanCopy.leave),
    ('goToToday', PlanCopy.goToToday),
    ('openToday', PlanCopy.openToday),
    ('revisit', PlanCopy.revisit),
    ('seeReview', PlanCopy.seeReview),
    ('leaveTitle', PlanCopy.leaveTitle),
    ('leaveBody', PlanCopy.leaveBody),
    ('leaveCancel', PlanCopy.leaveCancel),
    ('switchTitle', PlanCopy.switchTitle),
    ('switchCancel', PlanCopy.switchCancel),
    ('setAside', PlanCopy.setAside),
    ('nextStage', PlanCopy.nextStage),
    ('againNext', PlanCopy.againNext),
    ('reviewHeading', PlanCopy.reviewHeading),
    ('gentlerNote', PlanCopy.gentlerNote),
    ('usualPacing', PlanCopy.usualPacing),
    ('noAnswers', PlanCopy.noAnswers),
    ('othersUnanswered', PlanCopy.othersUnanswered),
    ('allRejected', PlanCopy.allRejected),
    ('someNotUsefulOthersSetAside', PlanCopy.someNotUsefulOthersSetAside),
    ('comparedHeading', PlanCopy.comparedHeading),
    ('keepOne', PlanCopy.keepOne),
    ('goThroughAgain', PlanCopy.goThroughAgain),
    ('chooseAnother', PlanCopy.chooseAnother),
    ('enough', PlanCopy.enough),
    ('keepTitle', PlanCopy.keepTitle),
    ('keepNote', PlanCopy.keepNote),
    ('inYours', PlanCopy.inYours),
    ('endedToday', PlanCopy.endedToday),
    ('reviewInPlans', PlanCopy.reviewInPlans),
  ]) {
    put('fixed/$k', v);
  }

  // The per-Plan maps.
  for (final plan in launchCirclePlans) {
    put('purpose/${plan.id}', PlanCopy.purpose[plan.id]!);
    put('card/${plan.id}', PlanCopy.card[plan.id]!);
    for (final s in plan.stages.take(4)) {
      put('todayLine/${s.id}', PlanCopy.todayLine[s.id]!);
    }
  }
  put('mapKeys/purpose', PlanCopy.purpose.keys.join('|'));
  put('mapKeys/card', PlanCopy.card.keys.join('|'));
  put('mapKeys/todayLine', PlanCopy.todayLine.keys.join('|'));

  // Needs.
  for (final need in Intention.values) {
    put('ready/${need.name}', PlanCopy.ready(need));
    put('next/${need.name}', PlanCopy.next(need));
    put('waitingOtherNeed/${need.name}', PlanCopy.waitingOtherNeed(need));
  }

  // Numbers.
  for (final n in [0, 1, 2, 3, 5, 10, 1000, 12345]) {
    put('paused/$n', PlanCopy.paused(n));
    put('lapsed/$n', PlanCopy.lapsed(n));
    put('earlierReviewHeading/$n', PlanCopy.earlierReviewHeading(n));
    for (final name in ['Loosen up', 'Your mix']) {
      put('stageHeading/$n/$name', PlanCopy.stageHeading(n, name));
    }
  }
  for (final guided in [0, 1, 2, 3, 4, 5, 12]) {
    for (final aside in [0, 1, 2, 4, 5]) {
      put('reachedEnd/$guided/$aside', PlanCopy.reachedEnd(guided, aside));
      put('left/$guided/$aside', PlanCopy.left(guided, aside));
    }
  }

  // Names and parts in sentences.
  for (final stage in ['Fresh air', 'Out of your head']) {
    put('stageFiveLed/$stage', PlanCopy.stageFiveLed(stage));
    put('revisitPending/$stage', PlanCopy.revisitPending(stage));
    put('onePositive/$stage', PlanCopy.onePositive(stage));
    put('wasNot/$stage', PlanCopy.wasNot(stage));
  }
  for (final part in parts) {
    put('setAsideLeftOut/$part', PlanCopy.setAsideLeftOut(part));
    put('setAsideNotSuggested/$part', PlanCopy.setAsideNotSuggested(part));
    put('setAsideResting/$part/null', PlanCopy.setAsideResting(part, null));
    for (final since in ['12 Oct', '2026-10-12', '']) {
      put(
        'setAsideResting/$part/$since',
        PlanCopy.setAsideResting(part, since),
      );
    }
  }
  put('switchBody', PlanCopy.switchBody('Making room', 'Getting going', 3));
  put('switchBody/1', PlanCopy.switchBody('Slowing down', 'Making room', 1));
  for (final date in ['12 Oct', '1 Jan', '']) {
    put('guidedOn/$date', PlanCopy.guidedOn(date));
  }

  // Lists.
  for (var n = 0; n <= stageNames.length; n++) {
    final items = stageNames.take(n).toList();
    put('severalPositive/$n', PlanCopy.severalPositive(items));
    put('skipped/$n', PlanCopy.skipped(items));
  }

  // Answers.
  for (final a in [...PastUsefulness.values, null]) {
    put('answer/${a?.name}', PlanCopy.answer(a));
  }
  for (final a in PastUsefulness.values) {
    put('youSaid/${a.name}', PlanCopy.youSaid(a));
    for (final stage in ['Fresh air']) {
      put('bothTimes/$stage/${a.name}', PlanCopy.bothTimes(stage, a));
      for (final b in PastUsefulness.values) {
        put(
          'lastTimeThisTime/$stage/${a.name}/${b.name}',
          PlanCopy.lastTimeThisTime(stage, a, b),
        );
      }
    }
  }

  // Today's stage labels and lines.
  for (final plan in launchCirclePlans) {
    for (final s in plan.stages) {
      final provenance = PlanStageProvenance(
        planId: plan.id,
        cycleId: '${plan.id}#1',
        stageNumber: s.number,
        stageId: s.id,
        drawsOn: s.number == 5
            ? [for (final e in plan.stages.take(4)) e.id]
            : const [],
      );
      put('todayLabel/${s.id}', PlanCopy.todayLabel(provenance));
      put('todaySpokenLabel/${s.id}', PlanCopy.todaySpokenLabel(provenance));
      if (s.number < 5) {
        put(
          'todayStageLine/${s.id}',
          PlanCopy.todayStageLine(provenance, cycle: null, answers: const {}),
        );
        continue;
      }
      final cycle = PlanCycle(
        id: '${plan.id}#1',
        number: 1,
        startedOn: '2026-10-01',
        cursor: 5,
        records: [
          for (var n = 1; n <= 4; n++)
            StageRecord(
              stageNumber: n,
              outcome: StageOutcome.guided,
              localDate: '2026-10-0$n',
              circleId: '2026-10-0$n',
            ),
        ],
      );
      for (final (label, answers) in [
        ('none', const <String, PastUsefulness>{}),
        ('one', {'2026-10-02': PastUsefulness.veryUseful}),
        (
          'two',
          {
            '2026-10-01': PastUsefulness.somewhatUseful,
            '2026-10-03': PastUsefulness.veryUseful,
            '2026-10-04': PastUsefulness.notUseful,
          },
        ),
      ]) {
        put(
          'todayStageLine/${s.id}/$label',
          PlanCopy.todayStageLine(provenance, cycle: cycle, answers: answers),
        );
      }
      put(
        'todayStageLine/${s.id}/noCycle',
        PlanCopy.todayStageLine(provenance, cycle: null, answers: const {}),
      );
    }
  }

  // Stored dates: normal, irregular and malformed (shown as stored).
  for (final date in [
    for (var m = 1; m <= 12; m++) '2026-${m.toString().padLeft(2, '0')}-05',
    '2026-10-12',
    '2026-01-01',
    '2026-12-31',
    '2026-1-5',
    '2026-02-28',
    '2026-02-29',
    '2027-02-29',
    '2026-02-30',
    '2026-04-31',
    '2026-10-32',
    '2026-10-45',
    '2026-10-0',
    '2026-10-00',
    '2026-10-+3',
    '2026-10-123',
    'abcd-10-12',
    '2026-13-01',
    '2026-00-10',
    '2026-+9-01',
    '2026-10',
    '2026-10-12-01',
    '2026-10-x',
    '2026-x-12',
    '',
    'not a date',
    '2026-10--3',
  ]) {
    put('planShortDate/$date', planShortDate(date));
  }
  return out;
}

/// Debug hash codes and semantics ids are per-run identities, not output.
String _normalize(String dump) => dump
    .replaceAll(RegExp(r'#[0-9a-f]{5}\b'), '#•')
    .replaceAll(RegExp(r'SemanticsNode#\d+'), 'SemanticsNode#•');

Map<String, Object?> _captureUi(WidgetTester tester) {
  final root = tester
      .renderObject(find.byType(Overlay).first)
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  return {
    'paragraphs': [
      for (final e in find.byType(RichText).evaluate())
        (e.widget as RichText).text.toPlainText(),
    ],
    'semantics': _normalize(
      root.toStringDeep(childOrder: DebugSemanticsDumpOrder.traversalOrder),
    ),
  };
}

void main() {
  final now = DateTime(2026, 10, 14, 9);

  CirclePlansState under(String planId, {int through = 0}) {
    var s = CirclePlansState.empty.start(planId, today: '2026-10-01')!;
    for (var n = 1; n <= through; n++) {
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
        skipped: const [],
      );
    }
    return s;
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    bool entitled = true,
    CirclePlansState? plans,
    String at = '/plans',
  }) async {
    SharedPreferences.setMockInitialValues({
      firstNamePromptSeenKey: true,
      if (plans != null) circlePlansKey: jsonEncode(plans.toJson()),
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        nowProvider.overrideWithValue(now),
        eventClockProvider.overrideWithValue(() => now),
        premiumEntitlementProvider.overrideWithValue(entitled),
        safetyPendingAllowedProvider.overrideWithValue(false),
        entitlementStatusProvider.overrideWith(
          () => _SettledEntitlement(
            entitled ? EntitlementStatus.active : EntitlementStatus.inactive,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const ThirtyApp()),
    );
    await tester.pumpAndSettle();
    appRouter.go(at);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  // Each scenario: how to reach it, as literal English taps (never through
  // PlanCopy, so the route to a screen does not depend on the code under
  // test).
  final scenarios = <String, Future<void> Function(WidgetTester tester)>{
    'free/catalogue': (t) => pumpApp(t, entitled: false),
    'free/detail': (t) =>
        pumpApp(t, entitled: false, at: '/plans/getting_going'),
    'premium/catalogue': (t) => pumpApp(t),
    'premium/detail': (t) => pumpApp(t, at: '/plans/slowing_down'),
    'active/list': (t) => pumpApp(t, plans: under('making_room', through: 2)),
    'active/detail': (t) => pumpApp(
      t,
      plans: under('making_room', through: 2),
      at: '/plans/making_room',
    ),
    'paused/detail': (t) async {
      await pumpApp(
        t,
        plans: under('making_room', through: 2),
        at: '/plans/making_room',
      );
      await tapText(t, 'Pause');
    },
    'leave/dialog': (t) async {
      await pumpApp(
        t,
        plans: under('making_room', through: 2),
        at: '/plans/making_room',
      );
      await tapText(t, 'Leave this Plan');
    },
    'switch/dialog': (t) async {
      await pumpApp(
        t,
        plans: under('getting_going', through: 2),
        at: '/plans/making_room',
      );
      await tapText(t, 'Start this Plan');
    },
    'ended/detail': (t) => pumpApp(
      t,
      plans: under('slowing_down', through: 5),
      at: '/plans/slowing_down',
    ),
    'keep/sheet': (t) async {
      await pumpApp(
        t,
        entitled: false,
        plans: under('making_room', through: 5),
        at: '/plans/making_room',
      );
      await tapText(t, 'Keep one of these Circles');
    },
    'lapsed/detail': (t) => pumpApp(
      t,
      entitled: false,
      plans: under('getting_going', through: 2),
      at: '/plans/getting_going',
    ),
  };

  final golden = <String, Object?>{};

  test('domain: every Plans word over the probe set', () {
    final captured = domainProbes();
    if (_write) {
      golden['domain'] = captured;
      return;
    }
    final recorded =
        (jsonDecode(File(_golden).readAsStringSync())
            as Map<String, Object?>)['domain'];
    expect(
      const JsonEncoder.withIndent('  ').convert(captured),
      const JsonEncoder.withIndent('  ').convert(recorded),
    );
  });

  for (final MapEntry(key: name, value: reach) in scenarios.entries) {
    testWidgets('ui: $name is unchanged', (tester) async {
      final semantics = tester.ensureSemantics();
      await reach(tester);
      final captured = _captureUi(tester);
      semantics.dispose();
      appRouter.go('/');
      await tester.pumpAndSettle();
      if (_write) {
        (golden['ui'] ??= <String, Object?>{}) as Map<String, Object?>;
        (golden['ui']! as Map<String, Object?>)[name] = captured;
        return;
      }
      final recorded =
          ((jsonDecode(File(_golden).readAsStringSync())
                  as Map<String, Object?>)['ui']
              as Map<String, Object?>)[name];
      expect(recorded, isNotNull, reason: 'no golden for $name');
      expect(
        const JsonEncoder.withIndent('  ').convert(captured),
        const JsonEncoder.withIndent('  ').convert(recorded),
      );
    });
  }

  test('the golden covers the whole probe set and every scenario', () {
    if (_write) {
      File(
        _golden,
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(golden));
    }
    final recorded =
        jsonDecode(File(_golden).readAsStringSync()) as Map<String, Object?>;
    expect(recorded.keys, ['domain', 'ui']);
    expect((recorded['ui']! as Map<String, Object?>).keys, scenarios.keys);
    expect(
      (recorded['domain']! as Map<String, Object?>).keys,
      domainProbes().keys,
    );
  });
}
