import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:thirty/core/premium/entitlement_gateway.dart';
import 'package:thirty/core/premium/entitlement_status.dart';
import 'package:thirty/core/premium/premium_access.dart';
import 'package:thirty/core/theme/design_tokens.dart';
import 'package:thirty/core/utils/date_key.dart';
import 'package:thirty/core/widgets/thirty_button.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/application/suggestion_preferences.dart';
import 'package:thirty/features/home/presentation/widgets/journal_data_controls.dart';
import 'package:thirty/features/insights/application/insights_provider.dart';
import 'package:thirty/features/personal_circle/application/guidance_voice.dart';
import 'package:thirty/features/personal_circle/application/kept_circles_provider.dart';
import 'package:thirty/features/personal_circle/domain/circle_elements.dart';
import 'package:thirty/features/personal_circle/domain/spoken_cues.dart';
import 'package:thirty/features/personal_circle/presentation/kept_circle_page.dart';
import 'package:thirty/features/plans/application/circle_plans_provider.dart';
import 'package:thirty/features/plans/domain/circle_plan.dart';
import 'package:thirty/features/premium/presentation/premium_offer_page.dart';
import 'package:thirty/features/settings/presentation/widgets/you_data_card.dart';
import 'package:thirty/features/settings/presentation/widgets/you_premium_card.dart';

import '../../support/r8_harness.dart';
import '../l1/l1_fixture.dart';

/// E3 (founder authorization 2026-12-03, CONDITIONAL GO): the final English
/// copy corrections C-32, C-33, C-34, C-36, C-37 and C-38, each applied only
/// after its factual check (`THIRTY_E3_FOUNDER_REVIEW_2026-12-03.md`).
///
/// - The words are exactly the founder's, and nothing else in the four
///   source files changed (an FNV-1a 64 fingerprint of each file, with the
///   approved edits reversed, equals the baseline `0223d450`).
/// - C-38 splits the two Premium buttons by what they do: "Get Premium"
///   starts the purchase, and only once the store has returned a price;
///   "See Premium" on You only opens the Premium page.
/// - C-34's words hold after a lapse: kept Circles and the Insights shown
///   stay; the voice goes; the paid buttons come back.
/// - C-36 and C-37: Delete Circle history keeps what it says it keeps, and
///   "Copy as text" copies Circles and the data related to them — the same
///   export as before, in every empty and unreadable case.
///
/// C-31, C-35 and C-30 are not part of E3 and are untouched.
void main() {
  group('the exact approved wording', () {
    test('C-32: the Premium promise', () {
      expect(PremiumOfferPage.promise, _promise);
    });

    test('C-33: the unvoiced guided point; the voiced one is unchanged', () {
      expect(PremiumOfferPage.points[1].$1, 'Guided for you');
      expect(PremiumOfferPage.points[1].$2, _guided);
      expect(PremiumOfferPage.voicedPoints[1], ('Guided for you', _voiced));
      // Beside its heading it reads "Guided for you: one part at a time, …".
      expect(
        '${PremiumOfferPage.points[1].$1}: ${PremiumOfferPage.points[1].$2}',
        'Guided for you: one part at a time, moving on when each part’s time '
            'is up, with nothing to plan or keep track of',
      );
    });

    test('C-34: the voiced lapse line; the unvoiced one is unchanged', () {
      expect(PremiumOfferPage.voicedLapseLine, _voicedLapse);
      expect(PremiumOfferPage.lapseLine, _lapse);
      expect(PremiumOfferPage.voicedLapseLine, startsWith(_lapse));
    });

    test('C-36: both Delete Circle history confirmations', () {
      expect(deleteConfirmBody, _deleteBody);
      expect(deleteConfirmBodyWithUnreadablePreferences, _deleteBodyUnreadable);
    });

    test('C-37: the removal of unreadable kept Circles', () {
      expect(KeptCircleCopy.removeUnreadableStoreBody, _removeStore);
    });

    test('no em dash, no "your data" in C-37, no promise of outcome or '
        'immediacy in C-32', () {
      for (final line in [
        _promise,
        _guided,
        _voicedLapse,
        _deleteBody,
        _deleteBodyUnreadable,
        _copied,
        _removeStore,
      ]) {
        expect(line, isNot(contains('—')), reason: line);
      }
      for (final line in [_copied, _removeStore]) {
        expect(line, isNot(contains('your data')), reason: line);
        expect(line, contains('your Circles and related data'));
      }
      final promise = _promise.toLowerCase();
      for (final claim in [
        'immediate',
        'right away',
        'instant',
        'guarantee',
        'will improve',
        'better',
        'always',
        'every day',
      ]) {
        expect(promise, isNot(contains(claim)), reason: claim);
      }
      expect(_promise, endsWith('when there’s enough to go on.'));
    });
  });

  group('nothing else in the four source files changed', () {
    for (final MapEntry(key: path, value: baseline) in _baseline.entries) {
      test(path, () {
        var text = File(path).readAsStringSync();
        expect(text, isNot(contains('\r')));
        for (final (file, old, now) in _sourceEdits) {
          if (file != path) continue;
          expect(now.allMatches(text), hasLength(1), reason: now);
          text = text.replaceFirst(now, old);
        }
        expect(_fnv1a64(utf8.encode(text)), baseline);
      });
    }
  });

  group('C-38 A — "Get Premium" starts the purchase, only with a price', () {
    testWidgets('a store price: one enabled Get Premium, read as a button; '
        'a tap starts exactly one purchase', (tester) async {
      final g = _Gateway();
      await _offer(tester, g);
      final handle = tester.ensureSemantics();
      final button = find.widgetWithText(ThirtyButton, 'Get Premium');
      expect(button, findsOneWidget);
      expect(find.text('€3.99 / month'), findsOneWidget);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: 'Get Premium',
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(g.purchaseCalls, 1);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: 'Get Premium, in progress',
          isButton: true,
          isEnabled: false,
        ),
      );
      g.status = EntitlementStatus.active;
      g.purchase!.complete(PurchaseOutcome.purchased);
      await tester.pumpAndSettle();
      expect(find.text('You now have Premium.'), findsOneWidget);
      expect(find.text('Get Premium'), findsNothing);
      expect(g.purchaseCalls, 1);
      handle.dispose();
    });

    testWidgets('the price still loading: Get Premium is shown but cannot '
        'start a purchase', (tester) async {
      final g = _Gateway(offer: Completer<MonthlyOffer?>().future);
      await _offer(tester, g);
      expect(find.text('Checking the current price…'), findsOneWidget);
      final button = find.widgetWithText(ThirtyButton, 'Get Premium');
      expect(tester.widget<ThirtyButton>(button).onPressed, isNull);
      await tester.ensureVisible(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(g.purchaseCalls, 0);
    });

    testWidgets('no store price: no Get Premium, nothing to buy', (
      tester,
    ) async {
      final g = _Gateway(offer: Future.value());
      await _offer(tester, g);
      expect(find.text('Pricing isn’t available right now.'), findsOneWidget);
      expect(find.text('Get Premium'), findsNothing);
      expect(g.purchaseCalls, 0);
    });

    for (final status in [
      EntitlementStatus.initializing,
      EntitlementStatus.unavailable,
      EntitlementStatus.active,
    ]) {
      testWidgets('${status.name}: no Get Premium and no purchase', (
        tester,
      ) async {
        final g = _Gateway(status: status);
        await _offer(tester, g);
        expect(find.text('Get Premium'), findsNothing);
        expect(find.text('See Premium'), findsNothing);
        expect(find.text('Become Premium'), findsNothing);
        expect(g.purchaseCalls, 0);
      });
    }
  });

  group('C-38 B — "See Premium" on You only opens the Premium page', () {
    testWidgets('a free user: See Premium, read as a button, opens the '
        'Premium page and buys nothing', (tester) async {
      final g = _Gateway();
      await _you(tester, g);
      final handle = tester.ensureSemantics();
      final button = find.widgetWithText(ThirtyButton, 'See Premium');
      expect(button, findsOneWidget);
      expect(find.text('Become Premium'), findsNothing);
      expect(find.text('Get Premium'), findsNothing);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: 'See Premium',
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(PremiumOfferPage), findsOneWidget);
      expect(g.purchaseCalls, 0);
      // The purchase is the Premium page's own, separate button.
      expect(find.widgetWithText(ThirtyButton, 'Get Premium'), findsOneWidget);
      expect(find.text('See Premium'), findsNothing);
      handle.dispose();
    });

    for (final status in [
      EntitlementStatus.initializing,
      EntitlementStatus.unavailable,
      EntitlementStatus.active,
    ]) {
      testWidgets('${status.name}: no See Premium', (tester) async {
        final g = _Gateway(status: status);
        await _you(tester, g);
        expect(find.text('See Premium'), findsNothing);
        expect(find.text('Become Premium'), findsNothing);
      });
    }
  });

  group('C-34 — a normal lapse', () {
    for (final voiced in [false, true]) {
      testWidgets(
        '${voiced ? 'a build with the voice' : 'a build without '
                  'it'}: Premium ends, Get Premium returns, and the lapse line '
        'is the one for that build',
        (tester) async {
          final g = _Gateway(status: EntitlementStatus.active);
          await _offer(tester, g, voiced: voiced);
          expect(find.text('Premium is active'), findsOneWidget);
          expect(find.text('Get Premium'), findsNothing);
          g.updates.add(EntitlementStatus.inactive);
          await tester.pumpAndSettle();
          expect(find.text('Premium is active'), findsNothing);
          expect(
            find.widgetWithText(ThirtyButton, 'Get Premium'),
            findsOneWidget,
          );
          expect(find.text(voiced ? _voicedLapse : _lapse), findsOneWidget);
          expect(find.text(voiced ? _lapse : _voicedLapse), findsNothing);
          expect(
            find.textContaining(
              voiced ? _voiced : 'Guided for you: $_guided',
              findRichText: true,
            ),
            findsOneWidget,
          );
          expect(g.purchaseCalls, 0);
        },
      );
    }

    testWidgets('on You: Premium is active, then See Premium after the '
        'lapse', (tester) async {
      final g = _Gateway(status: EntitlementStatus.active);
      await _you(tester, g);
      expect(find.text('Premium is active'), findsOneWidget);
      expect(find.text('See Premium'), findsNothing);
      g.updates.add(EntitlementStatus.inactive);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ThirtyButton, 'See Premium'), findsOneWidget);
    });

    test(
      'what the line says stays: kept Circles run on screen without the '
      'voice, the Insight shown stays readable, a Plan keeps its place',
      () async {
        final h = R8Harness(_morning);
        await h.boot({circleJournalKey: _fiveClearerHeadCircles()});
        final voices = bundledGuidanceVoicesProvider.overrideWithValue(
          ThirtyVoice.values.toSet(),
        );
        final paid = h.open(overrides: [voices]);
        expect(paid.read(spokenGuidanceOfferedProvider), isTrue);
        final shown = paid
            .read(insightsProvider.notifier)
            .assess()
            .added
            .single;
        await R8Harness.settle();
        expect(
          paid.read(circlePlansProvider.notifier).start('making_room'),
          PlanActionResult.done,
        );
        final kept = await paid
            .read(keptCirclesProvider.notifier)
            .keepCircle(
              plan: CirclePlan.fromWire(const [
                'getItOut:6',
                'chooseOne:1',
                'clearCorner:8',
              ])!,
              need: Intention.clearerHead,
              circleId: '2026-10-29',
            );
        expect(kept, isNotNull);
        await R8Harness.settle();
        final cursor = paid
            .read(circlePlansProvider)
            .plans['making_room']!
            .current
            .cursor;

        h.clock.value = _morning.add(const Duration(days: 1));
        final lapsed = h.open(
          status: EntitlementStatus.inactive,
          overrides: [voices],
        );
        expect(lapsed.read(premiumEntitlementProvider), isFalse);
        expect(lapsed.read(spokenGuidanceOfferedProvider), isFalse);
        final snapshots = lapsed.read(insightsProvider).snapshots;
        expect(snapshots, hasLength(1));
        expect(snapshots.single.text, shown.text);
        final plans = lapsed.read(circlePlansProvider);
        expect(plans.lifecycleOf('making_room'), PlanLifecycle.active);
        expect(plans.plans['making_room']!.current.cursor, cursor);
        final keptNow = lapsed.read(keptCirclesProvider).kept.single;
        final today = lapsed.read(recommendationProvider.notifier);
        expect(
          today.useOwnedToday(keptCircleId: keptNow.id),
          UseTodayResult.used,
        );
        final composed = lapsed
            .read(recommendationProvider)
            .recommendation!
            .composed!;
        expect(composed.isKept, isTrue);
      },
    );
  });

  group('C-36 — Delete Circle history', () {
    late L1Fixture f;
    late R8Harness h;
    setUpAll(() async => f = await L1Fixture.seed());

    Future<void> open(WidgetTester tester, Map<String, Object> stored) async {
      h = R8Harness(L1Fixture.morning);
      await h.boot(stored);
      FakeClipboard().install(tester);
      await pumpL1(tester, h.open(), const JournalDataControls());
      await tester.tap(find.text('Delete all'));
      await tester.pumpAndSettle();
    }

    testWidgets('readable preferences: the approved words; History goes, '
        'kept Circles, each Plan’s place and the preferences stay', (
      tester,
    ) async {
      await open(tester, f.withPreferences(L1Fixture.readable));
      expect(find.text(_deleteBody), findsOneWidget);
      expect(find.text(_deleteBodyUnreadable), findsNothing);
      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      final s = await h.disk.stored();
      expect(s.containsKey(circleJournalKey), isFalse);
      expect(s.containsKey(keptCirclesKey), isTrue);
      expect(s.containsKey(circlePlansKey), isTrue);
      expect(s.containsKey(suggestionPreferencesKey), isTrue);
    });

    testWidgets('preferences THIRTY can’t read: the approved words with their '
        'one sentence more; the record is kept exactly', (tester) async {
      await open(tester, f.withPreferences(L1Fixture.newerSchema));
      expect(find.text(_deleteBodyUnreadable), findsOneWidget);
      expect(find.text(_deleteBody), findsNothing);
      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      final s = await h.disk.stored();
      expect(s.containsKey(circleJournalKey), isFalse);
      expect(
        sameStoredValue(
          s[suggestionPreferencesKey],
          f.variants[L1Fixture.newerSchema],
        ),
        isTrue,
      );
      expect(find.text(L1Words.deletedNoticeTitle), findsOneWidget);
    });

    testWidgets('Keep my history: nothing is deleted', (tester) async {
      await open(tester, f.withPreferences(L1Fixture.readable));
      await tester.tap(find.text('Keep my history'));
      await tester.pumpAndSettle();
      final s = await h.disk.stored();
      expect(s[circleJournalKey], f.store[circleJournalKey]);
    });
  });

  group('C-37 — Copy as text', () {
    late L1Fixture f;
    late R8Harness h;
    late FakeClipboard clipboard;
    setUpAll(() async => f = await L1Fixture.seed());

    Future<void> copy(
      WidgetTester tester,
      Map<String, Object> stored, {
      Widget controls = const YouDataCard(),
      bool fail = false,
    }) async {
      h = R8Harness(L1Fixture.morning);
      await h.boot(stored);
      clipboard = FakeClipboard()
        ..install(tester)
        ..fail = fail;
      await pumpL1(tester, h.open(), controls);
      await tester.tap(find.text('Copy as text'));
      await tester.pumpAndSettle();
    }

    for (final (where, controls) in <(String, Widget)>[
      ('You', const YouDataCard()),
      ('History', const JournalDataControls()),
    ]) {
      testWidgets('$where: Circles and the data related to them — and '
          'nothing else — then the approved words', (tester) async {
        await copy(
          tester,
          f.withPreferences(L1Fixture.readable),
          controls: controls,
        );
        expect(find.text(_copied), findsOneWidget);
        expect(clipboard.copied, hasLength(1));
        final out = clipboard.last;
        expect(
          _exportKeys.containsAll(out.keys),
          isTrue,
          reason: '${out.keys}',
        );
        expect(out['entries'], isNotEmpty);
        for (final key in [
          'suggestionPreferences',
          'keptCircles',
          'circlePlans',
          'insights',
        ]) {
          expect(out[key], isNotNull, reason: key);
        }
      });
    }

    testWidgets('only a preferences record THIRTY can’t read: no Circles yet, '
        'the record as stored, the same words', (tester) async {
      await copy(tester, {suggestionPreferencesKey: 42});
      expect(find.text(_copied), findsOneWidget);
      final out = clipboard.last;
      expect(out['entries'], isEmpty);
      expect(decodeStoredPreferences(out['suggestionPreferencesStored']), 42);
      expect(_exportKeys.containsAll(out.keys), isTrue);
    });

    testWidgets('only kept Circles THIRTY can’t open: copied as stored, the '
        'same words', (tester) async {
      const raw = '{"not": "a kept Circles record"';
      await copy(tester, {keptCirclesKey: raw});
      expect(find.text(_copied), findsOneWidget);
      final out = clipboard.last;
      expect(out['keptCirclesUnreadable'], [raw]);
      expect(_exportKeys.containsAll(out.keys), isTrue);
    });

    testWidgets('nothing stored: nothing to copy, nothing said', (
      tester,
    ) async {
      await copy(tester, {});
      expect(clipboard.copied, isEmpty);
      expect(find.text(_copied), findsNothing);
    });

    testWidgets('a copy the clipboard refuses is never announced as copied', (
      tester,
    ) async {
      await copy(tester, f.withPreferences(L1Fixture.readable), fail: true);
      expect(find.text(_copied), findsNothing);
      expect(find.text(L1Words.copyFailed), findsOneWidget);
    });
  });
}

/// Every top-level field `CircleJournalRepository.exportAsJson` can write:
/// the Circle journal and the records related to it — no entitlement,
/// consent, reminder or appearance setting.
const _exportKeys = {
  'schemaVersion',
  'entries',
  'entriesUnreadable',
  'journalStored',
  'journalPreserved',
  'suggestionPreferences',
  'suggestionPreferencesStored',
  'keptCircles',
  'keptCirclesUnreadable',
  'circlePlans',
  'insights',
};

const _promise =
    'One guided Circle for today, made for the time you have. Plans give '
    'your Circles a direction. Insights draw on your Circle history and '
    'answers when there’s enough to go on.';

const _guided =
    'one part at a time, moving on when each part’s time is up, with '
    'nothing to plan or keep track of';

const _voiced =
    'THIRTY’s own voice tells you when each part begins, so you needn’t '
    'keep watching the screen';

const _lapse =
    'You can cancel anytime in Google Play. Premium stays active until the '
    'end of your current billing period. After that, Today goes back to one '
    'good thing a day. A Plan keeps its place. The Insights you’ve seen stay '
    'readable, and your History and everything you kept stay yours.';

const _voicedLapse =
    'You can cancel anytime in Google Play. Premium stays active until the '
    'end of your current billing period. After that, Today goes back to one '
    'good thing a day. A Plan keeps its place. The Insights you’ve seen stay '
    'readable, and your History and everything you kept stay yours. Kept '
    'Circles still show their parts and timing on screen, without THIRTY’s '
    'voice.';

const _deleteBody =
    'This permanently deletes every recorded Circle on this device, and '
    'everything THIRTY has learned from them, Insights and Plan reviews '
    'included. Your kept Circles, each Plan’s place and your suggestion '
    'preferences are kept. You can change those yourself. It cannot be '
    'undone, and nothing is stored anywhere else to restore it from. If you '
    'shared usage data, what was already sent isn’t deleted.';

const _deleteBodyUnreadable =
    'This permanently deletes every recorded Circle on this device, and '
    'everything THIRTY has learned from them, Insights and Plan reviews '
    'included. Your kept Circles, each Plan’s place and your suggestion '
    'preferences are kept. You can change those yourself. Some saved '
    'suggestion preferences can’t be read, so THIRTY can’t check them for '
    'links to this history; they’ll be kept unchanged. It cannot be undone, '
    'and nothing is stored anywhere else to restore it from. If you shared '
    'usage data, what was already sent isn’t deleted.';

const _copied = 'Copied your Circles and related data as text.';

const _removeStore =
    'THIRTY can’t tell how many Circles are in this saved data. Removing it '
    'deletes all of them from this device. You can copy your Circles and '
    'related data as text first.';

/// FNV-1a 64 of the four files at `0223d450` (the E3 baseline).
const _baseline = {
  'lib/features/premium/presentation/premium_offer_page.dart':
      '43a3339b49d2de61',
  'lib/features/settings/presentation/widgets/you_premium_card.dart':
      'e562af8c87e8bdb0',
  'lib/features/home/presentation/widgets/journal_data_controls.dart':
      '80322a15a4980d2d',
  'lib/features/personal_circle/presentation/kept_circle_page.dart':
      '4aa730d07ee96c4b',
};

String _fnv1a64(List<int> bytes) {
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  for (final byte in bytes) {
    hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

/// The approved source edits, (file, baseline text, E3 text) — generated
/// from the script that applied them.
const _sourceEdits = <(String, String, String)>[
  (
    'lib/features/premium/presentation/premium_offer_page.dart',
    r'''  static const promise =
      'One guided Circle for today, made from the time you have — and, over '
      'the weeks, a direction for your Circles and what they show.';
''',
    r'''  static const promise =
      'One guided Circle for today, made for the time you have. Plans give '
      'your Circles a direction. Insights draw on your Circle history and '
      'answers when there’s enough to go on.';
''',
  ),
  (
    'lib/features/premium/presentation/premium_offer_page.dart',
    r'''      'one part at a time, moving on when each part’s time is up — nothing '
          'to plan or keep track of',
''',
    r'''      'one part at a time, moving on when each part’s time is up, with '
          'nothing to plan or keep track of',
''',
  ),
  (
    'lib/features/premium/presentation/premium_offer_page.dart',
    r'''      'yours — kept Circles with their parts and timing on screen, without '
      'THIRTY’s voice.';
''',
    r'''      'yours. Kept Circles still show their parts and timing on screen, '
      'without THIRTY’s voice.';
''',
  ),
  (
    'lib/features/premium/presentation/premium_offer_page.dart',
    r'''            label: 'Become Premium',
            size: ThirtyButtonSize.hero,
''',
    r'''            label: 'Get Premium',
            size: ThirtyButtonSize.hero,
''',
  ),
  (
    'lib/features/settings/presentation/widgets/you_premium_card.dart',
    r'''                  label: 'Become Premium',
                  onPressed: () => context.push('/premium'),
''',
    r'''                  label: 'See Premium',
                  onPressed: () => context.push('/premium'),
''',
  ),
  (
    'lib/features/settings/presentation/widgets/you_premium_card.dart',
    r'''/// | `inactive`     | live store price / month + "Become Premium"       |
''',
    r'''/// | `inactive`     | live store price / month + "See Premium"          |
''',
  ),
  (
    'lib/features/home/presentation/widgets/journal_data_controls.dart',
    r'''    'your suggestion preferences are kept — you can change those '
    'yourself. It cannot be undone, and nothing is '
''',
    r'''    'your suggestion preferences are kept. You can change those '
    'yourself. It cannot be undone, and nothing is '
''',
  ),
  (
    'lib/features/home/presentation/widgets/journal_data_controls.dart',
    r'''    'your suggestion preferences are kept — you can change those '
    'yourself. Some saved suggestion preferences can’t be read, so THIRTY '
''',
    r'''    'your suggestion preferences are kept. You can change those '
    'yourself. Some saved suggestion preferences can’t be read, so THIRTY '
''',
  ),
  (
    'lib/features/home/presentation/widgets/journal_data_controls.dart',
    r'''      const SnackBar(content: Text('Copied your Circle history as text.')),
''',
    r'''      const SnackBar(
        content: Text('Copied your Circles and related data as text.'),
      ),
''',
  ),
  (
    'lib/features/personal_circle/presentation/kept_circle_page.dart',
    r'''      'it deletes all of them from this device. You can copy your history '
      'as text first.';
''',
    r'''      'it deletes all of them from this device. You can copy your Circles '
      'and related data as text first.';
''',
  ),
];

final _morning = DateTime(2026, 10, 30, 9);

/// Clearer Head on five days across two weeks: enough for one Insight.
String _fiveClearerHeadCircles() => jsonEncode({
  'schemaVersion': circleJournalSchemaVersion,
  'entries': [
    for (final ago in [1, 5, 9, 13, 14])
      () {
        final date = _morning.subtract(Duration(days: ago));
        return CircleJournalEntry(
          schemaVersion: circleJournalSchemaVersion,
          circleId: dateKey(date),
          localDate: dateKey(date),
          direction: Intention.clearerHead,
          activityId: ActivityId.values.first,
          catalogVersion: catalogVersion,
          shownAt: date,
          startedAt: date,
          closedAt: date,
        ).toJson();
      }(),
  ],
});

/// A store that counts purchases and lets the test settle them.
class _Gateway implements EntitlementGateway {
  _Gateway({
    this.status = EntitlementStatus.inactive,
    Future<MonthlyOffer?>? offer,
  }) : offer =
           offer ?? Future.value(const MonthlyOffer(localizedPrice: '€3.99'));

  EntitlementStatus status;
  final Future<MonthlyOffer?> offer;
  final updates = StreamController<EntitlementStatus>.broadcast();
  Completer<PurchaseOutcome>? purchase;
  var purchaseCalls = 0;

  @override
  Stream<EntitlementStatus> get statusUpdates => updates.stream;

  @override
  Future<EntitlementStatus> initialize() async => status;

  @override
  Future<MonthlyOffer?> monthlyOffer() => offer;

  @override
  Future<PurchaseOutcome> purchaseMonthly() {
    purchaseCalls++;
    return (purchase = Completer<PurchaseOutcome>()).future;
  }

  @override
  Future<RestoreOutcome> restore() async => RestoreOutcome.notFound;

  @override
  Future<String?> managementUrl() async => null;
}

void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<ProviderContainer> _container(_Gateway g, {bool voiced = false}) async {
  final c = ProviderContainer(
    overrides: [
      entitlementGatewayProvider.overrideWithValue(g),
      if (voiced)
        bundledGuidanceVoicesProvider.overrideWithValue(
          ThirtyVoice.values.toSet(),
        ),
    ],
  );
  addTearDown(c.dispose);
  addTearDown(g.updates.close);
  await c.read(entitlementStatusProvider.notifier).initialize();
  return c;
}

Future<void> _offer(
  WidgetTester tester,
  _Gateway g, {
  bool voiced = false,
}) async {
  _tallView(tester);
  final c = await _container(g, voiced: voiced);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: AppTheme.light, home: const PremiumOfferPage()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _you(WidgetTester tester, _Gateway g) async {
  _tallView(tester);
  final c = await _container(g);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(
          body: SingleChildScrollView(child: YouPremiumCard()),
        ),
      ),
      GoRoute(
        path: '/premium',
        builder: (context, state) => const PremiumOfferPage(),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}
