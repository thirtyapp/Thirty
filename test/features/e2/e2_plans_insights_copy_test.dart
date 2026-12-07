import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/l10n/thirty_locales.dart';
import 'package:thirty/core/theme/app_theme.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/domain/recommendation_engine.dart';
import 'package:thirty/features/insights/domain/insight.dart';
import 'package:thirty/features/insights/domain/insight_copy.dart';
import 'package:thirty/features/insights/domain/insight_engine.dart';
import 'package:thirty/features/insights/presentation/widgets/insight_card.dart';
import 'package:thirty/features/personal_circle/domain/circle_elements.dart';
import 'package:thirty/features/plans/domain/circle_plan.dart';
import 'package:thirty/features/plans/domain/plan_copy.dart';
import 'package:thirty/l10n/gen/app_localizations.dart';

import '../../l10n/support/p3_1_disclaimer_keys.dart';

/// E2 (founder-approved frozen Plans and Insights copy, 2026-12-03;
/// ADR-024 "Amendment 2026-12-03 — E2 Plans and Insights copy"): exactly
/// ten English lines change, and nothing else.
///
/// - The eight Plans catalogue messages read exactly as approved, through
///   the catalogue file, the generated English and `PlanCopy`.
/// - The two Insight "Nothing to change" lines read exactly as approved;
///   `$plan` is filled in with the Plan's name and never shown literally.
/// - Insight snapshots shown before E2 keep the words they were shown with.
/// - Everything else in the catalogue and in `insight_copy.dart` is
///   byte-for-byte the baseline `391400c9` (fingerprints recorded from it).
///   The only later catalogue change, P3-1's three appended messages, is
///   checked and taken off exactly before the catalogue is compared.
/// - Which line, application or Plan state is chosen is unchanged.

/// The eight approved Plans messages: key → (before, now).
const _plans = <String, (String, String)>{
  'planMakingRoomPurpose': (
    'A few Circles that make a little room — on paper, around you and in '
        'what comes in — and end with a mix of what suited you.',
    'A few Circles that make a little room: on paper, around you and in '
        'what you let in. They end with a mix of what suited you.',
  ),
  'planSlowingDownPurpose': (
    'A few unhurried Circles — something in your hands, an easy stretch, '
        'something quiet, a slower place — that end with a mix of what '
        'suited you.',
    'A few unhurried Circles: something in your hands, an easy stretch, '
        'something quiet and a slower place. They end with a mix of what '
        'suited you.',
  ),
  'planMakingRoomCard': (
    'Paper, then a space, then one thing — in five Circles.',
    'Paper, then a space, then one thing. Five Circles.',
  ),
  'planSlowingDownCard': (
    'Hands, body, quiet, then a slower place — in five Circles.',
    'Hands, body, quiet, then a slower place. Five Circles.',
  ),
  'planWaitingFitLine': (
    'Today’s Circle couldn’t follow this stage honestly, so it waits.',
    'Today’s Circle couldn’t follow this stage. The stage will wait.',
  ),
  'planAllSetAsideLine': (
    'Every stage of this Plan uses parts you’ve left out, asked THIRTY not '
        'to suggest, or that are resting for now.',
    'Every stage of this Plan uses parts you’ve left out, parts you’ve '
        'asked THIRTY not to suggest, or parts that are resting for now.',
  ),
  'plansPageIntro': (
    'A Plan gives your next few Circles for one need a direction. On days '
        'you choose something else, it waits.',
    'A Plan guides a few Circles around one need. It waits on days you '
        'choose something else.',
  ),
  'planKeepNote': (
    'Kept Circles stay yours, with or without Premium. You’ll find it in '
        'Yours, under You.',
    'Kept Circles stay yours, with or without Premium. You’ll find this one '
        'in Yours, under You.',
  ),
};

/// The four translator descriptions whose sentence count the new wording
/// made untrue (the only metadata E2 touches): before → now.
const _descriptions = <(String, String)>[
  (
    'making_room), under its name. One sentence. Plans count',
    'making_room), under its name. Two sentences. Plans count',
  ),
  (
    'slowing_down), under its name. One sentence. Plans count',
    'slowing_down), under its name. Two sentences. Plans count',
  ),
  (
    '(Plan id making_room), under its name; also part of the card\'s '
        'spoken label. One short sentence.',
    '(Plan id making_room), under its name; also part of the card\'s '
        'spoken label. One short line.',
  ),
  (
    '(Plan id slowing_down), under its name; also part of the card\'s '
        'spoken label. One short sentence.',
    '(Plan id slowing_down), under its name; also part of the card\'s '
        'spoken label. One short line.',
  ),
];

const _oldUseful =
    'Nothing to change — THIRTY already gives parts you’ve rated useful '
    'more weight.';
const _newUseful =
    'Nothing to change. THIRTY already gives more weight to parts you’ve '
    'rated useful.';
String _oldYourPlan(String plan) =>
    'Nothing to change — $plan is already your Plan.';

/// FNV-1a 64 of [s]'s UTF-8 bytes, with line endings as LF (a checkout may
/// hold CRLF).
String _fnv64(String s) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(s.replaceAll('\r\n', '\n'))) {
    h ^= b;
    h *= 0x100000001b3;
  }
  // Unsigned 64-bit hex, as two 32-bit halves (a Dart int is signed).
  String half(int v) => v.toRadixString(16).padLeft(8, '0');
  return half((h >>> 32) & 0xffffffff) + half(h & 0xffffffff);
}

/// Fingerprints of the baseline `391400c9` files (LF), recorded from the
/// commit objects.
const _baselineArb = 'a4f3ea4f9ce33feb';
const _baselineInsightCopy = '7b9694ee3c95b748';

/// P3-1 (2026-12-06, the About wellbeing disclaimer) appended three
/// messages, with their metadata, after the catalogue's last message. They
/// are not E2's: [arbText] without exactly them, once they are checked to be
/// those three messages and nothing else.
String _withoutP31(String arbText) {
  final text = arbText.replaceAll('\r\n', '\n');
  final at = text.indexOf(',\n  "${p31DisclaimerKeys.first}": ');
  expect(at, isNonNegative, reason: 'P3-1 appended its messages last');
  final block = text.substring(at + 1, text.lastIndexOf('}'));
  final added = jsonDecode('{$block}') as Map<String, Object?>;
  expect(added.keys, [
    for (final key in p31DisclaimerKeys) ...[key, '@$key'],
  ]);
  for (final key in p31DisclaimerKeys) {
    expect(added[key], p31DisclaimerEnglish[key], reason: key);
  }
  return '${text.substring(0, at)}\n}\n';
}

String _replaceOnce(String text, String from, String to) {
  expect(from.allMatches(text), hasLength(1), reason: from);
  return text.replaceFirst(from, to);
}

void main() {
  group('the eight Plans messages', () {
    final arbText = File('lib/l10n/arb/app_en.arb').readAsStringSync();
    final arb = jsonDecode(arbText) as Map<String, Object?>;

    test('the catalogue holds exactly the approved English', () {
      for (final MapEntry(:key, value: (_, now)) in _plans.entries) {
        expect(arb[key], now, reason: key);
      }
    });

    test('the generated English and PlanCopy read the same words', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final generated = {
        'planMakingRoomPurpose': en.planMakingRoomPurpose,
        'planSlowingDownPurpose': en.planSlowingDownPurpose,
        'planMakingRoomCard': en.planMakingRoomCard,
        'planSlowingDownCard': en.planSlowingDownCard,
        'planWaitingFitLine': en.planWaitingFitLine,
        'planAllSetAsideLine': en.planAllSetAsideLine,
        'plansPageIntro': en.plansPageIntro,
        'planKeepNote': en.planKeepNote,
      };
      final planCopy = {
        'planMakingRoomPurpose': PlanCopy.purpose['making_room'],
        'planSlowingDownPurpose': PlanCopy.purpose['slowing_down'],
        'planMakingRoomCard': PlanCopy.card['making_room'],
        'planSlowingDownCard': PlanCopy.card['slowing_down'],
        'planWaitingFitLine': PlanCopy.waitingFit,
        'planAllSetAsideLine': PlanCopy.allSetAside,
        'plansPageIntro': PlanCopy.intro,
        'planKeepNote': PlanCopy.keepNote,
      };
      for (final MapEntry(:key, value: (_, now)) in _plans.entries) {
        expect(generated[key], now, reason: key);
        expect(planCopy[key], now, reason: key);
      }
      // English on every device language (G-5C) — the same words.
      for (final locale in const [
        Locale('fr', 'BE'),
        Locale('nl', 'BE'),
        Locale('de', 'DE'),
        Locale('ja', 'JP'),
      ]) {
        final words = lookupAppLocalizations(resolveThirtyLocale([locale]));
        expect(words.planMakingRoomCard, en.planMakingRoomCard);
        expect(words.plansPageIntro, en.plansPageIntro);
      }
    });

    test('every other catalogue byte is the baseline 391400c9', () {
      var restored = _withoutP31(arbText);
      for (final MapEntry(:key, value: (before, now)) in _plans.entries) {
        restored = _replaceOnce(
          restored,
          '"$key": ${jsonEncode(now)},',
          '"$key": ${jsonEncode(before)},',
        );
      }
      for (final (before, now) in _descriptions) {
        restored = _replaceOnce(restored, now, before);
      }
      expect(_fnv64(restored), _baselineArb);
    });

    test('the new lines keep the Plans copy rules: no em dash, no outcome, '
        'streak or completion words', () {
      final forbidden = RegExp(
        r'\b(because|improv\w*|streaks?|scores?|done|completed?|progress|'
        r'calmer|healthier)\b',
        caseSensitive: false,
      );
      for (final MapEntry(:key, value: (_, now)) in _plans.entries) {
        expect(now, isNot(contains('—')), reason: key);
        expect(forbidden.hasMatch(now), isFalse, reason: key);
        expect(now, isNot(contains("'")), reason: '$key: typographic ’');
      }
    });
  });

  group('the two Insight lines', () {
    test('I4: exactly as approved', () {
      expect(InsightCopy.usefulAlreadyWeighted, _newUseful);
    });

    test('I6: \$plan is the Plan\'s name, for every launch Plan', () {
      for (final plan in launchCirclePlans) {
        final line = InsightCopy.alreadyYourPlan(plan.name);
        expect(line, 'Nothing to change. ${plan.name} is already your Plan.');
        expect(line, isNot(contains(r'$')));
        expect(line, isNot(contains('plan is')));
      }
      expect(
        InsightCopy.alreadyYourPlan('Making room'),
        'Nothing to change. Making room is already your Plan.',
      );
    });

    test('every other byte of insight_copy.dart is the baseline 391400c9', () {
      var restored = File(
        'lib/features/insights/domain/insight_copy.dart',
      ).readAsStringSync().replaceAll('\r\n', '\n');
      restored = _replaceOnce(
        restored,
        "      'Nothing to change. THIRTY already gives more weight to parts "
            "you’ve '\n      'rated useful.';",
        "      'Nothing to change — THIRTY already gives parts you’ve rated "
            "useful '\n      'more weight.';",
      );
      restored = _replaceOnce(
        restored,
        r"      'Nothing to change. $plan is already your Plan.';",
        r"      'Nothing to change — $plan is already your Plan.';",
      );
      expect(_fnv64(restored), _baselineInsightCopy);
    });
  });

  group('the engine fills the lines in, and chooses as before', () {
    final today = DateTime(2026, 10, 30, 9);
    var serial = 0;
    InsightCircle at(
      int n,
      Intention need, {
      List<CirclePart> parts = const [],
      PastUsefulness? answer,
    }) => InsightCircle(
      circleId: '${dayOf(today, n)}#${serial++}',
      localDate: dayOf(today, n),
      need: need,
      parts: parts,
      skipped: const {},
      kept: false,
      answer: answer,
    );
    InsightInputs inputs(
      List<InsightCircle> circles, {
      CirclePlansState plans = CirclePlansState.empty,
      Set<String> kept = const {},
      int keptCount = 0,
    }) => InsightInputs(
      today: today,
      circles: circles,
      plans: plans,
      leftOut: const {},
      keptFromCircles: kept,
      keptCount: keptCount,
    );
    List<InsightCircle> window(int from, Intention top, int topCount, int of) {
      final rest = [
        for (final n in Intention.values)
          if (n != top) n,
      ];
      return [
        for (var k = 0; k < of; k++)
          at(from + (k * 27 ~/ (of - 1)), k < topCount ? top : rest[k % 2]),
      ];
    }

    test('I6: the recent need\'s Plan already active → "Nothing to change. '
        '<Plan> is already your Plan.", for each Plan; otherwise the Plan '
        'itself', () {
      for (final plan in launchCirclePlans) {
        final earlier = Intention.values.firstWhere((n) => n != plan.need);
        final circles = [
          ...window(1, plan.need, 11, 18),
          ...window(57, earlier, 9, 16),
        ];
        final active = CirclePlansState.empty.start(
          plan.id,
          today: '2026-10-01',
        )!;
        final c = whatsChanged(inputs(circles, plans: active))!;
        final line = (c.application as NothingToChange).text;
        expect(line, 'Nothing to change. ${plan.name} is already your Plan.');
        expect(line, isNot(contains(r'$')));
        // Without the Plan, the same evidence still points to it.
        final open = whatsChanged(inputs(circles))!;
        expect((open.application as PlanDirection).planId, plan.id);
        expect(open.subject, c.subject);
        expect(open.evidence, c.evidence);
        expect(open.text, c.text);
      }
    });

    test('I4: already kept, or eight kept → the new line; otherwise Keep', () {
      final writing = [
        for (final e in [
          ElementId.closeWhatsOpen,
          ElementId.getItOut,
          ElementId.chooseOne,
          ElementId.firstStep,
        ])
          CirclePart(e, elementOf(e).minutes),
      ];
      final reading = [
        for (final e in [ElementId.phoneFaceDown, ElementId.readPages])
          CirclePart(e, elementOf(e).minutes),
      ];
      final circles = [
        for (final (k, n) in [2, 8, 14, 15].indexed)
          at(
            n,
            Intention.clearerHead,
            parts: writing,
            answer: k.isEven
                ? PastUsefulness.veryUseful
                : PastUsefulness.somewhatUseful,
          ),
        for (var k = 0; k < 3; k++)
          at(
            30 + k * 5,
            Intention.clearerHead,
            parts: reading,
            answer: k.isEven ? null : PastUsefulness.notUseful,
          ),
      ];
      final keep = usefulInCommon(inputs(circles))!;
      expect(keep.application, isA<KeepCircleFromHistory>());
      final kept = usefulInCommon(
        inputs(circles, kept: {circles[0].circleId}),
      )!;
      final full = usefulInCommon(inputs(circles, keptCount: 8))!;
      for (final c in [kept, full]) {
        expect((c.application as NothingToChange).text, _newUseful);
        expect(c.subject, keep.subject);
        expect(c.evidence, keep.evidence);
        expect(c.text, keep.text);
      }
    });

    test('new snapshots keep wording version 1 (ADR-024 E2 amendment)', () {
      expect(insightWordingVersion, 1);
    });
  });

  group('Insights shown before E2 keep their words', () {
    Map<String, Object?> stored(String id, String family, String line) => {
      'id': id,
      'family': family,
      'generatedOn': '2026-11-20',
      'wordingVersion': 1,
      'text': 'From 1 to 28 July you chose Gentler Pace most (9 of 16).',
      'facts': {'planId': 'getting_going'},
      'evidence': ['2026-11-01', '2026-11-02'],
      'subject': '$family:$id',
      'application': {'kind': 'nothingToChange', 'text': line},
      'notNowOn': '2026-11-21',
    };

    final records = [
      stored('a', 'insight.useful_in_common', _oldUseful),
      stored('b', 'insight.whats_changed', _oldYourPlan('Getting going')),
    ];
    final raw = jsonEncode({'schemaVersion': 1, 'snapshots': records});

    test('read back exactly as stored, and written back byte for byte', () {
      final state = InsightsState.fromJson(jsonDecode(raw))!;
      expect(state.snapshots, hasLength(2));
      expect(
        (state.snapshots[0].application as NothingToChange).text,
        _oldUseful,
      );
      expect(
        (state.snapshots[1].application as NothingToChange).text,
        _oldYourPlan('Getting going'),
      );
      expect(state.snapshots.map((s) => s.wordingVersion), [1, 1]);
      expect(jsonEncode(state.toJson()), raw);
    });

    test('a status change rewrites only the status, never the words', () {
      final state = InsightsState.fromJson(jsonDecode(raw))!;
      final applied = state.snapshots[1].copyWith(appliedOn: '2026-11-22');
      final json = applied.toJson();
      expect(json['application'], {
        'kind': 'nothingToChange',
        'text': _oldYourPlan('Getting going'),
      });
      expect(json['appliedOn'], '2026-11-22');
    });

    test('the words never decide which evidence an Insight rests on', () {
      final state = InsightsState.fromJson(jsonDecode(raw))!;
      final old = state.snapshots[0];
      final now = InsightSnapshot(
        id: old.id,
        family: old.family,
        generatedOn: old.generatedOn,
        wordingVersion: old.wordingVersion,
        text: old.text,
        facts: old.facts,
        evidence: old.evidence,
        subject: old.subject,
        application: const NothingToChange(_newUseful),
      );
      expect(now.evidenceFingerprint, old.evidenceFingerprint);
    });

    testWidgets('the card shows the stored words, not today\'s', (
      tester,
    ) async {
      final state = InsightsState.fromJson(jsonDecode(raw))!;
      for (final (snapshot, shown, notShown) in [
        (state.snapshots[0], _oldUseful, _newUseful),
        (
          state.snapshots[1],
          _oldYourPlan('Getting going'),
          InsightCopy.alreadyYourPlan('Getting going'),
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: InsightCard(snapshot: snapshot),
              ),
            ),
          ),
        );
        expect(find.text(shown), findsOneWidget);
        expect(find.text(notShown), findsNothing);
      }
    });

    testWidgets('a new snapshot shows the new words, with the Plan\'s name', (
      tester,
    ) async {
      final line = InsightCopy.alreadyYourPlan('Slowing down');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: InsightCard(
                snapshot: InsightSnapshot(
                  id: 'n',
                  family: InsightFamily.whatsChanged,
                  generatedOn: '2026-12-03',
                  wordingVersion: insightWordingVersion,
                  text: 'In the last four weeks it’s been Gentler Pace.',
                  facts: const {},
                  evidence: const [],
                  subject: 'insight.whats_changed:n',
                  application: NothingToChange(line),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Nothing to change. Slowing down is already your Plan.'),
        findsOneWidget,
      );
      expect(find.textContaining(r'$plan'), findsNothing);
      expect(find.textContaining('—'), findsNothing);
    });
  });
}
