import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The platform store is the controlled "disk" here; it ships with
// shared_preferences, so no dependency is added.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:thirty/core/providers/theme_mode_provider.dart';
import 'package:thirty/core/storage/legacy_telemetry_retirement.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/phase_d_retirement.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/personal_circle/application/guidance_voice.dart';
import 'package:thirty/features/personal_circle/application/kept_circles_provider.dart';
import 'package:thirty/features/premium/application/premium_offer_provider.dart';
import 'package:thirty/features/reminder/application/reminder_provider.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';
import 'package:thirty/main.dart' as app;

import '../../features/onboarding/support/onboarding_harness.dart';
import '../../support/r8_fault_disk.dart';

/// A-02 (I-1): an upgraded installation's retired telemetry keys are removed
/// locally, at start-up, unread — and nothing else changes.
///
/// Every test runs with an [HttpOverrides] that records — and refuses — any
/// HTTP client creation, so "no network" is asserted, not assumed.
class _NoNetwork extends HttpOverrides {
  final attempts = <String>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts.add('HttpClient');
    throw UnsupportedError('A-02: no network may be used');
  }
}

const _identifier = '3f2b8c1e-9a4d-4e7b-8c21-5d6e7f8a9b0c';
const _label = 'POST_FIX_BATCH_1';

/// An earlier user's store after the other bootstrap passes have already
/// run once (their markers are set) and the Welcome is passed.
const _bootstrapped = <String, Object>{
  v1PremiumRetiredKey: true,
  phaseDPremiumRetiredKey: true,
};

/// Unrelated persisted state that must stay byte-identical: Circle history,
/// onboarding, preferences, accessibility-relevant settings (appearance,
/// spoken guidance), Premium invitation state, kept Circles and an unknown
/// SDK key.
const _unrelated = <String, Object>{
  onboardingWelcomeSeenKey: true,
  firstNamePromptSeenKey: true,
  firstNameKey: 'Sam',
  themeModeKey: 'dark',
  reminderEnabledKey: true,
  reminderHourKey: 19,
  reminderMinuteKey: 5,
  spokenGuidanceEnabledKey: true,
  thirtyVoiceKey: 'voice_heather_v1',
  circleJournalKey: '[{"id":"2026-12-01"}]',
  keptCirclesKey: '{not json',
  premiumOfferInvitationShownKey: true,
  'some_future_sdk_key': 3,
};

const _retired = <String, Object>{
  legacyTelemetryConsentKey: true,
  legacyTelemetryIdentifierKey: _identifier,
  legacyTelemetryLabelKey: _label,
};

Future<SharedPreferences> _over(FaultDisk disk) {
  SharedPreferencesStorePlatform.instance = disk;
  SharedPreferences.resetStatic();
  return SharedPreferences.getInstance();
}

/// One app start's local bootstrap (`main.dart`), on [disk].
Future<bool> _start(FaultDisk disk) async =>
    app.bootstrapLocalStore(await _over(disk));

void main() {
  late _NoNetwork network;
  late SharedPreferencesStorePlatform originalStore;

  setUp(() {
    originalStore = SharedPreferencesStorePlatform.instance;
    network = _NoNetwork();
    HttpOverrides.global = network;
  });

  tearDown(() {
    HttpOverrides.global = null;
    SharedPreferencesStorePlatform.instance = originalStore;
    SharedPreferences.resetStatic();
  });

  group('A-02 — upgraded installation', () {
    test('all three retired keys, consent previously on: removed locally at '
        'start-up, without network, and nothing else changes', () async {
      final disk = FaultDisk({..._bootstrapped, ..._unrelated, ..._retired});

      final welcome = await _start(disk);

      expect(welcome, isFalse, reason: 'an earlier user never sees it');
      final after = await persisted(disk);
      for (final key in retiredLegacyTelemetryKeys) {
        expect(after.containsKey(key), isFalse, reason: key);
      }
      // Unrelated data is exactly as stored.
      expect(after, {..._bootstrapped, ..._unrelated});
      // The only writes this start made are the three removals: the
      // housekeeping with the other retirements, the choice last (I1-W1).
      expect(disk.attempts, [
        'remove $legacyTelemetryIdentifierKey',
        'remove $legacyTelemetryLabelKey',
        'remove $legacyTelemetryConsentKey',
      ]);
      // No legacy identity or label was carried into any remaining value.
      for (final MapEntry(:key, :value) in after.entries) {
        expect('$value', isNot(contains(_identifier)), reason: key);
        expect('$value', isNot(contains(_label)), reason: key);
      }
      expect(network.attempts, isEmpty);
    });

    test('running the start-up again is safe: nothing is removed or written '
        'twice', () async {
      final disk = FaultDisk({..._bootstrapped, ..._unrelated, ..._retired});
      await _start(disk);
      final firstRun = List.of(disk.attempts);
      final stateAfterFirst = await persisted(disk);

      await _start(disk);
      await _start(disk);

      expect(disk.attempts, firstRun, reason: 'the later starts wrote nothing');
      expect(await persisted(disk), stateAfterFirst);
      expect(network.attempts, isEmpty);
    });

    test('the retirement alone is idempotent', () async {
      final disk = FaultDisk({..._unrelated, ..._retired});
      final prefs = await _over(disk);
      Future<void> retireAll() async {
        await retireLegacyTelemetryHousekeeping(prefs);
        await retireLegacyTelemetryChoice(prefs);
      }

      await retireAll();
      final writes = List.of(disk.attempts);
      await retireAll();
      await retireAll();
      expect(disk.attempts, writes);
      expect(writes, hasLength(3));
    });

    test('a removal the store refuses never stops start-up, and is retried '
        'on the next start', () async {
      final disk = FaultDisk({..._bootstrapped, ..._unrelated, ..._retired})
        ..fail(legacyTelemetryIdentifierKey, DiskFault.throws, times: 1);

      await expectLater(_start(disk), completes);
      var after = await persisted(disk);
      expect(after.containsKey(legacyTelemetryConsentKey), isFalse);
      expect(after.containsKey(legacyTelemetryLabelKey), isFalse);
      expect(after[legacyTelemetryIdentifierKey], _identifier);

      await _start(disk);
      after = await persisted(disk);
      expect(after.containsKey(legacyTelemetryIdentifierKey), isFalse);
      expect(after, {..._bootstrapped, ..._unrelated});
      expect(network.attempts, isEmpty);
    });

    test('each retired key alone, of any native type, is removed', () async {
      for (final key in retiredLegacyTelemetryKeys) {
        for (final value in <Object>[true, false, 'true', 42, 'x']) {
          final disk = FaultDisk({..._bootstrapped, ..._unrelated, key: value});
          await _start(disk);
          expect(await persisted(disk), {
            ..._bootstrapped,
            ..._unrelated,
          }, reason: '$key = $value');
        }
      }
      expect(network.attempts, isEmpty);
    });
  });

  group('A-02 — G-01: the Welcome decision is unchanged by the retirement', () {
    test(
      'an earlier user known only by the retired usage-data choice never '
      'sees the Welcome: it is recorded as passed before the choice goes',
      () async {
        for (final choice in [true, false]) {
          final disk = FaultDisk({
            ..._bootstrapped,
            legacyTelemetryConsentKey: choice,
          });
          final welcome = await _start(disk);
          expect(welcome, isFalse, reason: '$choice');
          expect(disk.attempts, [
            'set $onboardingWelcomeSeenKey',
            'remove $legacyTelemetryConsentKey',
          ]);
          expect(await persisted(disk), {
            ..._bootstrapped,
            onboardingWelcomeSeenKey: true,
          });
        }
      },
    );

    test(
      'with other evidence present, only the retired choice is removed',
      () async {
        final disk = FaultDisk({
          ..._bootstrapped,
          firstNamePromptSeenKey: true,
          legacyTelemetryConsentKey: true,
        });
        final welcome = await _start(disk);
        expect(welcome, isFalse);
        expect(disk.attempts, ['remove $legacyTelemetryConsentKey']);
      },
    );

    test('the retired housekeeping alone is not evidence: the Welcome still '
        'shows, and the keys are removed', () async {
      final disk = FaultDisk({
        ..._bootstrapped,
        legacyTelemetryIdentifierKey: _identifier,
        legacyTelemetryLabelKey: _label,
      });
      expect(await _start(disk), isTrue);
      expect(await persisted(disk), _bootstrapped);
    });

    test('a Welcome flag the store refuses is not claimed, and this start '
        'still recognises the user', () async {
      final disk = FaultDisk({
        ..._bootstrapped,
        legacyTelemetryConsentKey: true,
      })..fail(onboardingWelcomeSeenKey, DiskFault.throws, times: 2);
      expect(await _start(disk), isFalse);
    });
  });

  group('A-02 — clean installation', () {
    testWidgets('a clean install never gains a retired key — through the '
        'bootstrap, the first frames and a resume', (tester) async {
      final run = await launch(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      final stored = await persisted(run.disk);
      for (final key in retiredLegacyTelemetryKeys) {
        expect(stored.containsKey(key), isFalse, reason: key);
        expect(
          writesTo(run.disk).where((w) => w.endsWith(' $key')),
          isEmpty,
          reason: key,
        );
      }
      expect(network.attempts, isEmpty);
    });
  });

  test('I1-W1: the retired choice\'s retirement follows G-01\'s discipline — '
      'presence only, only the Welcome\'s own flag written, judged on what '
      'was stored before start-up ran, and run last', () {
    final provider = File(
      'lib/features/onboarding/application/onboarding_provider.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    const end = 'await retireLegacyTelemetryChoice(prefs);\n}';
    final step = provider.substring(
      provider.indexOf('class PriorUseAtStartup'),
      provider.indexOf(end) + end.length,
    );
    expect(
      step,
      isNot(
        matches(
          RegExp(
            r'prefs\.(get\(|getBool|getString|getInt|getDouble|'
            r'getStringList|set|remove|reload|clear)',
          ),
        ),
      ),
    );
    expect(
      RegExp(
        r'writeConfirmed\(([^)]*)\)',
      ).allMatches(step).map((m) => m.group(1)!.replaceAll(RegExp(r'\s'), '')),
      ['prefs,onboardingWelcomeSeenKey,true'],
    );

    final main = File('lib/main.dart').readAsStringSync();
    final bootstrap = main.substring(
      main.indexOf('Future<bool> bootstrapLocalStore('),
      main.indexOf('Future<void> main()'),
    );
    final snapshot = bootstrap.indexOf('PriorUseAtStartup.of(');
    final choice = bootstrap.indexOf(
      'retireLegacyTelemetryChoiceKeepingEvidence(',
    );
    expect(snapshot, greaterThan(0));
    for (final later in [
      'keepEvidenceRetiredAtStartup(',
      'keepEvidenceAcrossPendingDeletion(',
      'retireV1Premium(',
      'retirePhaseDPremium(',
      'retireLegacyTelemetryHousekeeping(',
      'completeInterruptedHistoryDeletion(',
      'keepEvidenceRetiredAtStartupAfter(',
    ]) {
      final at = bootstrap.indexOf(later);
      expect(at, greaterThan(snapshot), reason: later);
      expect(at, lessThan(choice), reason: later);
    }
    // The choice is never removed directly by start-up.
    expect(bootstrap, isNot(contains('retireLegacyTelemetryChoice(')));
  });
}
