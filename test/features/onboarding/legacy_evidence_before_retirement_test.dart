import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The platform store is the test's disk; it ships with shared_preferences.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:thirty/core/storage/legacy_telemetry_retirement.dart';
import 'package:thirty/features/home/application/circle_history_deletion.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/phase_d_retirement.dart';
import 'package:thirty/features/home/application/recommendation_provider.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/home/presentation/home_page.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/onboarding/application/onboarding_provider.dart';
import 'package:thirty/features/onboarding/application/persisted_key_registry.dart';
import 'package:thirty/features/onboarding/presentation/welcome_page.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';
import 'package:thirty/features/settings/presentation/first_name_question_page.dart';
import 'package:thirty/main.dart' as app;

import '../../support/r8_fault_disk.dart';
import 'support/onboarding_harness.dart';

/// G01-01 (independent acceptance review, 2026-11-29): an upgrade whose only
/// evidence of an earlier user is a record V1's retirement removes. Every
/// case starts with the retirement markers absent, so the real bootstrap
/// ([app.bootstrapLocalStore]) actually retires V1's records, as on a device
/// upgrading from V1.

/// The shapes a retired V1 record can have on disk. Its value is never read,
/// so a corrupt or wrong-type one counts exactly as a well-formed one.
const _shapes = <(String, Object)>[
  ('a V1 record', '{"schemaVersion":1}'),
  ('corrupt text', '{not json'),
  ('the wrong type', 7),
  ('a bool', true),
];

/// A class A or B key of [persistedKeyRegistry].
bool _isEvidence(String key) => switch (persistedKeyRegistry[key]) {
  PersistedKeyClass.userRecord || PersistedKeyClass.priorUse => true,
  _ => false,
};

/// The real store over [disk], as `main()` gets it.
Future<SharedPreferences> _over(FaultDisk disk) {
  SharedPreferencesStorePlatform.instance = disk;
  SharedPreferences.resetStatic();
  return SharedPreferences.getInstance();
}

/// The start-up migrations alone, in `main.dart`'s order, without
/// onboarding: what the store must hold, and the writes it must see, for
/// the migrations to be unchanged.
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

/// The real bootstrap over [values]: what it decided, and its disk.
Future<(bool, FaultDisk)> _bootstrap(Map<String, Object> values) async {
  final disk = FaultDisk(values);
  return (await app.bootstrapLocalStore(await _over(disk)), disk);
}

Future<Map<String, Object>> _without(FaultDisk disk, String key) async =>
    {...await persisted(disk)}..remove(key);

void main() {
  late SharedPreferencesStorePlatform before;
  setUp(() => before = SharedPreferencesStorePlatform.instance);
  tearDown(() {
    SharedPreferencesStorePlatform.instance = before;
    SharedPreferences.resetStatic();
  });

  test('the retiring set is exactly what retireV1Premium removes, and all '
      'of it is class A or B', () async {
    expect(evidenceRetiredAtStartupKeys, [
      'plans_state_v1',
      'insight_snapshots_v1',
      ...retiredPlanDayKeys,
    ]);
    expect(retiredPlanDayKeys, hasLength(7));
    expect(evidenceRetiredAtStartupKeys.every(_isEvidence), isTrue);
    expect(_isEvidence(v1PremiumRetiredKey), isFalse);
    expect(_isEvidence(phaseDPremiumRetiredKey), isFalse);
    final all = {for (final key in evidenceRetiredAtStartupKeys) key: 'x'};
    final disk = await _migrationsOnly(all);
    final removed = [
      for (final w in disk.log)
        if (w.startsWith('remove ')) w.substring('remove '.length),
    ];
    expect(removed, unorderedEquals(evidenceRetiredAtStartupKeys));
  });

  group('1–4. a retired V1 record as the sole evidence, retirement markers '
      'absent', () {
    for (final key in evidenceRetiredAtStartupKeys) {
      for (final (shape, stored) in _shapes) {
        test(
          '$key alone ($shape): recognised; retired exactly as before; '
          'the Welcome recorded as passed before anything is removed',
          () async {
            final values = {key: stored};
            final (welcome, disk) = await _bootstrap(values);
            final reference = await _migrationsOnly(values);

            expect(welcome, isFalse, reason: key);
            final after = await persisted(disk);
            // 7. The retirement still removes the obsolete record and marks
            // itself done; the store is the migrations' own, plus the
            // Welcome's existing flag.
            expect(after.containsKey(key), isFalse);
            expect(after[v1PremiumRetiredKey], isTrue);
            expect(after[phaseDPremiumRetiredKey], isTrue);
            expect(after[onboardingWelcomeSeenKey], isTrue);
            expect(
              await _without(disk, onboardingWelcomeSeenKey),
              await persisted(reference),
            );
            // 8. Onboarding's one write is its own flag, first; every other
            // write is the migrations', in their order.
            expect(disk.attempts, [
              'set $onboardingWelcomeSeenKey',
              ...reference.attempts,
            ]);

            // The next start still recognises the user, though the record is
            // gone.
            final (again, next) = await _bootstrap(after);
            expect(again, isFalse);
            expect(next.attempts, isEmpty);
          },
        );
      }
    }

    test('all nine together: recognised, all nine retired', () async {
      final values = {
        for (final key in evidenceRetiredAtStartupKeys) key: 'v1',
      };
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      final after = await persisted(disk);
      expect(after.keys.where(evidenceRetiredAtStartupKeys.contains), isEmpty);
      expect(
        await _without(disk, onboardingWelcomeSeenKey),
        await persisted(reference),
      );
      expect(disk.attempts, [
        'set $onboardingWelcomeSeenKey',
        ...reference.attempts,
      ]);
    });

    test(
      'a V1 marker of the wrong type (no retirement recorded): the '
      'retirement still runs as before, and the user is recognised',
      () async {
        final values = <String, Object>{
          'plans_state_v1': 'v1',
          v1PremiumRetiredKey: 'x',
        };
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isFalse);
        final after = await persisted(disk);
        expect(after.containsKey('plans_state_v1'), isFalse);
        expect(after[v1PremiumRetiredKey], 'x');
        expect(
          await _without(disk, onboardingWelcomeSeenKey),
          await persisted(reference),
        );
        // Recorded after the migrations, which run first exactly as before.
        expect(disk.attempts, [
          ...reference.attempts,
          'set $onboardingWelcomeSeenKey',
        ]);
        final (again, _) = await _bootstrap(after);
        expect(again, isFalse);
      },
    );

    test('the retirement already recorded (a retired key left over): the key '
        'survives as evidence, and nothing at all is written', () async {
      for (final key in evidenceRetiredAtStartupKeys) {
        final values = <String, Object>{
          key: 'v1',
          v1PremiumRetiredKey: true,
          phaseDPremiumRetiredKey: true,
        };
        final (welcome, disk) = await _bootstrap(values);
        expect(welcome, isFalse, reason: key);
        expect(disk.attempts, isEmpty, reason: key);
        expect(await persisted(disk), values);
      }
    });

    test('stopped right after the flag landed, before any retirement: the '
        'next start recognises the user and retires as before', () async {
      final disk = FaultDisk({'insight_snapshots_v1': 'v1'})..stopAfter = 1;
      final prefs = await _over(disk);
      // The process stops: this start never completes.
      app.bootstrapLocalStore(prefs).ignore();
      await pumpEventQueue();
      final left = await persisted(disk);
      expect(left, {
        'insight_snapshots_v1': 'v1',
        onboardingWelcomeSeenKey: true,
      });

      final (welcome, next) = await _bootstrap(left);
      expect(welcome, isFalse);
      final after = await persisted(next);
      expect(after.containsKey('insight_snapshots_v1'), isFalse);
      expect(after[v1PremiumRetiredKey], isTrue);
      expect(after[onboardingWelcomeSeenKey], isTrue);
    });

    test(
      'the flag write the store refuses: not claimed; this start still '
      'recognises the user, and the retirement runs exactly as before',
      () async {
        final values = {recommendationPlanIdKey: 'v1-plan'};
        final disk = FaultDisk(values)
          ..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse);
        final welcome = await app.bootstrapLocalStore(await _over(disk));
        final reference = await _migrationsOnly(values);
        expect(welcome, isFalse);
        final after = await persisted(disk);
        expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
        expect(after, await persisted(reference));
        expect(disk.log, reference.log);
      },
    );
  });

  group('5. a clean installation — only bootstrap and internal keys', () {
    test('nothing stored: the Welcome; the bootstrap writes only its two '
        'markers', () async {
      final (welcome, disk) = await _bootstrap(const {});
      final reference = await _migrationsOnly(const {});
      expect(welcome, isTrue);
      expect(disk.attempts, reference.attempts);
      expect(await persisted(disk), {
        v1PremiumRetiredKey: true,
        phaseDPremiumRetiredKey: true,
      });
    });

    for (final withMarkers in [false, true]) {
      test('class C and unknown keys only, markers '
          '${withMarkers ? 'present' : 'absent'}: the Welcome, and '
          'onboarding writes nothing', () async {
        final values = <String, Object>{
          for (final MapEntry(:key, :value) in persistedKeyRegistry.entries)
            if (value == PersistedKeyClass.internal &&
                key != v1PremiumRetiredKey &&
                key != phaseDPremiumRetiredKey)
              key: 'x',
          if (withMarkers) ...{
            v1PremiumRetiredKey: true,
            phaseDPremiumRetiredKey: true,
          },
          'sb-project-auth-token': '{}',
          'some_future_sdk_key': 3,
        };
        final (welcome, disk) = await _bootstrap(values);
        final reference = await _migrationsOnly(values);
        expect(welcome, isTrue);
        expect(disk.attempts, reference.attempts);
        expect(await persisted(disk), await persisted(reference));
      });
    }

    test('a retirement marker alone, of any type, is never evidence', () async {
      for (final marker in <Object>[true, false, 'x', 7]) {
        for (final key in [v1PremiumRetiredKey, phaseDPremiumRetiredKey]) {
          final (welcome, disk) = await _bootstrap({key: marker});
          expect(welcome, isTrue, reason: '$key = $marker');
          expect(
            (await persisted(disk)).containsKey(onboardingWelcomeSeenKey),
            isFalse,
          );
        }
      }
    });
  });

  group('6. an existing user whose other evidence survives the retirement', () {
    for (final MapEntry(:key, :value) in persistedKeyRegistry.entries) {
      if (value != PersistedKeyClass.userRecord &&
          value != PersistedKeyClass.priorUse) {
        continue;
      }
      if (evidenceRetiredAtStartupKeys.contains(key)) continue;
      // I-1: the retired usage-data choice is itself retired at start-up;
      // its own case follows this loop.
      if (retiredLegacyTelemetryKeys.contains(key)) continue;
      test(
        '$key beside a retired V1 record, markers absent: recognised, '
        'no onboarding write, $key exactly as the migrations leave it',
        () async {
          final values = <String, Object>{'plans_state_v1': 'v1', key: 7};
          final (welcome, disk) = await _bootstrap(values);
          final reference = await _migrationsOnly(values);
          expect(welcome, isFalse, reason: key);
          expect(disk.attempts, reference.attempts);
          final after = await persisted(disk);
          expect(after, await persisted(reference));
          expect(after[key], 7);
          expect(after.containsKey('plans_state_v1'), isFalse);
        },
      );
    }

    test('I-1: the retired usage-data choice beside a retired V1 record, '
        'markers absent: both are retired, the user is recognised, and the '
        'Welcome is recorded as passed once, last', () async {
      final values = <String, Object>{
        'plans_state_v1': 'v1',
        legacyTelemetryConsentKey: 7,
      };
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      // I1-W1: the choice goes last, only after the Welcome is confirmed.
      expect(disk.attempts, [
        ...reference.attempts,
        'set $onboardingWelcomeSeenKey',
        'remove $legacyTelemetryConsentKey',
      ]);
      final after = await persisted(disk);
      expect(after.containsKey(legacyTelemetryConsentKey), isFalse);
      expect(after.containsKey('plans_state_v1'), isFalse);
      expect(after[onboardingWelcomeSeenKey], isTrue);
    });

    test('several surviving records, of every shape, are byte-identical '
        'after the start', () async {
      final values = <String, Object>{
        ...{for (final key in evidenceRetiredAtStartupKeys) key: 'v1'},
        firstNamePromptSeenKey: true,
        firstNameKey: 'Sam',
        circleJournalKey: '{not json',
        recommendationDayKey: 20261129,
      };
      final (welcome, disk) = await _bootstrap(values);
      expect(welcome, isFalse);
      expect(disk.attempts.where((w) => w.startsWith('set ')), [
        'set $v1PremiumRetiredKey',
        'set $phaseDPremiumRetiredKey',
      ]);
      final after = await persisted(disk);
      expect(after[firstNamePromptSeenKey], isTrue);
      expect(after[firstNameKey], 'Sam');
      expect(after[circleJournalKey], '{not json');
      expect(after[recommendationDayKey], 20261129);
      expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
    });

    test('the Welcome already passed: nothing more is written', () async {
      final values = <String, Object>{
        'plans_state_v1': 'v1',
        onboardingWelcomeSeenKey: true,
      };
      final (welcome, disk) = await _bootstrap(values);
      final reference = await _migrationsOnly(values);
      expect(welcome, isFalse);
      expect(disk.attempts, reference.attempts);
    });
  });

  group('through the real app (cold starts)', () {
    setUpAll(loadRealFonts);

    for (final key in evidenceRetiredAtStartupKeys) {
      testWidgets('$key as the sole evidence: not the Welcome but, as before '
          'G-01, the unanswered name question; after a kill, still no '
          'Welcome; no user record written by the start', (tester) async {
        final first = await launch(tester, values: {key: 'v1'});
        expect(first.welcomeNeeded, isFalse);
        expect(find.byType(WelcomePage), findsNothing);
        expect(find.byType(FirstNameQuestionPage), findsOneWidget);
        final stored = await persisted(first.disk);
        expect(stored.containsKey(key), isFalse);
        // 8. The only class A or B writes of this start are the
        // retirement's own removals, exactly as before G-01.
        expect(
          writesTo(
            first.disk,
          ).where((w) => _isEvidence(w.substring(w.indexOf(' ') + 1))),
          [for (final k in evidenceRetiredAtStartupKeys) 'remove $k'],
        );

        // Killed before answering: the next start is the same.
        final second = await launch(tester, values: stored);
        expect(second.welcomeNeeded, isFalse);
        expect(find.byType(WelcomePage), findsNothing);
        expect(find.byType(FirstNameQuestionPage), findsOneWidget);
        await tester.tap(find.text('Skip for now'));
        await tester.pumpAndSettle();
        expect(find.byType(HomePage), findsOneWidget);

        final third = await launch(
          tester,
          values: await persisted(second.disk),
        );
        expect(third.welcomeNeeded, isFalse);
        expect(find.byType(WelcomePage), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);
      });
    }

    testWidgets('a clean install with only internal keys, markers absent: '
        'the Welcome', (tester) async {
      final run = await launch(
        tester,
        values: const {'qa_paced_started_at': 'x', 'some_future_sdk_key': 3},
      );
      expect(run.welcomeNeeded, isTrue);
      expect(find.byType(WelcomePage), findsOneWidget);
    });
  });

  test('presence only: the G01-01 observation reads no value, writes only '
      'the Welcome\'s own flag, and runs before the retirement', () {
    final provider = File(
      'lib/features/onboarding/application/onboarding_provider.dart',
    ).readAsStringSync();
    final observation = provider.substring(
      provider.indexOf('Future<bool> keepEvidenceRetiredAtStartup('),
      provider.indexOf('/// Whether this start opens on the Welcome'),
    );
    expect(
      observation,
      isNot(matches(RegExp(r'prefs\.(get|set|remove|reload|clear)'))),
    );
    expect(
      RegExp(r'writeConfirmed\(([^)]*)\)')
          .allMatches(observation)
          .map((m) => m.group(1)!.replaceAll(RegExp(r'\s'), '')),
      ['prefs,onboardingWelcomeSeenKey,true'],
    );
    final main = File('lib/main.dart').readAsStringSync();
    final bootstrap = main.substring(
      main.indexOf('Future<bool> bootstrapLocalStore('),
      main.indexOf('Future<void> main()'),
    );
    final observed = bootstrap.indexOf('keepEvidenceRetiredAtStartup(');
    expect(observed, greaterThan(0));
    expect(observed, lessThan(bootstrap.indexOf('retireV1Premium(')));
    expect(observed, lessThan(bootstrap.indexOf('retirePhaseDPremium(')));
    expect(
      observed,
      lessThan(bootstrap.indexOf('completeInterruptedHistoryDeletion(')),
    );
    // The after-step follows every migration.
    expect(
      bootstrap.indexOf('keepEvidenceRetiredAtStartupAfter('),
      greaterThan(bootstrap.indexOf('completeInterruptedHistoryDeletion(')),
    );
  });
}
