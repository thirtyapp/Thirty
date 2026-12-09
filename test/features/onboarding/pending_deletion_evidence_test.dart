import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The platform store is the test's disk; it ships with shared_preferences.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:thirty/core/providers/theme_mode_provider.dart';
import 'package:thirty/core/storage/legacy_telemetry_retirement.dart';
import 'package:thirty/features/home/application/circle_history_deletion.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/phase_d_retirement.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/application/suggestion_preferences.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/home/presentation/home_page.dart';
import 'package:thirty/features/insights/application/insights_provider.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/onboarding/application/onboarding_provider.dart';
import 'package:thirty/features/onboarding/application/persisted_key_registry.dart';
import 'package:thirty/features/onboarding/presentation/welcome_page.dart';
import 'package:thirty/features/personal_circle/application/kept_circles_provider.dart';
import 'package:thirty/features/plans/application/circle_plans_provider.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';
import 'package:thirty/features/settings/presentation/first_name_question_page.dart';
import 'package:thirty/main.dart' as app;

import '../../support/r8_fault_disk.dart';
import 'support/onboarding_harness.dart';

/// G01-02 (independent acceptance, 2026-11-29): a Delete Circle history
/// left pending, finished by the real bootstrap ([app.bootstrapLocalStore])
/// before the Welcome is decided, removes the records — and its own
/// marker — that showed this device was used before. The user who asked
/// for the deletion must never be shown the first-use Welcome for it.

const _pending = <String, Object>{historyDeletionPendingKey: true};

/// A class A or B key of [persistedKeyRegistry].
bool _isEvidence(String key) => switch (persistedKeyRegistry[key]) {
  PersistedKeyClass.userRecord || PersistedKeyClass.priorUse => true,
  _ => false,
};

final _evidenceKeys = [
  for (final key in persistedKeyRegistry.keys)
    if (_isEvidence(key)) key,
];

/// Class A and B keys the deletion removes whatever they hold: every one
/// but the survivors, V1's records (left to their own retirement) and the
/// suggestion preferences (removed only when nothing but Insight
/// provenance is left in them, so counted as removable).
final _deletedKeys = [
  for (final key in _evidenceKeys)
    if (!evidenceSurvivingHistoryDeletionKeys.contains(key) &&
        !retiredV1PremiumKeys.contains(key) &&
        key != suggestionPreferencesKey)
      key,
];

Future<SharedPreferences> _over(FaultDisk disk) {
  SharedPreferencesStorePlatform.instance = disk;
  SharedPreferences.resetStatic();
  return SharedPreferences.getInstance();
}

/// The start-up migrations alone, in `main.dart`'s order, without
/// onboarding: the deletion exactly as it runs without G-01.
Future<FaultDisk> _migrationsOnly(Map<String, Object> values) async {
  final disk = FaultDisk(values);
  final prefs = await _over(disk);
  await retireV1Premium(prefs);
  await retirePhaseDPremium(prefs);
  await retireLegacyTelemetryHousekeeping(prefs);
  try {
    await completeInterruptedHistoryDeletion(prefs);
  } catch (_) {}
  return disk;
}

Future<(bool, FaultDisk)> _bootstrap(Map<String, Object> values) async {
  final disk = FaultDisk(values);
  return (await app.bootstrapLocalStore(await _over(disk)), disk);
}

Future<Map<String, Object>> _without(FaultDisk disk, String key) async =>
    {...await persisted(disk)}..remove(key);

/// The record-creating writes on [disk]: every `set` of a class A or B key.
List<String> _recordSets(FaultDisk disk) => [
  for (final w in disk.attempts)
    if (w.startsWith('set ') && _isEvidence(w.substring('set '.length))) w,
];

/// Checks a start whose deletion left nothing behind: recognised, the
/// deletion exactly as without G-01, the Welcome's flag first, and the
/// next start still recognising the user.
Future<void> _expectRecognisedAcrossDeletion(Map<String, Object> values) async {
  final (welcome, disk) = await _bootstrap(values);
  final reference = await _migrationsOnly(values);
  expect(welcome, isFalse);
  final after = await persisted(disk);
  expect(after.containsKey(historyDeletionPendingKey), isFalse);
  expect(after[onboardingWelcomeSeenKey], isTrue);
  // 13. Every byte the deletion keeps is kept; nothing it removes is back.
  expect(
    await _without(disk, onboardingWelcomeSeenKey),
    await persisted(reference),
  );
  // 14. Onboarding's one write is its own flag, before the deletion; every
  // other write is the migrations' own, in their order.
  expect(disk.attempts, [
    'set $onboardingWelcomeSeenKey',
    ...reference.attempts,
  ]);
  expect(_recordSets(disk), _recordSets(reference));
  // 3. The next start: still no Welcome, and nothing written.
  final (again, next) = await _bootstrap(after);
  expect(again, isFalse);
  expect(next.attempts, isEmpty);
}

void main() {
  late SharedPreferencesStorePlatform before;
  setUp(() => before = SharedPreferencesStorePlatform.instance);
  tearDown(() {
    SharedPreferencesStorePlatform.instance = before;
    SharedPreferences.resetStatic();
  });

  group('the deletion itself, as G-01 reads it', () {
    test('the survivors are exactly what an interrupted deletion never '
        'removes; every other class A or B key it removes', () async {
      expect(evidenceSurvivingHistoryDeletionKeys.every(_isEvidence), isTrue);
      final values = <String, Object>{
        for (final key in _evidenceKeys) key: 7,
        historyDeletionPendingKey: true,
      };
      final disk = FaultDisk(values);
      await completeInterruptedHistoryDeletion(await _over(disk));
      final after = await persisted(disk);
      for (final key in evidenceSurvivingHistoryDeletionKeys) {
        expect(after.containsKey(key), isTrue, reason: key);
      }
      for (final key in _deletedKeys) {
        expect(after.containsKey(key), isFalse, reason: key);
      }
      // Removable only by content, never inspected here.
      expect(after[suggestionPreferencesKey], 7);
    });

    test('a deletion is recorded only by THIRTY\'s own true — G-01 reads '
        'the marker as the deletion\'s resolver does', () async {
      final deletion = File(
        'lib/features/home/application/circle_history_deletion.dart',
      ).readAsStringSync();
      expect(
        deletion,
        contains('prefs.get(historyDeletionPendingKey) == true;'),
      );
      for (final marker in <Object>[true, false, 'true', 1, 'x', 0.5]) {
        final runs = (await _migrationsOnly({
          historyDeletionPendingKey: marker,
          circleJournalKey: '[]',
          v1PremiumRetiredKey: true,
          phaseDPremiumRetiredKey: true,
        })).attempts.isNotEmpty;
        final disk = FaultDisk({historyDeletionPendingKey: marker});
        final recorded = await keepEvidenceAcrossPendingDeletion(
          await _over(disk),
        );
        expect(recorded, runs, reason: '$marker');
        expect(recorded, marker == true, reason: '$marker');
      }
    });

    test('negative control: without G01-02, the store the deletion leaves '
        'opens on the Welcome', () async {
      final reference = await _migrationsOnly(_pending);
      final prefs = await _over(FaultDisk(await persisted(reference)));
      expect(welcomeNeeded(prefs), isTrue);
    });
  });

  group('1–3, 5. a pending deletion whose completion leaves no evidence', () {
    test('1. the marker (true) as the sole evidence', () async {
      await _expectRecognisedAcrossDeletion(_pending);
    });

    for (final key in _deletedKeys) {
      if (key == historyDeletionPendingKey) continue;
      for (final (shape, stored) in <(String, Object)>[
        ('a record', '[]'),
        ('corrupt text', '{not json'),
        ('the wrong type', 7),
      ]) {
        test('5. $key ($shape), removed by the deletion', () async {
          await _expectRecognisedAcrossDeletion({..._pending, key: stored});
        });
      }
    }

    test('5. the journal, its preserved copy, Insights and today\'s Circle '
        'together', () async {
      await _expectRecognisedAcrossDeletion({
        ..._pending,
        circleJournalKey: '[{"id":"c1"}]',
        circleJournalPreservedKey: '["x"]',
        insightsKey: '{}',
        insightsUnreadableKey: '{}',
        circlePlansUnreadableKey: '{}',
        recommendationDayKey: '2026-11-28',
        recommendationStatusKey: 'closed',
        recommendationSessionKey: '{}',
      });
    });

    test('suggestion preferences alone beside the marker: removable only by '
        'content, which is never read — counted as removable, so the flag '
        'is recorded and the preferences are left exactly as the deletion '
        'leaves them', () async {
      final values = {..._pending, suggestionPreferencesKey: '{not json'};
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      expect(
        await _without(disk, onboardingWelcomeSeenKey),
        await persisted(reference),
      );
      expect((await persisted(disk))[suggestionPreferencesKey], '{not json');
    });
  });

  group('2–3. through the real app (cold starts)', () {
    setUpAll(loadRealFonts);

    testWidgets('the first launch after recovery: no Welcome; the second: '
        'still none; after the name question, Today', (tester) async {
      final first = await launch(
        tester,
        values: {..._pending, circleJournalKey: '[]'},
      );
      expect(first.welcomeNeeded, isFalse);
      expect(find.byType(WelcomePage), findsNothing);
      // As before G-01: a name question never answered is still asked.
      expect(find.byType(FirstNameQuestionPage), findsOneWidget);
      final stored = await persisted(first.disk);
      expect(stored.containsKey(historyDeletionPendingKey), isFalse);
      expect(stored.containsKey(circleJournalKey), isFalse);

      final second = await launch(tester, values: stored);
      expect(second.welcomeNeeded, isFalse);
      expect(find.byType(WelcomePage), findsNothing);
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('a clean install still opens on the Welcome', (tester) async {
      final run = await launch(tester);
      expect(run.welcomeNeeded, isTrue);
      expect(find.byType(WelcomePage), findsOneWidget);
    });
  });

  group('4. other evidence that survives the deletion', () {
    for (final key in evidenceSurvivingHistoryDeletionKeys) {
      // I-1: the retired usage-data choice is itself retired at start-up;
      // its own case follows this loop.
      if (retiredLegacyTelemetryKeys.contains(key)) continue;
      test('$key beside a pending deletion: recognised, no onboarding '
          'write, $key as the deletion leaves it', () async {
        final values = {..._pending, key: 7, circleJournalKey: '[]'};
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isFalse, reason: key);
        expect(disk.attempts, reference.attempts);
        expect(await persisted(disk), await persisted(reference));
        expect((await persisted(disk)).containsKey(key), isTrue);
      });
    }

    test('I-1: the retired usage-data choice beside a pending deletion: '
        'recognised; the choice is retired and the Welcome recorded once, '
        'and everything else is as the migrations leave it', () async {
      final values = {
        ..._pending,
        legacyTelemetryConsentKey: 7,
        circleJournalKey: '[]',
      };
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      expect(
        disk.attempts.where((w) => w == 'set $onboardingWelcomeSeenKey'),
        hasLength(1),
      );
      final after = await persisted(disk);
      expect(after.containsKey(legacyTelemetryConsentKey), isFalse);
      expect(after[onboardingWelcomeSeenKey], isTrue);
      // I1-W1: the choice is not a migration; it goes last, once the
      // Welcome is confirmed.
      expect(
        {...after}..remove(onboardingWelcomeSeenKey),
        {...await persisted(reference)}..remove(legacyTelemetryConsentKey),
      );
      expect(
        disk.attempts.indexOf('set $onboardingWelcomeSeenKey'),
        lessThan(disk.attempts.indexOf('remove $legacyTelemetryConsentKey')),
      );
    });

    test('13. a full store: everything the deletion is not authorised to '
        'remove is byte-identical; class C and unknown keys too', () async {
      final values = <String, Object>{
        ..._pending,
        circleJournalKey: '[{"id":"c1"}]',
        recommendationDayKey: '2026-11-28',
        firstNamePromptSeenKey: true,
        firstNameKey: 'Sam',
        keptCirclesKey: '{not json',
        circlePlansKey: '{not json',
        themeModeKey: 'dark',
        legacyTelemetryIdentifierKey: 'tester-1',
        'some_future_sdk_key': 3,
        v1PremiumRetiredKey: true,
        phaseDPremiumRetiredKey: true,
      };
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      expect(disk.attempts, reference.attempts);
      final after = await persisted(disk);
      expect(after, await persisted(reference));
      for (final key in [
        firstNamePromptSeenKey,
        firstNameKey,
        keptCirclesKey,
        themeModeKey,
        'some_future_sdk_key',
      ]) {
        expect(after[key], values[key], reason: key);
      }
      // I-1: the retired telemetry identifier is removed by the bootstrap's
      // own retirement, never read.
      expect(after.containsKey(legacyTelemetryIdentifierKey), isFalse);
      expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
    });

    test('the Welcome already passed: nothing more is written', () async {
      final values = {..._pending, onboardingWelcomeSeenKey: true};
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      expect(disk.attempts, reference.attempts);
    });
  });

  group('6–8. interrupted, failed and refused', () {
    test('6. stopped after each write in turn: every next start recognises '
        'the user and finishes the deletion exactly as without G-01', () async {
      final values = {
        ..._pending,
        circleJournalKey: '[]',
        insightsKey: '{}',
        recommendationDayKey: '2026-11-28',
      };
      final reference = await _migrationsOnly(values);
      final full = FaultDisk(values);
      await app.bootstrapLocalStore(await _over(full));
      for (var stop = 1; stop <= full.log.length; stop++) {
        final disk = FaultDisk(values)..stopAfter = stop;
        app.bootstrapLocalStore(await _over(disk)).ignore();
        await pumpEventQueue();
        final left = await persisted(disk);
        expect(left[onboardingWelcomeSeenKey], isTrue, reason: '$stop');

        final (welcome, next) = await _bootstrap(left);
        expect(welcome, isFalse, reason: '$stop');
        expect(
          await _without(next, onboardingWelcomeSeenKey),
          await persisted(reference),
          reason: '$stop',
        );
      }
    });

    test(
      '7. a deletion that fails stays pending: recognised, the journal '
      'still on disk, the intent still recorded, finished next start',
      () async {
        final values = {..._pending, circleJournalKey: '[{"id":"c1"}]'};
        final disk = FaultDisk(values)
          ..fail(circleJournalKey, DiskFault.returnsFalse);
        final welcome = await app.bootstrapLocalStore(await _over(disk));
        expect(welcome, isFalse);
        final left = await persisted(disk);
        expect(left[historyDeletionPendingKey], isTrue);
        expect(left[circleJournalKey], '[{"id":"c1"}]');
        expect(_recordSets(disk), isEmpty);

        final (again, next) = await _bootstrap(left);
        expect(again, isFalse);
        final after = await persisted(next);
        expect(after.containsKey(historyDeletionPendingKey), isFalse);
        expect(after.containsKey(circleJournalKey), isFalse);
      },
    );

    test('7. a failed deletion beside surviving evidence: no onboarding '
        'write at all', () async {
      final values = {
        ..._pending,
        circleJournalKey: '[]',
        firstNamePromptSeenKey: true,
      };
      final disk = FaultDisk(values)..fail(circleJournalKey, DiskFault.throws);
      expect(await app.bootstrapLocalStore(await _over(disk)), isFalse);
      expect(
        disk.attempts.where((w) => w.endsWith(onboardingWelcomeSeenKey)),
        isEmpty,
      );
      expect((await persisted(disk))[historyDeletionPendingKey], isTrue);
    });

    test(
      '8. the flag write refused: not claimed; this start still '
      'recognises the user; the deletion runs exactly as without G-01',
      () async {
        final disk = FaultDisk(_pending)
          ..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse);
        final reference = await _migrationsOnly(_pending);
        expect(await app.bootstrapLocalStore(await _over(disk)), isFalse);
        final after = await persisted(disk);
        expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
        expect(after, await persisted(reference));
        expect(disk.log, reference.log);
      },
    );

    test('8. refused once, then confirmed after the deletion: recorded, and '
        'the next start recognises the user', () async {
      final disk = FaultDisk(_pending)
        ..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse, times: 2);
      expect(await app.bootstrapLocalStore(await _over(disk)), isFalse);
      final after = await persisted(disk);
      expect(after[onboardingWelcomeSeenKey], isTrue);
      final (again, _) = await _bootstrap(after);
      expect(again, isFalse);
    });
  });

  group('9–12. markers, clean installs and other users', () {
    for (final marker in <Object>[false, 'true', 1, 'x']) {
      test('9. a deletion marker of $marker (${marker.runtimeType}): no '
          'deletion, nothing written, the marker and the journal untouched, '
          'and — present, as before — it counts', () async {
        final values = <String, Object>{
          historyDeletionPendingKey: marker,
          circleJournalKey: '[{"id":"c1"}]',
        };
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isFalse);
        expect(disk.attempts, reference.attempts);
        final after = await persisted(disk);
        expect(after[historyDeletionPendingKey], marker);
        expect(after[circleJournalKey], '[{"id":"c1"}]');
        expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
      });
    }

    test('10. clean installs: nothing, or only class C and unknown keys — '
        'the Welcome, and onboarding writes nothing', () async {
      for (final values in <Map<String, Object>>[
        const {},
        {
          for (final MapEntry(:key, :value) in persistedKeyRegistry.entries)
            if (value == PersistedKeyClass.internal) key: 'x',
          'sb-project-auth-token': '{}',
          'some_future_sdk_key': 3,
        },
      ]) {
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isTrue);
        expect(disk.attempts, reference.attempts);
      }
    });

    for (final key in _evidenceKeys) {
      if (key == historyDeletionPendingKey) continue;
      if (evidenceRetiredAtStartupKeys.contains(key)) continue;
      // I-1: the retired usage-data choice: its own case below.
      if (retiredLegacyTelemetryKeys.contains(key)) continue;
      test('11. $key alone, no deletion pending: recognised, nothing '
          'written by onboarding', () async {
        final values = {key: 7};
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isFalse, reason: key);
        expect(disk.attempts, reference.attempts);
        expect((await persisted(disk))[key], 7);
      });
    }

    test('11. I-1: the retired usage-data choice alone — still recognised, '
        'the flag recorded once, before the choice goes (I1-W1)', () async {
      final values = {legacyTelemetryConsentKey: 7};
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      expect(disk.attempts, [
        ...reference.attempts,
        'set $onboardingWelcomeSeenKey',
        'remove $legacyTelemetryConsentKey',
      ]);
      expect(
        (await persisted(disk)).containsKey(legacyTelemetryConsentKey),
        isFalse,
      );
    });

    for (final key in evidenceRetiredAtStartupKeys) {
      test('12. G01-01: $key alone, retirement due — still recognised, the '
          'flag recorded once, first', () async {
        final values = {key: 'v1'};
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isFalse);
        expect(disk.attempts, [
          'set $onboardingWelcomeSeenKey',
          ...reference.attempts,
        ]);
      });
    }

    test('12. a retired V1 record and a pending deletion together: '
        'recognised, the flag recorded once, before either removal', () async {
      await _expectRecognisedAcrossDeletion({
        ..._pending,
        'plans_state_v1': 'v1',
        recommendationPlanIdKey: 'plan',
      });
    });
  });

  test('presence and the resolver\'s reading only: the G01-02 step reads '
      'no record, writes only the Welcome\'s flag, and runs before every '
      'migration', () {
    final source = File(
      'lib/features/onboarding/application/onboarding_provider.dart',
    ).readAsStringSync();
    final step = source.substring(
      source.indexOf('Future<bool> keepEvidenceAcrossPendingDeletion('),
    );
    expect(RegExp(r'prefs\.get\(([^)]*)\)').allMatches(step).map((m) => m[1]), [
      'historyDeletionPendingKey',
    ]);
    expect(step, isNot(matches(RegExp(r'prefs\.(set|remove|reload|clear)'))));
    expect(
      RegExp(
        r'writeConfirmed\(([^)]*)\)',
      ).allMatches(step).map((m) => m[1]!.replaceAll(RegExp(r'\s'), '')),
      ['prefs,onboardingWelcomeSeenKey,true'],
    );
    final main = File('lib/main.dart').readAsStringSync();
    final bootstrap = main.substring(
      main.indexOf('Future<bool> bootstrapLocalStore('),
      main.indexOf('Future<void> main()'),
    );
    final observed = bootstrap.indexOf('keepEvidenceAcrossPendingDeletion(');
    expect(observed, greaterThan(0));
    for (final migration in [
      'retireV1Premium(',
      'retirePhaseDPremium(',
      'completeInterruptedHistoryDeletion(',
    ]) {
      expect(
        observed,
        lessThan(bootstrap.indexOf(migration)),
        reason: migration,
      );
    }
  });
}
