import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:thirty/core/activity_category.dart';
import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/theme/app_theme.dart';
import 'package:thirty/core/worlds/world_scene_role.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/first_breath_provider.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/domain/circle_session.dart';
import 'package:thirty/features/home/domain/recommendation_engine.dart';
import 'package:thirty/features/home/presentation/widgets/activity_guide_sheet.dart';
import 'package:thirty/features/home/presentation/widgets/circle_hero.dart';
import 'package:thirty/features/home/presentation/widgets/circle_session_card.dart';
import 'package:thirty/features/personal_circle/domain/circle_elements.dart';

/// SAF-1 / G-07, founder decision D-SAF-2 (2026-12-06): Movement snack is
/// conditionally cleared with the approved content corrections C1–C9 (C5 as
/// amended by the founder the same day), and two live activities get a
/// point-of-use line (L-W2, L-W3). These tests pin the exact approved words,
/// what must not change, the gates that stay closed, and where each line is
/// actually seen.
///
/// The clearance is conditional: it holds only after independent acceptance
/// and per-external-build verification (gap register, G-07).

const _snack = ActivityId.activeMovementSnack;

// The approved words, exactly. C8 uses the house curly apostrophe (founder
// decision, 2026-12-06).
const _c1 =
    'Clear a small space by a wall. Put a sturdy chair with no wheels '
    'against the wall.';
const _c2 =
    'A clear, non-slip patch of floor, a wall, and a sturdy chair with no '
    'wheels. Avoid slippery socks.';
const _c3 =
    'Stand an arm’s length from the wall, hands flat on it at chest '
    'height. Slowly bend your elbows, then push back.';
const _c4 = '5 to 10 slow ones';
const _c5 =
    'Use a sturdy chair with no wheels, against the wall. Sit near the '
    'front of the chair, feet flat. Stand up slowly, then slowly sit back '
    'down. If you feel light-headed, stop. Sit or stay seated and rest.';
const _c6 = '5 to 10 slow ones';
const _c7 =
    'Rest for a moment. If you feel comfortable, repeat the march, wall '
    'pushes and sit-to-stands at your own pace, with a rest between. Or '
    'stop here.';
const _c8 =
    'One round. Start with 5 wall pushes and 5 sit-to-stands. Use your '
    'hands to help you stand if needed, or skip that move if you don’t '
    'feel steady.';
const _c9 =
    'Stop if you feel pain, dizziness or chest discomfort. Use a sturdy '
    'chair with no wheels, against a wall.';
const _lw2 =
    'Keep a comfortable pace, especially if you need to lift or carry '
    'anything.';
const _lw3 = 'Clear a little space, then put on a song you really like.';

final _today = DateTime(2026, 12, 7, 9);
const _day = '2026-12-07';
late DateTime _clock;

Future<(Widget, ProviderContainer)> _hero(
  Intention need,
  ActivityId activity, {
  bool started = false,
  int minutes = 8,
  int position = 0,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({
    firstBreathLastPlayedDateKey: _day,
    recommendationDayKey: _day,
    recommendationIntentionKey: need.name,
    recommendationActivityIdKey: activity.name,
    recommendationTimeWindowKey: TimeWindow.about20.name,
    recommendationOfferedMinutesKey: minutes,
    recommendationReasonKey: RecommendationReason.bestFit.name,
    if (started) recommendationStatusKey: 'started',
    if (started) recommendationStartedAtKey: _today.toIso8601String(),
    recommendationGuidedPositionKey: ?(position == 0 ? null : position),
  });
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      nowProvider.overrideWithValue(_today),
      eventClockProvider.overrideWithValue(() => _clock),
      // As every profile and release build ships.
      safetyPendingAllowedProvider.overrideWithValue(false),
    ],
  );
  return (
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(412, 915),
            textScaler: TextScaler.linear(textScale),
          ),
          child: const Scaffold(body: CircleHero()),
        ),
      ),
    ),
    container,
  );
}

Widget _sheet(ActivityId activity, Intention need, {double textScale = 1}) =>
    MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(412, 915),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: ActivityGuideSheet(activityId: activity, intention: need),
        ),
      ),
    );

void _useS25(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => _clock = _today);
  final snack = activityDefinition(_snack);

  group('the approved words, exactly (C1–C9, L-W2, L-W3)', () {
    test('Movement snack carries C1–C9 and nothing else changed', () {
      expect(snack.firstAction, _c1);
      expect(snack.preparation, _c2);
      expect(snack.steps[1].instruction, _c3);
      expect(snack.steps[1].cue, _c4);
      expect(snack.steps[3].instruction, _c5);
      expect(snack.steps[3].cue, _c6);
      expect(snack.steps[4].instruction, _c7);
      expect(snack.lighter, _c8);
      expect(snack.safetyNote, _c9);
    });

    test('what the founder kept is unchanged', () {
      expect(snack.title, 'Movement snack');
      expect(snack.fit, {Intention.moreEnergy: NeedFit.primary});
      expect(snack.effort, ActivityEffort.moderate);
      expect(snack.setting, ActivitySetting.indoor);
      expect(snack.family, ActivitySemanticFamily.bodyweightMovement);
      expect(snack.category, ActivityCategory.movement);
      expect(snack.worldRole, WorldSceneRole.move);
      expect(snack.mode, CircleMode.guidedSteps);
      expect(snack.minMinutes, 5);
      expect(snack.typicalMinutes, 8);
      expect(snack.v1Learning, LearningCompatibility.reset);
      expect(snack.pace, isNull);
      expect(snack.whileYoureThere, isEmpty);
      expect(snack.reasons, {
        Intention.moreEnergy:
            'A few simple moves at home, with rests in '
            'between.',
      });
      expect(
        [for (final s in snack.steps) s.name],
        ['March', 'Wall push', 'Rest', 'Sit to stand', 'Again, if you like'],
      );
      expect(snack.steps[0].instruction, 'March on the spot at an easy pace.');
      expect(snack.steps[0].cue, 'about 1 minute');
      expect(
        snack.steps[2].instruction,
        'Stand easy and let your breathing settle.',
      );
      expect(snack.steps[2].cue, 'about 30 seconds');
      expect(snack.steps[4].cue, 'optional');
      expect(
        snack.ending,
        'Finish with a minute of easy marching, slowing down.',
      );
    });

    test('L-W2 replaces only the first household idea; L-W3 only the music '
        'first action', () {
      final chore = activityDefinition(ActivityId.activeHouseholdTask);
      expect(chore.whileYoureThere, [
        _lw2,
        'Put some music on if it helps.',
        'Stop when your time is up, even if the job isn’t finished.',
      ]);
      expect(chore.safetyNote, isNull, reason: 'optional note deferred');
      expect(chore.status, ActivityStatus.live);
      expect(chore.minMinutes, 10);
      expect(chore.typicalMinutes, 15);

      final music = activityDefinition(ActivityId.moveToMusic);
      expect(music.firstAction, _lw3);
      expect(music.safetyNote, isNull, reason: 'optional note deferred');
      expect(music.status, ActivityStatus.live);
      expect(music.minMinutes, 5);
      expect(music.typicalMinutes, 10);
    });

    test('the superseded wording is gone from the catalogue', () {
      final all = [
        for (final a in activityCatalog.values) ...[
          a.firstAction,
          ?a.preparation,
          ?a.lighter,
          ?a.safetyNote,
          ...a.whileYoureThere,
          for (final s in a.steps) ...[s.instruction, s.cue],
        ],
      ].join('\n');
      for (final old in [
        'Clear a small space near a wall and a sturdy chair.',
        'a chair that won’t slide',
        'Hands on the wall at shoulder height.',
        'From the chair, stand up slowly, then sit back down.',
        'Go through the moves once more, or stop here.',
        'One round only.',
        'Move a little quicker than you normally would.',
      ]) {
        expect(all, isNot(contains(old)), reason: old);
      }
      expect(
        activityDefinition(ActivityId.moveToMusic).firstAction,
        isNot('Put on a song you really like.'),
      );
    });
  });

  group('the gates (PRODUCT_V2_CONTRACT — Safety gate)', () {
    const stillGated = {
      ActivityId.briskStepBurst,
      ActivityId.focusedBreathingCount,
      ActivityId.restfulBreathingPause,
    };

    test('only Movement snack moved from pending to live', () {
      expect(snack.status, ActivityStatus.live);
      expect({
        for (final e in activityCatalog.entries)
          if (e.value.status == ActivityStatus.safetyReviewPending) e.key,
      }, stillGated);
      expect(
        activityDefinition(ActivityId.energisingBreathReset).status,
        ActivityStatus.retired,
      );
    });

    test('with the gate closed (profile and release), Movement snack is '
        'offerable for More Energy only; the rest stay closed', () {
      expect(isActivityOfferable(_snack, allowSafetyPending: false), isTrue);
      for (final id in stillGated) {
        expect(isActivityOfferable(id, allowSafetyPending: false), isFalse);
      }
      expect(
        isActivityOfferable(
          ActivityId.energisingBreathReset,
          allowSafetyPending: true,
        ),
        isFalse,
      );
      expect(
        legacySelectorPool(Intention.moreEnergy, allowSafetyPending: false),
        contains(_snack),
      );
      for (final need in [Intention.clearerHead, Intention.gentlerPace]) {
        expect(
          legacySelectorPool(need, allowSafetyPending: false),
          isNot(contains(_snack)),
        );
      }
    });

    test('its existing time fit: the authored 8 minutes, in every window', () {
      for (final window in TimeWindow.values) {
        expect(offeredMinutesFor(snack, window), 8, reason: window.name);
      }
    });

    test('the engine offers it for More Energy with the gate closed, and '
        'never anything still gated or retired', () {
      // A daily user per need and window, 60 days, history fed back (an
      // empty history only ever gets each day's starter).
      final offeredFor = <Intention, Set<ActivityId>>{};
      for (final need in Intention.values) {
        for (final window in TimeWindow.values) {
          final history = <PastCircle>[];
          for (var day = 0; day < 60; day++) {
            final date = DateTime(2026, 12, 7).add(Duration(days: day));
            final d = recommend(
              RecommendationContext(
                date: date,
                need: need,
                window: window,
                allowSafetyPending: false,
              ),
              history,
            );
            expect(d, isNotNull);
            final id = d!.activityId;
            expect(stillGated, isNot(contains(id)));
            expect(id, isNot(ActivityId.energisingBreathReset));
            if (id == _snack) expect(d.offeredMinutes, 8);
            (offeredFor[need] ??= {}).add(id);
            history.add(
              PastCircle(
                date: date,
                need: need,
                activityId: id,
                catalogVersion: catalogVersion,
              ),
            );
          }
        }
      }
      expect(offeredFor[Intention.moreEnergy], contains(_snack));
      expect(offeredFor[Intention.clearerHead], isNot(contains(_snack)));
      expect(offeredFor[Intention.gentlerPace], isNot(contains(_snack)));
    });

    test('no Premium element comes from Movement snack', () {
      for (final element in elementLibrary.values) {
        expect(element.from, isNot(_snack), reason: element.id.name);
      }
    });
  });

  group('the optional second round is guidance only', () {
    test('five steps, one "To finish" page, no loop back to step one', () {
      expect(sessionBodyFor(snack, snack.pace), SessionBody.guided);
      expect(guidedFinishPosition(snack), 5);
      expect(clampGuidedPosition(snack, 5), 5);
      expect(clampGuidedPosition(snack, 6), 5);
      expect(clampGuidedPosition(snack, 99), 5);
    });

    testWidgets('step 5 shows C7 and Next goes to "To finish", not to step '
        'one', (tester) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        _snack,
        started: true,
        position: 4,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(find.text(_c7), findsOneWidget);
      expect(find.text('Step 5 of 5 · Movement snack'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(c.read(recommendationProvider).guidedPosition, 5);
      expect(find.text('To finish'), findsOneWidget);
      expect(find.text(snack.ending), findsOneWidget);
      expect(find.text(snack.steps.first.instruction), findsNothing);
    });
  });

  group('where each line is seen', () {
    testWidgets('C5, with the chair line, runs on the Sit to stand step and '
        'TalkBack reads it whole', (tester) async {
      _useS25(tester);
      final semantics = tester.ensureSemantics();
      final (app, c) = await _hero(
        Intention.moreEnergy,
        _snack,
        started: true,
        position: 3,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(find.text('Sit to stand'), findsOneWidget);
      expect(find.text(_c5), findsOneWidget);
      expect(find.text(_c6), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp(r'^Step 4 of 5\. '))),
        matchesSemantics(
          label: 'Step 4 of 5. Sit to stand. $_c5 $_c6.',
          isLiveRegion: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('C3 and C4 run on the Wall push step', (tester) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        _snack,
        started: true,
        position: 1,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(find.text(_c3), findsOneWidget);
      expect(find.text(_c4), findsOneWidget);
    });

    testWidgets('the how-to sheet shows C1, C2, C8 and C9, with no draft '
        'notice now that it is live', (tester) async {
      _useS25(tester);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_sheet(_snack, Intention.moreEnergy));
      await tester.pump();
      for (final line in [_c1, _c2, _c3, _c5, _c7, _c8, _c9]) {
        await tester.scrollUntilVisible(
          find.text(line),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(line), findsOneWidget, reason: line);
        // The sheet reads each section as one node; the line is in it.
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(line))),
          findsWidgets,
          reason: line,
        );
      }
      expect(find.textContaining('draft', findRichText: true), findsNothing);
      semantics.dispose();
    });

    testWidgets('L-W3 is the first thing a running Move to music shows, and '
        'it is in its how-to sheet', (tester) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        ActivityId.moveToMusic,
        started: true,
        minutes: 10,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(find.text('FIRST'), findsOneWidget);
      expect(find.text(_lw3), findsOneWidget);

      await tester.pumpWidget(
        _sheet(ActivityId.moveToMusic, Intention.moreEnergy),
      );
      await tester.pump();
      expect(find.text(_lw3), findsOneWidget);
    });

    testWidgets('L-W2 is the first idea of a running household task', (
      tester,
    ) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        ActivityId.activeHouseholdTask,
        started: true,
        minutes: 15,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      _clock = _today.add(const Duration(minutes: 4));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('WHILE YOU’RE THERE'), findsOneWidget);
      expect(find.text(_lw2), findsOneWidget);
    });
  });

  group('larger text (2×): nothing clipped, the primary action reachable', () {
    testWidgets('the Sit to stand step', (tester) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        _snack,
        started: true,
        position: 3,
        textScale: 2,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(_c5), findsOneWidget);
      await tester.ensureVisible(find.text('Next'));
      await tester.pump();
      expect(find.text('Next').hitTestable(), findsOneWidget);
    });

    testWidgets('the household task first idea', (tester) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        ActivityId.activeHouseholdTask,
        started: true,
        minutes: 15,
        textScale: 2,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      _clock = _today.add(const Duration(minutes: 4));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      expect(find.text(_lw2), findsOneWidget);
    });

    testWidgets('Move to music, first action', (tester) async {
      _useS25(tester);
      final (app, c) = await _hero(
        Intention.moreEnergy,
        ActivityId.moveToMusic,
        started: true,
        minutes: 10,
        textScale: 2,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(_lw3), findsOneWidget);
    });

    testWidgets('the Movement snack how-to sheet', (tester) async {
      _useS25(tester);
      await tester.pumpWidget(
        _sheet(_snack, Intention.moreEnergy, textScale: 2),
      );
      await tester.pump();
      for (final line in [_c1, _c5, _c8, _c9]) {
        await tester.scrollUntilVisible(
          find.text(line),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull, reason: line);
      }
    });
  });
}
