import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty/core/app/thirty_app.dart';
import 'package:thirty/core/l10n/thirty_locales.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/core/premium/premium_access.dart';
import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/routing/app_router.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/domain/recommendation_engine.dart';
import 'package:thirty/features/plans/domain/circle_plan.dart';
import 'package:thirty/features/plans/domain/plan_copy.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';
import 'package:thirty/l10n/gen/app_localizations.dart';

import 'support/copy_inventory.dart';
import 'support/plans_batch9_keys.dart';
import 'support/onboarding_g01_keys.dart';
import 'support/p3_1_disclaimer_keys.dart';

/// G-02 / L-CNT-EN / Batch 9: the whole Plans feature's words move from
/// Dart into THIRTY's English catalogue — 136 copy records and 2
/// accessibility records of the hard-coded baseline (mapped one by one in
/// `plans_extraction_mapping.tsv`). The English output itself is frozen by
/// `plans_en_golden_test.dart`, Plans identity and stored data by
/// `../features/plans/plans_identity_persistence_test.dart`; this file
/// checks the catalogue, the extraction's completeness and how the words
/// are read.
const _arbPath = 'lib/l10n/arb/app_en.arb';
const _mappingPath = 'test/l10n/plans_extraction_mapping.tsv';
const _baselinePath = 'test/l10n/hardcoded_copy_baseline.tsv';

/// The 128 Batch 9 messages exactly as appended (ADR-024's frozen words),
/// with the eight E2 values approved by the founder on 2026-12-03 (ADR-024,
/// "Amendment 2026-12-03 — E2 Plans and Insights copy").
const _pinned = <String, String>{
  'planGettingGoingName': 'Getting going',
  'planMakingRoomName': 'Making room',
  'planSlowingDownName': 'Slowing down',
  'planGettingGoingStage1Name': 'Loosen up',
  'planGettingGoingStage2Name': 'On your feet',
  'planGettingGoingStage3Name': 'Two together',
  'planGettingGoingStage4Name': 'Fresh air',
  'planGettingGoingStage5Name': 'Your mix',
  'planMakingRoomStage1Name': 'Out of your head',
  'planMakingRoomStage2Name': 'Room around you',
  'planMakingRoomStage3Name': 'Down to one',
  'planMakingRoomStage4Name': 'Less coming in',
  'planMakingRoomStage5Name': 'Your way',
  'planSlowingDownStage1Name': 'Slow hands',
  'planSlowingDownStage2Name': 'Ease the body',
  'planSlowingDownStage3Name': 'Something quiet',
  'planSlowingDownStage4Name': 'Somewhere slower',
  'planSlowingDownStage5Name': 'Your pace',
  'plansPageTitle': 'Plans',
  'plansPageSubtitle': 'Where your next few Circles are going.',
  'plansPageIntro':
      'A Plan guides a few Circles around one need. It waits on days you choose something else.',
  'plansYourPlanSectionTitle': 'Your Plan',
  'plansOtherPlansSectionTitle': 'Other Plans',
  'plansAllPlansSectionTitle': 'Plans',
  'planStagesSectionTitle': 'The five stages',
  'plansFreeNote':
      'Plans run with Premium. Each one is five Circles with a direction, on the days you choose its need.',
  'planGettingGoingPurpose':
      'A few Circles that try different ways of getting moving, at home and outside, and end with a mix of what suited you.',
  'planGettingGoingCard':
      'From a stretch at home to time outside, in five Circles.',
  'planMakingRoomPurpose':
      'A few Circles that make a little room: on paper, around you and in what you let in. They end with a mix of what suited you.',
  'planMakingRoomCard': 'Paper, then a space, then one thing. Five Circles.',
  'planSlowingDownPurpose':
      'A few unhurried Circles: something in your hands, an easy stretch, something quiet and a slower place. They end with a mix of what suited you.',
  'planSlowingDownCard':
      'Hands, body, quiet, then a slower place. Five Circles.',
  'planGettingGoingStage1TodayLine': 'Start small: a stretch at home.',
  'planGettingGoingStage2TodayLine':
      'One part that keeps you on your feet for a while.',
  'planGettingGoingStage3TodayLine':
      'Two kinds of moving, one after the other.',
  'planGettingGoingStage4TodayLine':
      'Take it outside: a walk, or air at an open door.',
  'planMakingRoomStage1TodayLine':
      'Everything on your mind onto paper. No sorting yet.',
  'planMakingRoomStage2TodayLine': 'Clear one space around you.',
  'planMakingRoomStage3TodayLine': 'Narrow it down to one thing.',
  'planMakingRoomStage4TodayLine':
      'Screens down, and just one thing coming in.',
  'planSlowingDownStage1TodayLine':
      'Something warm, or one small thing to look after.',
  'planSlowingDownStage2TodayLine':
      'An easy stretch, only as far as is comfortable.',
  'planSlowingDownStage3TodayLine': 'One quiet thing to listen to or read.',
  'planSlowingDownStage4TodayLine':
      'Somewhere slower: outside, or by an open door.',
  'planStageFiveMixLine': 'A mix of this Plan’s earlier stages.',
  'planStageFiveLedLine': 'Built around {stage}, which you said was useful.',
  'planStageFiveTogetherLine': 'The stages you said were useful, together.',
  'planReadyLine':
      'Five Circles on days you choose {need}. It waits on other days.',
  'planStageHeading': 'Stage {number} of 5 · {stage}',
  'planNextLine':
      'Next time you choose {need}, your Circle follows this stage.',
  'planTodayLine': 'Today’s Circle follows this stage.',
  'planWaitingOtherNeedLine': 'Waiting for your next {need} day.',
  'planWaitingFitLine':
      'Today’s Circle couldn’t follow this stage. The stage will wait.',
  'planPausedLine':
      'Paused at stage {stage}. It stays here until you carry on.',
  'planLapsedLine': 'Saved at stage {stage}. It carries on with Premium.',
  'planReachedEndAllGuidedLine':
      'This Plan has reached its end. All five stages guided.',
  'planReachedEndLine':
      'This Plan has reached its end: {guided, plural, one{{guided} stage} other{{guided} stages}} guided, {setAside, plural, one{{setAside} stage} other{{setAside} stages}} set aside.',
  'planEndedWithoutRecordLine': 'This Plan has reached its end.',
  'planLeftLine':
      'You left this Plan: {guided, plural, one{{guided} stage} other{{guided} stages}} guided, {setAside, plural, one{{setAside} stage} other{{setAside} stages}} set aside.',
  'planAllSetAsideLine':
      'Every stage of this Plan uses parts you’ve left out, parts you’ve asked THIRTY not to suggest, or parts that are resting for now.',
  'planRevisitPendingLine': '{stage} again next time.',
  'planSetAsideLeftOutLine':
      'Set aside this time: it’s built around {part}, which you’ve asked THIRTY to leave out.',
  'planSetAsideRestingLine':
      'Set aside this time: it’s built around {part}, which is resting after you said it wasn’t useful.',
  'planSetAsideRestingSinceLine':
      'Set aside this time: it’s built around {part}, which is resting after you said it wasn’t useful on {since}.',
  'planSetAsideNotSuggestedLine':
      'Set aside this time: it’s built around {part}, which you asked THIRTY not to suggest.',
  'planStartAction': 'Start this Plan',
  'planStartWithPremiumAction': 'Start with Premium',
  'planCarryOnWithPremiumAction': 'Carry on with Premium',
  'planCarryOnAction': 'Carry on',
  'planPauseAction': 'Pause',
  'planLeaveAction': 'Leave this Plan',
  'planGoToTodayAction': 'Go to Today',
  'planOpenTodayAction': 'Open today’s Circle',
  'planRevisitAction': 'This stage again next time',
  'planSeeReviewAction': 'See what you told THIRTY',
  'planLeaveDialogTitle': 'Leave this Plan?',
  'planLeaveDialogBody':
      'Its Circles stay in your history. You can start it again from stage 1.',
  'planLeaveDialogStayAction': 'Stay',
  'planLeaveDialogConfirmAction': 'Leave',
  'planSwitchDialogTitle': 'Start another Plan?',
  'planSwitchDialogBody':
      'Starting {starting} will pause {pausing} at stage {stage}. You can come back to it later.',
  'planSwitchDialogNotNowAction': 'Not now',
  'planStageGuidedOnStatus': 'Guided {date}',
  'planStageSetAsideStatus': 'Set aside',
  'planStageNextStatus': 'Next',
  'planStageAgainNextStatus': 'Again next time',
  'planReviewHeading': 'What you told THIRTY',
  'planEarlierReviewHeading': 'What you told THIRTY · cycle {cycle}',
  'planGentlerNote': 'Circles in this cycle are being kept gentler.',
  'planUsualPacingAction': 'Use usual pacing',
  'planReviewNoAnswersLine':
      'You didn’t answer after these Circles, so THIRTY can’t say which stages suited you.',
  'planReviewOnePositiveLine': 'You said {stage} was useful.',
  'planReviewOthersUnansweredLine': 'You didn’t answer after the others.',
  'planReviewWasNotLine': 'You said {stage} wasn’t.',
  'planReviewSeveralPositiveLine':
      'You said these stages were useful: {stages}.',
  'planReviewAllRejectedLine':
      'You said none of these stages was useful, so THIRTY hasn’t made a last Circle from them.',
  'planReviewSomeNotUsefulLine':
      'Some stages didn’t feel useful, and THIRTY set the others aside. It hasn’t made a last Circle from them.',
  'planAnswerVeryUseful': 'Very useful',
  'planAnswerSomewhatUseful': 'Somewhat useful',
  'planAnswerNotUseful': 'Not useful',
  'planAnswerNone': 'No answer',
  'planReviewYouSaid':
      'You said {answer, select, veryUseful{very useful} somewhatUseful{somewhat useful} notUseful{not useful} other{no answer}}',
  'planComparedHeading': 'Compared with last time',
  'planReviewBothTimesLine':
      '{stage} · {answer, select, veryUseful{Very useful} somewhatUseful{Somewhat useful} notUseful{Not useful} other{No answer}} both times.',
  'planReviewLastTimeThisTimeLine':
      '{stage} · {last, select, veryUseful{Very useful} somewhatUseful{Somewhat useful} notUseful{Not useful} other{No answer}} last time, {now, select, veryUseful{very useful} somewhatUseful{somewhat useful} notUseful{not useful} other{no answer}} this time.',
  'planSkippedLine': 'Skipped: {parts}',
  'planKeepOneAction': 'Keep one of these Circles',
  'planKeepSheetTitle': 'Keep one of these Circles',
  'planGoThroughAgainAction': 'Go through it again',
  'planChooseAnotherAction': 'Choose another Plan',
  'planEnoughAction': 'That’s enough for now',
  'planKeepNote':
      'Kept Circles stay yours, with or without Premium. You’ll find this one in Yours, under You.',
  'planInYoursStatus': 'In Yours',
  'planKeepSheetDismissLabel': 'Close',
  'planEndedTodayLine': 'Your Plan has reached its end.',
  'planReviewInPlansAction': 'Review in Plans',
  'planTodayStageLabel': '{plan} · Stage {number} of 5',
  'planTodayStageSpokenLabel': '{plan}, stage {number} of 5',
  'planListTwo': '{first} and {second}',
  'planListEnd': '{rest} and {last}',
  'planListComma': '{first}, {rest}',
  'planShortDate': '{date}',
  'planShortDateIrregular': '{day} {month}',
  'plansOtherPlanLine': '{need} · {card}',
  'plansCatalogueCardSemanticsLabel':
      '{plan}. {need}. {card} Stages: {stages}.',
  'planStageRowSpokenTitle': 'Stage {number}, {stage}',
  'planDetailAppBarTitle': 'Plan',
  'planDetailStageRowTitle': '{number} · {stage}',
};

Map<String, Object?> _arb() =>
    jsonDecode(File(_arbPath).readAsStringSync()) as Map<String, Object?>;

List<String> _plansSources() => [
  for (final f in Directory('lib/features/plans').listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart')) f.path.replaceAll(r'\', '/'),
]..sort();

class _SettledEntitlement extends EntitlementNotifier {
  _SettledEntitlement(this._status);
  final EntitlementStatus _status;
  @override
  EntitlementStatus build() => _status;
}

void main() {
  // First in this file (its own isolate): the app's Material localizations
  // load their date data before any Plans date is formatted — the order a
  // running app has. Plans dates are the same as when THIRTY's own
  // fallback loads the data first (plans_en_golden_test.dart's order).
  testWidgets('dates, after the app loaded its own date data: "12 Oct" for '
      'every month, irregular days as stored, anything else unchanged', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: thirtyLocalizationsDelegates,
        supportedLocales: thirtyReleaseLocales,
        localeListResolutionCallback: thirtyLocaleListResolution,
        home: const SizedBox(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      [for (var m = 1; m <= 12; m++) planShortDate('2026-$m-5')],
      [
        '5 Jan',
        '5 Feb',
        '5 Mar',
        '5 Apr',
        '5 May',
        '5 Jun',
        '5 Jul',
        '5 Aug',
        '5 Sep',
        '5 Oct',
        '5 Nov',
        '5 Dec',
      ],
    );
    for (final (stored, shown) in [
      ('2026-10-12', '12 Oct'),
      ('2026-10-05', '5 Oct'),
      ('2027-02-29', '29 Feb'),
      ('2026-02-30', '30 Feb'),
      ('2026-10-45', '45 Oct'),
      ('2026-10-0', '0 Oct'),
      ('2026-10-123', '123 Oct'),
      ('abcd-10-12', '12 Oct'),
      ('2026-13-01', '2026-13-01'),
      ('2026-10', '2026-10'),
      ('2026-10-12-01', '2026-10-12-01'),
      ('', ''),
    ]) {
      expect(planShortDate(stored), shown, reason: stored);
    }
  });

  group('the catalogue', () {
    test('holds the 24 earlier messages, then exactly the 128 Batch 9 keys '
        'in order, with their pinned English', () {
      final c = _arb();
      final keys = [
        for (final k in c.keys)
          if (!k.startsWith('@')) k,
      ];
      expect(plansBatch9Keys, hasLength(128));
      expect(plansBatch9Keys.toSet(), hasLength(128));
      expect(
        keys,
        hasLength(
          24 + 128 + onboardingG01Keys.length + p31DisclaimerKeys.length,
        ),
      );
      expect(keys[23], 'firstNameEditorDismissBarrierLabel');
      expect(keys.skip(24).take(128).toList(), plansBatch9Keys);
      // Only G-01's onboarding keys (onboarding_catalogue_test.dart), then
      // P3-1's wellbeing disclaimer keys (arb_content_guard_test.dart),
      // follow Batch 9.
      expect(keys.skip(24 + 128).toList(), [
        ...onboardingG01Keys,
        ...p31DisclaimerKeys,
      ]);
      expect(_pinned.keys.toList(), plansBatch9Keys);
      for (final MapEntry(:key, :value) in _pinned.entries) {
        expect(c[key], value, reason: key);
      }
    });

    test('every Batch 9 key says where and what it is, and types every '
        'placeholder; dates carry an explicit pattern', () {
      final c = _arb();
      for (final key in plansBatch9Keys) {
        final meta = c['@$key']! as Map<String, Object?>;
        final description = meta['description']! as String;
        expect(description.length, greaterThan(40), reason: key);
        expect(
          description,
          matches(
            RegExp(r'^(Plans|A Plan|Today|The leave|The switch|The Keep)'),
          ),
          reason: key,
        );
        final placeholders =
            (meta['placeholders'] as Map<String, Object?>?) ?? const {};
        for (final MapEntry(key: name, value: spec) in placeholders.entries) {
          final type = (spec! as Map<String, Object?>)['type'];
          expect(type, isIn(['String', 'int', 'DateTime']), reason: key);
          if (type == 'DateTime') {
            expect((spec as Map)['isCustomDateFormat'], 'true', reason: key);
            expect(spec['format'], isIn(['d MMM', 'MMM']), reason: key);
          }
          expect(description, contains('{$name}'), reason: '$key {$name}');
        }
      }
    });

    test('Batch 8\'s guarantee holds: no generic or shared Cancel key', () {
      expect(
        [
          for (final k in _arb().keys)
            if (!k.startsWith('@') && k.toLowerCase().contains('cancel')) k,
        ],
        ['firstNameEditorCancelAction'],
      );
    });
  });

  group('the extraction is complete', () {
    final mapping = [
      for (final line in File(_mappingPath).readAsLinesSync())
        if (line.isNotEmpty && !line.startsWith('#')) line.split('\t'),
    ];

    test('the mapping lists the 136 copy and 2 a11y records, each with what '
        'carries it, and every Batch 9 key carries a record', () {
      expect(mapping, hasLength(138));
      expect(mapping.where((r) => r[0] == 'copy'), hasLength(136));
      expect(mapping.where((r) => r[0] == 'a11y'), hasLength(2));
      final carried = <String>{};
      for (final r in mapping) {
        expect(r, hasLength(5), reason: r.join(' | '));
        expect(r[1], startsWith('lib/features/plans/'));
        for (final w in RegExp(r'[A-Za-z][A-Za-z0-9]*').allMatches(r[4])) {
          if (_arb().containsKey(w.group(0))) carried.add(w.group(0)!);
        }
      }
      expect(plansBatch9Keys.where((k) => !carried.contains(k)), isEmpty);
      expect(carried, contains('brandName'));
    });

    test('no mapped record is still in the baseline, which keeps 852 copy, '
        '66 a11y and 3 Android records and nothing under Plans', () {
      final baseline = readBaseline(_baselinePath);
      for (final r in mapping) {
        expect(
          baseline.containsKey('${r[0]}\t${r[1]}\t${unescapeField(r[3])}'),
          isFalse,
          reason: r.join(' | '),
        );
      }
      int kind(String k) =>
          baseline.keys.where((e) => e.startsWith('$k\t')).length;
      // I-1: 862 less the 7 copy records of the removed legacy telemetry
      // (cohort labels, identifier format, Supabase defines, usage-data row).
      // I-2: less the 3 compile-time define names (two RevenueCat, one debug
      // route) that S-8 no longer reads as copy (`.fromEnvironment(`).
      expect(kind('copy'), 852);
      expect(kind('a11y'), 66);
      expect(kind('android'), 3);
      expect(
        baseline.keys.where((k) => k.contains('lib/features/plans/')),
        isEmpty,
      );
    });

    test(
      'no Plans source file holds hard-coded copy or accessibility text',
      () {
        expect(dartCandidates(_plansSources()).map((c) => c.id), isEmpty);
      },
    );
  });

  group('how the words are read', () {
    final sources = {
      for (final f in _plansSources()) f: File(f).readAsStringSync(),
    };
    final all = sources.values.join('\n');

    test('every Batch 9 key is read by the Plans feature, and the wordmark\'s '
        'label is the existing brandName', () {
      for (final key in plansBatch9Keys) {
        expect(all, contains('.$key'), reason: key);
      }
      expect(
        sources['lib/features/plans/presentation/plans_page.dart'],
        contains('label: context.l10n.brandName,'),
      );
    });

    test('Plans dates use the catalogue\'s explicit patterns: no hand-written '
        'month list or date pattern remains', () {
      for (final MapEntry(:key, :value) in sources.entries) {
        expect(value, isNot(contains('DateFormat(')), reason: key);
        expect(value, isNot(contains("'Oct'")), reason: key);
        expect(value, isNot(contains('_shortMonths')), reason: key);
      }
      final copy = sources['lib/features/plans/domain/plan_copy.dart']!;
      expect(copy, contains('planWords.planShortDate('));
      expect(copy, contains('planWords.planShortDateIrregular('));
    });

    test('plan_end_card.dart: only the one const is gone', () {
      final card =
          sources['lib/features/plans/presentation/plan_end_card.dart']!;
      expect(card, contains('child: Text(PlanCopy.reviewInPlans),'));
      expect(card, isNot(contains('const Text(PlanCopy.reviewInPlans)')));
      expect(
        card,
        contains('Text(PlanCopy.endedToday, style: textTheme.bodyLarge)'),
      );
    });

    test('names come from the catalogue by id, never the reverse', () {
      const planKeys = {
        'getting_going': 'GettingGoing',
        'making_room': 'MakingRoom',
        'slowing_down': 'SlowingDown',
      };
      final c = _arb();
      for (final plan in launchCirclePlans) {
        final camel = planKeys[plan.id]!;
        expect(plan.name, c['plan${camel}Name'], reason: plan.id);
        for (final s in plan.stages) {
          expect(s.id, '${plan.id}.${s.number}');
          expect(s.name, c['plan${camel}Stage${s.number}Name'], reason: s.id);
        }
      }
      expect(
        () => const PlanStage(1, 'unknown.1', StageRole.begin).name,
        throwsArgumentError,
      );
      expect(
        () => const CirclePlanDefinition(
          'unknown',
          Intention.moreEnergy,
          [],
        ).name,
        throwsArgumentError,
      );
    });

    test('English on every device language (G-5C): the Plans words resolve '
        'like the app', () {
      final english = lookupAppLocalizations(const Locale('en'));
      expect(planWords.localeName, 'en');
      for (final locale in const [
        Locale('fr', 'FR'),
        Locale('nl', 'BE'),
        Locale('es', 'ES'),
        Locale('de', 'DE'),
        Locale('it', 'IT'),
        Locale('ja', 'JP'),
      ]) {
        final words = lookupAppLocalizations(resolveThirtyLocale([locale]));
        expect(words.localeName, 'en', reason: '$locale');
        expect(words.planGettingGoingName, english.planGettingGoingName);
        expect(words.plansPageIntro, english.plansPageIntro);
      }
    });
  });

  group('explicit English edge cases', () {
    test('lists: none, one, two, three and five', () {
      const s = ['Loosen up', 'On your feet', 'Two together', 'Fresh air'];
      expect(
        PlanCopy.severalPositive([]),
        'You said these stages were useful: .',
      );
      expect(
        PlanCopy.severalPositive(s.take(1).toList()),
        'You said these stages were useful: Loosen up.',
      );
      expect(
        PlanCopy.severalPositive(s.take(2).toList()),
        'You said these stages were useful: Loosen up and On your feet.',
      );
      expect(
        PlanCopy.severalPositive(s.take(3).toList()),
        'You said these stages were useful: Loosen up, On your feet and Two '
        'together.',
      );
      expect(
        PlanCopy.severalPositive([...s, 'Your mix']),
        'You said these stages were useful: Loosen up, On your feet, Two '
        'together, Fresh air and Your mix.',
      );
      expect(PlanCopy.skipped([]), 'Skipped: ');
      expect(PlanCopy.skipped(['A brisk walk']), 'Skipped: A brisk walk');
      expect(
        PlanCopy.skipped(['A brisk walk', 'Write it down', 'Tidy one surface']),
        'Skipped: A brisk walk, Write it down, Tidy one surface',
      );
    });

    test('counts: zero, one and many stages', () {
      expect(
        PlanCopy.reachedEnd(5, 0),
        'This Plan has reached its end. All five stages guided.',
      );
      expect(
        PlanCopy.reachedEnd(1, 0),
        'This Plan has reached its end: 1 stage guided, 0 stages set aside.',
      );
      expect(
        PlanCopy.reachedEnd(3, 1),
        'This Plan has reached its end: 3 stages guided, 1 stage set aside.',
      );
      expect(
        PlanCopy.left(0, 0),
        'You left this Plan: 0 stages guided, 0 stages set aside.',
      );
      expect(
        PlanCopy.left(1, 1),
        'You left this Plan: 1 stage guided, 1 stage set aside.',
      );
      expect(
        PlanCopy.earlierReviewHeading(12345),
        'What you told THIRTY · cycle 12345',
      );
    });

    test('answers: every label, phrase and pair', () {
      expect(
        [
          for (final a in [...PastUsefulness.values, null]) PlanCopy.answer(a),
        ],
        ['Very useful', 'Somewhat useful', 'Not useful', 'No answer'],
      );
      expect(
        [for (final a in PastUsefulness.values) PlanCopy.youSaid(a)],
        [
          'You said very useful',
          'You said somewhat useful',
          'You said not useful',
        ],
      );
      expect(
        PlanCopy.bothTimes('Fresh air', PastUsefulness.somewhatUseful),
        'Fresh air · Somewhat useful both times.',
      );
      expect(
        PlanCopy.lastTimeThisTime(
          'Fresh air',
          PastUsefulness.veryUseful,
          PastUsefulness.notUseful,
        ),
        'Fresh air · Very useful last time, not useful this time.',
      );
    });
  });

  group('accessibility', () {
    testWidgets('the Plans page reads the wordmark as THIRTY and each Plan '
        'card as one whole label, non-breaking spaces only on screen', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      SharedPreferences.setMockInitialValues({firstNamePromptSeenKey: true});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          nowProvider.overrideWithValue(DateTime(2026, 10, 14, 9)),
          eventClockProvider.overrideWithValue(() => DateTime(2026, 10, 14, 9)),
          premiumEntitlementProvider.overrideWithValue(false),
          safetyPendingAllowedProvider.overrideWithValue(false),
          entitlementStatusProvider.overrideWith(
            () => _SettledEntitlement(EntitlementStatus.inactive),
          ),
        ],
      );
      addTearDown(container.dispose);
      tester.view.physicalSize = const Size(412, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ThirtyApp(),
        ),
      );
      await tester.pumpAndSettle();
      appRouter.go('/plans');
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('THIRTY'), findsWidgets);
      for (final label in [
        'Getting going. More Energy. From a stretch at home to time outside, '
            'in five Circles. Stages: Loosen up, On your feet, Two together, '
            'Fresh air, Your mix.',
        'Making room. Clearer Head. Paper, then a space, then one thing. Five '
            'Circles. Stages: Out of your head, Room around you, Down to '
            'one, Less coming in, Your way.',
        'Slowing down. Gentler Pace. Hands, body, quiet, then a slower '
            'place. Five Circles. Stages: Slow hands, Ease the body, Something '
            'quiet, Somewhere slower, Your pace.',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
        expect(label, isNot(contains(' ')));
      }
      expect(
        find.text(
          'Loosen up · On your feet · '
          'Two together · Fresh air · Your mix',
        ),
        findsOneWidget,
      );
      semantics.dispose();
      appRouter.go('/');
      await tester.pumpAndSettle();
    });
  });
}
