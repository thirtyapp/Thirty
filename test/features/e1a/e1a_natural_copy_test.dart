import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:thirty/core/providers/clock_provider.dart';
import 'package:thirty/core/providers/shared_preferences_provider.dart';
import 'package:thirty/core/theme/app_theme.dart';
import 'package:thirty/features/home/application/activity_catalog.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/application/suggestion_preferences.dart';
import 'package:thirty/features/home/domain/recommendation_engine.dart';
import 'package:thirty/features/home/presentation/memory_page.dart';
import 'package:thirty/features/home/presentation/widgets/activity_guide_sheet.dart';
import 'package:thirty/features/home/presentation/widgets/circle_journal_entry_card.dart';
import 'package:thirty/features/home/presentation/widgets/daily_intention_prompt.dart';
import 'package:thirty/features/personal_circle/domain/circle_elements.dart';
import 'package:thirty/features/personal_circle/presentation/kept_circle_page.dart';

/// E1-A (founder-authorized English copy batch, 2026-12-01): the approved
/// wording, rendered with real values — names quoted and listed the
/// natural way, the replaced-activity line, the "nothing fits" sentence
/// for every time choice, and the minute unit.

final _now = DateTime(2026, 11, 20, 18);

Map<String, Object?> _entry(String date, Intention need, ActivityId activity) =>
    CircleJournalEntry(
      schemaVersion: circleJournalSchemaVersion,
      circleId: date,
      localDate: date,
      direction: need,
      activityId: activity,
      catalogVersion: catalogVersion,
      shownAt: DateTime.parse('${date}T08:00:00'),
      startedAt: DateTime.parse('${date}T08:01:00'),
      closedAt: DateTime.parse('${date}T08:20:00'),
      attemptResponse: CircleAttemptResponse.yes,
      usefulnessResponse: CircleUsefulnessResponse.veryUseful,
      timeWindow: 'about20',
      offeredMinutes: 15,
    ).toJson();

Future<(Widget, ProviderContainer)> _memoryApp() async {
  SharedPreferences.setMockInitialValues({
    circleJournalKey: jsonEncode({
      'schemaVersion': circleJournalSchemaVersion,
      'entries': [
        _entry('2026-11-11', Intention.clearerHead, ActivityId.writeItDown),
        _entry('2026-11-20', Intention.clearerHead, ActivityId.quietReading),
      ],
    }),
  });
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      nowProvider.overrideWithValue(_now),
      eventClockProvider.overrideWithValue(() => _now),
      safetyPendingAllowedProvider.overrideWithValue(false),
    ],
  );
  return (
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.light, home: const MemoryPage()),
    ),
    container,
  );
}

CircleJournalEntry _replaced(String? reason) => CircleJournalEntry(
  schemaVersion: circleJournalSchemaVersion,
  circleId: '2026-11-20',
  localDate: '2026-11-20',
  direction: Intention.moreEnergy,
  activityId: ActivityId.moveToMusic,
  catalogVersion: catalogVersion,
  shownAt: DateTime.parse('2026-11-20T08:00:00'),
  replacedFrom: ActivityId.thirtyMinuteWalk,
  replacementReason: reason,
);

void main() {
  group('E1-A C-08: names inside sentences', () {
    test('one, two and three names read as a natural English list', () {
      expect(quotedNames(['Look around']), '“Look around”');
      expect(
        quotedNames(['Look around', 'Sit outside']),
        '“Look around” and “Sit outside”',
      );
      expect(
        quotedNames(['Look around', 'Sit outside', 'A brisk walk']),
        '“Look around”, “Sit outside” and “A brisk walk”',
      );
    });

    test('the kept-Circle note quotes every part, never "and … and"', () {
      expect(
        KeptCircleCopy.notOffered(['Choose one thing', 'Note one thing']),
        'THIRTY no longer offers “Choose one thing” and “Note one thing”, so '
        'this Circle can’t run. It stays yours to read, rename or remove.',
      );
      final three = KeptCircleCopy.notOffered(['A', 'B', 'C']);
      expect(three, startsWith('THIRTY no longer offers “A”, “B” and “C”,'));
      expect(' and '.allMatches(three).length, 1);
    });

    test('no live name already carries quotation marks to double up', () {
      for (final activity in activityCatalog.values) {
        expect(activity.title, isNot(matches(RegExp('[“”"]'))));
      }
      for (final element in elementLibrary.values) {
        expect(element.name, isNot(matches(RegExp('[“”"]'))));
      }
    });

    testWidgets('Memory: Don’t suggest and Suggest again quote the activity '
        'and keep it unchanged in storage', (tester) async {
      final (app, c) = await _memoryApp();
      addTearDown(c.dispose);
      await tester.pumpWidget(app);

      await tester.tap(find.text('Write it down'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Don’t suggest it for Clearer Head'));
      await tester.pumpAndSettle();
      expect(
        find.text('THIRTY won’t suggest “Write it down” for Clearer Head.'),
        findsOneWidget,
      );
      expect(
        c
            .read(suggestionPreferencesProvider)
            .isNotSuggested(ActivityId.writeItDown, Intention.clearerHead),
        isTrue,
      );
      // Let the first message leave before the next one is shown.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Write it down'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suggest again'));
      await tester.pumpAndSettle();
      expect(
        find.text('THIRTY may suggest “Write it down” for Clearer Head again.'),
        findsOneWidget,
      );
      expect(c.read(suggestionPreferencesProvider).isEmpty, isTrue);
    });
  });

  group('E1-A C-07: the replaced-activity line in History', () {
    test('the title is quoted and the reason is a quiet aside', () {
      expect(
        CircleJournalEntryCard.replacementLine(_replaced('cantGoOutside')),
        'Instead of “A brisk walk” (you couldn’t go outside)',
      );
      expect(
        CircleJournalEntryCard.replacementLine(_replaced('tooMuch')),
        'Instead of “A brisk walk” (it was too much that day)',
      );
      expect(
        CircleJournalEntryCard.replacementLine(_replaced('notFeeling')),
        'Instead of “A brisk walk” (you weren’t feeling it)',
      );
      expect(
        CircleJournalEntryCard.replacementLine(_replaced(null)),
        'Instead of “A brisk walk”',
      );
    });
  });

  group('E1-A C-09: nothing fits', () {
    test('a whole, natural sentence for every time choice', () {
      expect(
        NothingFitsNote.message(Intention.moreEnergy, TimeWindow.about10),
        'Nothing fits More Energy in about 10 minutes with your current '
        'activity preferences.',
      );
      expect(
        NothingFitsNote.message(Intention.clearerHead, TimeWindow.about20),
        'Nothing fits Clearer Head in about 20 minutes with your current '
        'activity preferences.',
      );
      expect(
        NothingFitsNote.message(Intention.gentlerPace, TimeWindow.upTo30),
        'Nothing fits Gentler Pace in up to 30 minutes with your current '
        'activity preferences.',
      );
    });
  });

  group('E1-A C-10: the how-to length line', () {
    test('the shorter length carries its unit, singular when it is one', () {
      expect(minutesLabel(1), '1 minute');
      expect(minutesLabel(15), '15 minutes');
    });

    testWidgets(
      'A brisk walk reads "About 25 minutes · 15 minutes works too"',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: ActivityGuideSheet(
                activityId: ActivityId.thirtyMinuteWalk,
                intention: Intention.moreEnergy,
              ),
            ),
          ),
        );
        expect(
          find.text('About 25 minutes · 15 minutes works too'),
          findsOneWidget,
        );
      },
    );
  });
}
