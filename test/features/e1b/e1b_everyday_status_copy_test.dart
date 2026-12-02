import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:thirty/core/premium/premium_access.dart';
import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/theme/app_theme.dart';
import 'package:thirty/core/utils/date_key.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/circle_history_deletion.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/presentation/circle_history_page.dart';
import 'package:thirty/features/personal_circle/application/kept_circles_provider.dart';
import 'package:thirty/features/personal_circle/domain/circle_elements.dart';
import 'package:thirty/features/personal_circle/domain/kept_circle.dart';
import 'package:thirty/features/personal_circle/presentation/use_today_control.dart';

/// E1-B (founder-authorized everyday copy correction, 2026-12-02):
/// - C-12: History's empty state says what really fills it: a Circle is
///   recorded as soon as the day has one, before any Start, whether THIRTY
///   suggested it or the user chose a kept Circle with "Use it today" (the
///   C-12 correction: kept Circles survive Delete Circle history);
/// - C-04 and its closed-state companion: the kept-Circle page's status
///   lines no longer assume the Circle on show is today's. During the
///   six-hour carry-over after midnight it is the day before's, so neither
///   "today" nor "tomorrow" is claimed.
///
/// Through the production providers on the real [SharedPreferences], with
/// a clock the test moves: a resume is the day re-read ([nowProvider]
/// invalidated, as the app does), a restart is a new process on what was
/// stored. Wording only: no state, eligibility or day rule is changed here.

const _started =
    'You’ve already started a Circle. You can’t switch to this one right now.';
const _closed =
    'You’ve already closed a Circle. This one isn’t available right now.';
const _historyEmpty =
    'Nothing recorded yet. Once you have a Circle, you’ll see it here.';

/// The wording E1-B replaced, and the History line the C-12 correction
/// replaced: never shown again.
const _replaced = [
  'You’ve already started a Circle today. You can use this one tomorrow.',
  'Your Circle for today is closed. You can use it tomorrow.',
  'Nothing recorded yet. Your Circle history will appear here once you\'ve '
      'had a few days with THIRTY.',
  'Nothing recorded yet. Your first Circle will appear here when THIRTY '
      'suggests it.',
];

const _todayHost = 'TODAY (host)';
const _keptA = 'kept-a';
const _keptB = 'kept-b';

final _day1 = DateTime(2026, 12, 1);
final _day2 = DateTime(2026, 12, 2);
String get _id1 => dateKey(_day1);
String get _id2 => dateKey(_day2);
DateTime _at(DateTime day, int h, int m) =>
    DateTime(day.year, day.month, day.day, h, m);

KeptCircle _kept(String id, String name) => KeptCircle(
  id: id,
  name: name,
  need: Intention.clearerHead,
  plan: CirclePlan.fromWire(const [
    'getItOut:6',
    'chooseOne:1',
    'clearCorner:8',
  ])!,
  createdAt: DateTime(2026, 11, 1, 9),
  fromCircleId: '2026-11-01',
);

/// One user, one device: two kept Circles, Free (what the user owns is
/// theirs to use), a clock the test moves.
class _Rig {
  _Rig(this.tester, this.now);

  final WidgetTester tester;
  DateTime now;
  late ProviderContainer c;
  late GoRouter router;

  RecommendationNotifier get n => c.read(recommendationProvider.notifier);
  RecommendationState get state => c.read(recommendationProvider);

  static Future<_Rig> open(WidgetTester tester, DateTime at) async {
    SharedPreferences.setMockInitialValues({
      keptCirclesKey: jsonEncode(
        keptCirclesRecord([_kept(_keptA, 'Morning'), _kept(_keptB, 'Evening')]),
      ),
    });
    final rig = _Rig(tester, at);
    await rig.boot();
    return rig;
  }

  /// A new process on what was stored, at [now].
  Future<void> boot({String keptId = _keptA}) async {
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(const SizedBox.shrink());
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        nowProvider.overrideWith((ref) => now),
        eventClockProvider.overrideWithValue(() => now),
        premiumEntitlementProvider.overrideWithValue(false),
        safetyPendingAllowedProvider.overrideWithValue(false),
      ],
    );
    addTearDown(c.dispose);
    router = GoRouter(
      initialLocation: '/kept/$keptId',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text(_todayHost)),
        ),
        GoRoute(
          path: '/kept/:id',
          builder: (_, s) => Scaffold(
            body: Center(
              child: UseTodayControl(keptCircleId: s.pathParameters['id']!),
            ),
          ),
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
    await settle();
  }

  /// The app brought back at [to]: the day is read again.
  Future<void> resume(DateTime to) async {
    now = to;
    c.invalidate(nowProvider);
    await settle();
  }

  /// Only the clock moves: nothing tells the app (no resume, no touch).
  Future<void> tick(DateTime to) async {
    now = to;
    await settle();
  }

  Future<void> page(String keptId) async {
    router.go('/kept/$keptId');
    await tester.pumpAndSettle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
    }
  }

  Future<void> chooseAt(DateTime t) async {
    now = t;
    n.chooseIntention(Intention.moreEnergy);
    await settle();
  }

  Future<void> startAt(DateTime t) async {
    now = t;
    n.start();
    await settle();
  }

  Future<void> closeAt(DateTime t) async {
    now = t;
    n.close();
    await settle();
  }

  /// The kept Circle's page shows [note], or (null) the "Use it today"
  /// button and no note. Replaced wording never shows.
  void expectShows(String? note) {
    for (final old in _replaced) {
      expect(find.text(old), findsNothing, reason: 'replaced wording');
    }
    if (note == null) {
      expect(find.text(UseTodayCopy.action), findsOneWidget);
      expect(find.text(_started), findsNothing);
      expect(find.text(_closed), findsNothing);
    } else {
      expect(find.text(note), findsOneWidget);
      expect(find.text(UseTodayCopy.action), findsNothing);
    }
  }

  /// "Use it today" for [keptId] is refused and nothing changes.
  void expectHeld(String keptId) {
    final before = state;
    expect(
      n.useOwnedToday(keptCircleId: keptId),
      UseTodayResult.alreadyStarted,
    );
    expect(state.recommendation, same(before.recommendation));
    expect(state.status, before.status);
  }
}

void main() {
  test('the approved wording, exactly; no claim about today or tomorrow', () {
    expect(UseTodayCopy.started, _started);
    expect(UseTodayCopy.closed, _closed);
    for (final line in [UseTodayCopy.started, UseTodayCopy.closed]) {
      expect(line.toLowerCase(), isNot(contains('today')));
      expect(line.toLowerCase(), isNot(contains('tomorrow')));
      expect(line, isNot(contains("'")), reason: 'typographic apostrophes');
    }
    // Unchanged around them.
    expect(UseTodayCopy.action, 'Use it today');
    expect(UseTodayCopy.isToday, 'It’s your Circle for today.');
    expect(UseTodayCopy.unavailable, 'It can’t be used today.');
  });

  group('C-04 — the kept Circle page\'s status lines', () {
    testWidgets('a kept Circle is available before today\'s Circle starts: '
        'before any choice, and over a choice not started', (tester) async {
      final r = await _Rig.open(tester, _at(_day2, 9, 0));
      r.expectShows(null);
      await r.chooseAt(_at(_day2, 9, 1));
      expect(r.state.status, RecommendationStatus.notStarted);
      r.expectShows(null);
      await tester.tap(find.text(UseTodayCopy.action));
      await r.settle();
      await tester.pumpAndSettle();
      expect(find.text(_todayHost), findsOneWidget);
      expect(r.state.recommendation!.composed!.keptCircleId, _keptA);
      expect(r.state.recommendation!.circleId, _id2);
      await r.page(_keptA);
      r.expectShows(UseTodayCopy.isToday);
      // Another kept Circle can still replace a choice not started.
      await r.page(_keptB);
      r.expectShows(null);
    });

    testWidgets('today\'s Circle started: the started line, through the day '
        'and after a restart; "Use it today" is refused', (tester) async {
      final r = await _Rig.open(tester, _at(_day2, 9, 0));
      await r.chooseAt(_at(_day2, 9, 0));
      await r.startAt(_at(_day2, 9, 1));
      expect(r.state.status, RecommendationStatus.started);
      expect(r.state.recommendation!.circleId, _id2);
      r.expectShows(_started);
      r.expectHeld(_keptA);
      await r.resume(_at(_day2, 21, 0));
      r.expectShows(_started);
      r.now = _at(_day2, 21, 5);
      await r.boot();
      expect(r.state.status, RecommendationStatus.started);
      r.expectShows(_started);
      r.expectHeld(_keptA);
    });

    testWidgets('today\'s Circle closed: the closed line all day, reflection '
        'open or answered; one Circle a day', (tester) async {
      final r = await _Rig.open(tester, _at(_day2, 9, 0));
      await r.chooseAt(_at(_day2, 9, 0));
      await r.startAt(_at(_day2, 9, 1));
      await r.closeAt(_at(_day2, 9, 20));
      expect(r.state.status, RecommendationStatus.closed);
      expect(r.state.recommendation!.circleId, _id2);
      r.expectShows(_closed);
      r.expectHeld(_keptA);
      r.n.reportAttempt(CircleAttemptResponse.yes);
      r.n.reportUsefulness(CircleUsefulnessResponse.veryUseful);
      await r.settle();
      expect(r.state.reflectionDone, isTrue);
      r.expectShows(_closed);
      await r.resume(_at(_day2, 23, 59));
      r.expectShows(_closed);
      r.expectHeld(_keptB);
      // One Circle a day: a new choice changes nothing; the next opens
      // tomorrow (the existing rule, unchanged).
      final held = r.state.recommendation;
      r.n.chooseIntention(Intention.gentlerPace);
      await r.settle();
      expect(r.state.recommendation, same(held));
      expect(r.state.nextCircleIsTomorrowAt(r.now), isTrue);
      r.now = _at(_day2, 23, 59);
      await r.boot();
      r.expectShows(_closed);
    });

    for (final restart in [false, true]) {
      final how = restart ? 'restarted' : 'resumed';
      testWidgets('yesterday\'s Circle still running after midnight '
          '($how): the started line, true of yesterday\'s Circle too', (
        tester,
      ) async {
        final r = await _Rig.open(tester, _at(_day1, 23, 30));
        await r.chooseAt(_at(_day1, 23, 30));
        await r.startAt(_at(_day1, 23, 40));
        if (restart) {
          r.now = _at(_day2, 0, 30);
          await r.boot();
        } else {
          await r.resume(_at(_day2, 0, 30));
        }
        expect(r.state.status, RecommendationStatus.started);
        expect(r.state.recommendation!.circleId, _id1, reason: 'carried');
        r.expectShows(_started);
        r.expectHeld(_keptA);
        // Its day stays held: no new choice while it runs.
        r.n.chooseIntention(Intention.gentlerPace);
        await r.settle();
        expect(r.state.recommendation!.circleId, _id1);
      });

      testWidgets('yesterday\'s Circle closed after midnight, reflection '
          'pending ($how): the closed line', (tester) async {
        final r = await _Rig.open(tester, _at(_day1, 23, 30));
        await r.chooseAt(_at(_day1, 23, 30));
        await r.startAt(_at(_day1, 23, 40));
        await r.closeAt(_at(_day2, 0, 5));
        expect(r.state.status, RecommendationStatus.closed);
        expect(r.state.recommendation!.circleId, _id1);
        r.expectShows(_closed);
        if (restart) {
          r.now = _at(_day2, 0, 40);
          await r.boot();
        } else {
          await r.resume(_at(_day2, 0, 40));
        }
        expect(r.state.status, RecommendationStatus.closed);
        expect(r.state.recommendation!.circleId, _id1, reason: 'carried');
        expect(r.state.reflectionDone, isFalse);
        r.expectShows(_closed);
        r.expectHeld(_keptA);
      });
    }

    for (final (label, answer) in [
      ('answered "Not today"', CircleAttemptResponse.notToday),
      ('answered in full', CircleAttemptResponse.yes),
    ]) {
      testWidgets('yesterday\'s Circle finished after midnight, reflection '
          '$label: the new day opens by itself; the kept Circle is '
          'available, and once started holds the day', (tester) async {
        final r = await _Rig.open(tester, _at(_day1, 23, 30));
        await r.chooseAt(_at(_day1, 23, 30));
        await r.startAt(_at(_day1, 23, 40));
        await r.resume(_at(_day2, 0, 2));
        r.expectShows(_started);
        await r.closeAt(_at(_day2, 0, 5));
        r.expectShows(_closed);
        r.n.reportAttempt(answer);
        if (answer == CircleAttemptResponse.yes) {
          await r.settle();
          r.expectShows(_closed);
          r.n.reportUsefulness(CircleUsefulnessResponse.somewhatUseful);
        }
        await r.settle();
        // No resume, no touch: the new day is open.
        expect(r.state.recommendation, isNull);
        expect(r.state.status, RecommendationStatus.notStarted);
        r.expectShows(null);
        expect(r.n.useOwnedToday(keptCircleId: _keptA), UseTodayResult.used);
        await r.settle();
        expect(r.state.recommendation!.circleId, _id2);
        await r.startAt(_at(_day2, 0, 10));
        r.expectShows(UseTodayCopy.isToday);
        await r.page(_keptB);
        r.expectShows(_started);
        r.expectHeld(_keptB);
        // Yesterday's record stays under its own day.
        final y = r.c
            .read(circleJournalRepositoryProvider)
            .readAll()
            .where((e) => e.circleId == _id1)
            .single;
        expect(y.closedAt, isNotNull);
        expect(y.attemptResponse, answer);
      });
    }

    testWidgets('yesterday\'s Circle closed before midnight, still on show '
        'past it: the closed line until the day is read again, then the '
        'kept Circle is available', (tester) async {
      final r = await _Rig.open(tester, _at(_day1, 23, 0));
      await r.chooseAt(_at(_day1, 23, 0));
      await r.startAt(_at(_day1, 23, 10));
      await r.closeAt(_at(_day1, 23, 50));
      r.expectShows(_closed);
      expect(r.state.nextCircleIsTomorrowAt(r.now), isTrue);
      await r.tick(_at(_day2, 0, 10));
      expect(r.state.recommendation!.circleId, _id1);
      r.expectShows(_closed);
      // Past its own day the next Circle may already begin (unchanged).
      expect(r.state.nextCircleIsTomorrowAt(r.now), isFalse);
      await r.resume(_at(_day2, 0, 11));
      expect(r.state.recommendation, isNull);
      r.expectShows(null);
      expect(r.n.useOwnedToday(keptCircleId: _keptA), UseTodayResult.used);
      await r.settle();
      expect(r.state.recommendation!.circleId, _id2);
    });

    testWidgets('past the six-hour carry-over, yesterday\'s unfinished Circle '
        'no longer holds the day: no status line; History keeps it as '
        'started', (tester) async {
      final r = await _Rig.open(tester, _at(_day1, 23, 30));
      await r.chooseAt(_at(_day1, 23, 30));
      await r.startAt(_at(_day1, 23, 40));
      r.now = _at(
        _day1,
        23,
        40,
      ).add(midnightCarryOverLimit + const Duration(minutes: 1));
      await r.boot();
      expect(r.state.recommendation, isNull);
      r.expectShows(null);
      final y = r.c
          .read(circleJournalRepositoryProvider)
          .readAll()
          .where((e) => e.circleId == _id1)
          .single;
      expect(y.startedAt, _at(_day1, 23, 40));
      expect(y.closedAt, isNull);
    });
  });

  group('C-12 — History\'s empty state', () {
    Future<ProviderContainer> history(
      WidgetTester tester, {
      bool kept = false,
    }) async {
      SharedPreferences.setMockInitialValues({
        if (kept)
          keptCirclesKey: jsonEncode(
            keptCirclesRecord([_kept(_keptA, 'Mine')]),
          ),
      });
      final prefs = await SharedPreferences.getInstance();
      final at = _at(_day2, 9, 0);
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          nowProvider.overrideWith((ref) => at),
          eventClockProvider.overrideWithValue(() => at),
          premiumEntitlementProvider.overrideWithValue(false),
          safetyPendingAllowedProvider.overrideWithValue(false),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const CircleHistoryPage(),
          ),
        ),
      );
      await tester.pump();
      return c;
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump();
      }
    }

    testWidgets('nothing suggested yet: the approved line, never the old '
        'one', (tester) async {
      await history(tester);
      expect(find.text(_historyEmpty), findsOneWidget);
      for (final old in _replaced) {
        expect(find.text(old), findsNothing);
      }
    });

    testWidgets('THIRTY suggests the first Circle: it appears in History at '
        'once, offered and not started, before any Start', (tester) async {
      final c = await history(tester);
      expect(find.text(_historyEmpty), findsOneWidget);
      c
          .read(recommendationProvider.notifier)
          .chooseIntention(Intention.moreEnergy);
      await settle(tester);
      final rec = c.read(recommendationProvider);
      expect(rec.status, RecommendationStatus.notStarted);
      final entry = c.read(circleJournalRepositoryProvider).readAll().single;
      expect(entry.circleId, _id2);
      expect(entry.startedAt, isNull);
      expect(find.text(_historyEmpty), findsNothing);
      expect(find.text('Offered at 09:00. Not started.'), findsOneWidget);
    });

    List<CircleJournalEntry> journal(ProviderContainer c) =>
        c.read(circleJournalRepositoryProvider).readAll();

    testWidgets('a kept Circle chosen with "Use it today", nothing suggested '
        'before: it appears in History at once; the empty line goes', (
      tester,
    ) async {
      final c = await history(tester, kept: true);
      expect(find.text(_historyEmpty), findsOneWidget);
      expect(
        c
            .read(recommendationProvider.notifier)
            .useOwnedToday(keptCircleId: _keptA),
        UseTodayResult.used,
      );
      await settle(tester);
      final entry = journal(c).single;
      expect(entry.circleId, _id2);
      expect(entry.session!.keptCircleId, _keptA);
      expect(entry.startedAt, isNull);
      expect(find.text(_historyEmpty), findsNothing);
      expect(find.text('Offered at 09:00. Not started.'), findsOneWidget);
    });

    for (final viaKept in [true, false]) {
      final chosen = viaKept
          ? 'a kept Circle chosen with "Use it today"'
          : 'a Circle THIRTY suggests';
      testWidgets('Delete Circle history, then $chosen: the empty line after '
          'the delete (kept Circles stay), then the new Circle in History', (
        tester,
      ) async {
        final c = await history(tester, kept: true);
        final n = c.read(recommendationProvider.notifier);
        n.chooseIntention(Intention.moreEnergy);
        await settle(tester);
        expect(journal(c), hasLength(1));
        expect(find.text(_historyEmpty), findsNothing);

        final deleting = c.read(circleHistoryDeletionProvider).delete();
        await settle(tester);
        await deleting;
        await settle(tester);
        expect(journal(c), isEmpty);
        expect(c.read(recommendationProvider).recommendation, isNull);
        expect(c.read(keptCirclesProvider).keptById(_keptA), isNotNull);
        expect(find.text(_historyEmpty), findsOneWidget);
        for (final old in _replaced) {
          expect(find.text(old), findsNothing);
        }

        if (viaKept) {
          expect(n.useOwnedToday(keptCircleId: _keptA), UseTodayResult.used);
        } else {
          n.chooseIntention(Intention.gentlerPace);
        }
        await settle(tester);
        final entry = journal(c).single;
        expect(entry.circleId, _id2);
        expect(entry.session?.keptCircleId, viaKept ? _keptA : isNull);
        expect(find.text(_historyEmpty), findsNothing);
        expect(find.text('Offered at 09:00. Not started.'), findsOneWidget);
      });
    }
  });
}
