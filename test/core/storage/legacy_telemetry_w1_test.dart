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
import 'package:thirty/features/home/application/circle_history_deletion.dart';
import 'package:thirty/features/home/application/circle_journal.dart';
import 'package:thirty/features/home/application/phase_d_retirement.dart';
import 'package:thirty/features/home/application/v1_premium_retirement.dart';
import 'package:thirty/features/onboarding/application/onboarding_keys.dart';
import 'package:thirty/features/settings/application/first_name_provider.dart';
import 'package:thirty/main.dart' as app;

import '../../features/onboarding/support/onboarding_harness.dart';
import '../../support/r8_fault_disk.dart';

/// I1-W1: retiring the legacy telemetry never loses the last evidence that
/// this device used THIRTY before (G-01) — across refused writes,
/// interruptions and restarts.
///
/// Every start here is the real `main.dart` bootstrap ([app.bootstrapLocalStore])
/// over a fresh [SharedPreferences] on the same [FaultDisk], so what one
/// start leaves is what the next start reads — the disk, never the previous
/// start's memory. A simulation inside one Dart process: it proves nothing
/// about Android's own storage, `fsync` or a real process kill.
///
/// Deliberately written against identifiers the original I-1 candidate
/// (`aad07f1d`) also has, so the same file reproduces I1-W1 there.
class _NoNetwork extends HttpOverrides {
  final attempts = <String>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts.add('HttpClient');
    throw UnsupportedError('I1-W1: no network may be used');
  }
}

const _identifier = '3f2b8c1e-9a4d-4e7b-8c21-5d6e7f8a9b0c';
const _label = 'POST_FIX_BATCH_1';

/// The bootstrap's own markers: an earlier user's store after the other
/// retirements already ran.
const _markers = <String, Object>{
  v1PremiumRetiredKey: true,
  phaseDPremiumRetiredKey: true,
};

/// An existing installation whose only class A/B evidence is the retired
/// usage-data choice, with the legacy identifier and label, and no Welcome
/// marker.
const _consentOnly = <String, Object>{
  ..._markers,
  legacyTelemetryConsentKey: true,
  legacyTelemetryIdentifierKey: _identifier,
  legacyTelemetryLabelKey: _label,
};

Future<SharedPreferences> _over(FaultDisk disk) {
  SharedPreferencesStorePlatform.instance = disk;
  SharedPreferences.resetStatic();
  return SharedPreferences.getInstance();
}

/// One app start (a fresh process): returns whether it shows the Welcome.
Future<bool> _start(FaultDisk disk) async =>
    app.bootstrapLocalStore(await _over(disk));

/// The keys a start may ever write: the Welcome marker and the bootstrap's
/// own markers. Removals are allowed only of keys that were stored.
const _writableKeys = {
  onboardingWelcomeSeenKey,
  v1PremiumRetiredKey,
  phaseDPremiumRetiredKey,
};

void _expectOnlyAllowedWrites(FaultDisk disk) {
  for (final a in disk.attempts) {
    final key = a.substring(a.indexOf(' ') + 1);
    if (a.startsWith('set ')) {
      expect(_writableKeys, contains(key), reason: a);
    }
  }
}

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

  group('I1-W1 reproduction', () {
    for (final fault in DiskFault.values) {
      test('W1-R ($fault): an existing user known only by the retired '
          'usage-data choice, whose Welcome write is refused, is still '
          'recognised after a restart', () async {
        final disk = FaultDisk(_consentOnly)
          ..fail(onboardingWelcomeSeenKey, fault);
        expect(await _start(disk), isFalse, reason: 'first start');
        expect(await _start(disk), isFalse, reason: 'after a restart');
        expect(network.attempts, isEmpty);
      });
    }
  });

  for (final (id, fault) in [
    ('W1-01', DiskFault.returnsFalse),
    ('W1-02', DiskFault.throws),
  ]) {
    group(
      '$id — the Welcome write ${fault == DiskFault.returnsFalse ? 'returns false' : 'throws'}',
      () {
        test('this start: no Welcome; the retired choice is kept unread; the '
            'identifier and label still go; nothing else is written', () async {
          final disk = FaultDisk(_consentOnly)
            ..fail(onboardingWelcomeSeenKey, fault);

          expect(await _start(disk), isFalse);

          final after = await persisted(disk);
          expect(after[legacyTelemetryConsentKey], isTrue, reason: 'kept');
          expect(after.containsKey(legacyTelemetryIdentifierKey), isFalse);
          expect(after.containsKey(legacyTelemetryLabelKey), isFalse);
          expect(after.containsKey(onboardingWelcomeSeenKey), isFalse);
          expect(after, {..._markers, legacyTelemetryConsentKey: true});
          _expectOnlyAllowedWrites(disk);
          expect(network.attempts, isEmpty);
        });

        test('the disk heals: the next start records the Welcome, then '
            'retires the choice; every later start still never shows the '
            'Welcome and writes nothing', () async {
          final disk = FaultDisk(_consentOnly)
            ..fail(onboardingWelcomeSeenKey, fault);
          await _start(disk);

          disk.heal(onboardingWelcomeSeenKey);
          final before = disk.attempts.length;
          expect(await _start(disk), isFalse);
          expect(disk.attempts.sublist(before), [
            'set $onboardingWelcomeSeenKey',
            'remove $legacyTelemetryConsentKey',
          ]);
          expect(await persisted(disk), {
            ..._markers,
            onboardingWelcomeSeenKey: true,
          });

          final settled = disk.attempts.length;
          expect(await _start(disk), isFalse);
          expect(await _start(disk), isFalse);
          expect(disk.attempts.length, settled, reason: 'idempotent');
          expect(network.attempts, isEmpty);
        });

        test('while the disk keeps refusing, every start still recognises the '
            'user and keeps the choice', () async {
          final disk = FaultDisk(_consentOnly)
            ..fail(onboardingWelcomeSeenKey, fault);
          for (var i = 0; i < 4; i++) {
            expect(await _start(disk), isFalse, reason: 'start $i');
            expect((await persisted(disk))[legacyTelemetryConsentKey], isTrue);
          }
        });
      },
    );
  }

  group('W1-03 — interrupted retirement (persisted state, then a restart)', () {
    // Every point at which the process can stop: after 0, 1, 2… landed
    // writes. Whatever is on disk at that point is what the next start reads.
    for (var stop = 0; stop <= 5; stop++) {
      test('the process stops after $stop landed write(s): the earlier use is '
          'still on disk, and the restart recognises the user and finishes '
          'the retirement', () async {
        final disk = FaultDisk(_consentOnly)..stopAfter = stop;
        final interrupted = _start(disk);
        await pumpEventQueue();

        final atStop = await persisted(disk);
        expect(
          atStop.containsKey(legacyTelemetryConsentKey) ||
              atStop[onboardingWelcomeSeenKey] == true,
          isTrue,
          reason: 'stopped after $stop: $atStop',
        );

        disk.stopAfter = null;
        expect(await _start(disk), isFalse);
        expect(await persisted(disk), {
          ..._markers,
          onboardingWelcomeSeenKey: true,
        });
        expect(network.attempts, isEmpty);
        // The first start never completes once stopped; it is abandoned.
        interrupted.ignore();
      });
    }

    test(
      'the Welcome write lands but its answer is lost (the process '
      'stops then): the choice is still on disk; the restart finishes',
      () async {
        final disk = FaultDisk(_consentOnly)
          ..ackLost(onboardingWelcomeSeenKey, thenStop: true);
        final interrupted = _start(disk);
        await pumpEventQueue();
        final atStop = await persisted(disk);
        expect(atStop[legacyTelemetryConsentKey], isTrue);
        disk.stopAfter = null;
        expect(await _start(disk), isFalse);
        expect(await persisted(disk), {
          ..._markers,
          onboardingWelcomeSeenKey: true,
        });
        interrupted.ignore();
      },
    );

    test('the Welcome write lands but is reported failed (and put back): '
        'the choice is kept; the next start finishes', () async {
      final disk = FaultDisk(_consentOnly)..ackLost(onboardingWelcomeSeenKey);
      expect(await _start(disk), isFalse);
      expect((await persisted(disk))[legacyTelemetryConsentKey], isTrue);
      expect(await _start(disk), isFalse);
      expect(await persisted(disk), {
        ..._markers,
        onboardingWelcomeSeenKey: true,
      });
    });
  });

  group('W1-04 — several transient evidence sources at once', () {
    // Each case: (name, stored, keep the deletion pending?). The Welcome
    // write is refused on the first start in every case.
    final cases = <(String, Map<String, Object>, bool)>[
      (
        'retired choice + a V1 record whose retirement is due',
        {
          phaseDPremiumRetiredKey: true,
          legacyTelemetryConsentKey: true,
          'plans_state_v1': 'v1',
        },
        false,
      ),
      (
        'retired choice + a pending Delete Circle history (its journal too)',
        {
          ..._markers,
          legacyTelemetryConsentKey: true,
          historyDeletionPendingKey: true,
          circleJournalKey: '[]',
        },
        false,
      ),
      (
        'retired choice + a pending deletion that cannot complete yet',
        {
          ..._markers,
          legacyTelemetryConsentKey: true,
          historyDeletionPendingKey: true,
          circleJournalKey: '[{"id":"c1"}]',
        },
        true,
      ),
      (
        'retired choice + V1 record + pending deletion together',
        {
          phaseDPremiumRetiredKey: true,
          legacyTelemetryConsentKey: true,
          legacyTelemetryIdentifierKey: _identifier,
          'plans_state_v1': 'v1',
          historyDeletionPendingKey: true,
          circleJournalKey: '[]',
        },
        false,
      ),
    ];

    for (final (name, stored, stuck) in cases) {
      test('$name: never treated as a new installation, before or after '
          'the disk heals', () async {
        final disk = FaultDisk(stored)
          ..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse);
        if (stuck) disk.fail(circleJournalKey, DiskFault.throws);

        expect(await _start(disk), isFalse, reason: 'first start');
        expect(
          (await persisted(disk))[legacyTelemetryConsentKey],
          isTrue,
          reason: 'the last surviving evidence is kept',
        );
        expect(await _start(disk), isFalse, reason: 'restart, still refused');

        disk.healAll();
        expect(await _start(disk), isFalse, reason: 'restart, healed');
        final healed = await persisted(disk);
        expect(healed[onboardingWelcomeSeenKey], isTrue);
        expect(healed.containsKey(legacyTelemetryConsentKey), isFalse);
        expect(healed.containsKey(legacyTelemetryIdentifierKey), isFalse);
        expect(await _start(disk), isFalse, reason: 'a further restart');
        _expectOnlyAllowedWrites(disk);
        expect(network.attempts, isEmpty);
      });
    }

    test('genuinely surviving evidence (the name question was seen): the '
        'choice goes without any Welcome write, and the user stays '
        'recognised', () async {
      final disk = FaultDisk({
        ..._markers,
        firstNamePromptSeenKey: true,
        legacyTelemetryConsentKey: true,
      })..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse);
      expect(await _start(disk), isFalse);
      expect(disk.attempts, ['remove $legacyTelemetryConsentKey']);
      expect(await _start(disk), isFalse);
    });

    test('a V1 record is never relied on, even once its retirement already '
        'ran (marker true): the Welcome must be confirmed first, so a '
        'refused write keeps the choice', () async {
      final disk = FaultDisk({
        ..._markers,
        'plans_state_v1': 'v1',
        legacyTelemetryConsentKey: true,
      })..fail(onboardingWelcomeSeenKey, DiskFault.returnsFalse);
      expect(await _start(disk), isFalse);
      expect((await persisted(disk))[legacyTelemetryConsentKey], isTrue);
      expect(await _start(disk), isFalse);
      disk.healAll();
      expect(await _start(disk), isFalse);
      expect((await persisted(disk))[onboardingWelcomeSeenKey], isTrue);
      expect(
        (await persisted(disk)).containsKey(legacyTelemetryConsentKey),
        isFalse,
      );
    });
  });

  group('W1-05 — a normal upgrade', () {
    const unrelated = <String, Object>{
      onboardingWelcomeSeenKey: true,
      firstNamePromptSeenKey: true,
      firstNameKey: 'Sam',
      themeModeKey: 'dark',
      circleJournalKey: '[{"id":"2026-12-01"}]',
      'some_future_sdk_key': 3,
    };

    test('all three retired keys go; unrelated data is unchanged; the user '
        'is recognised; a repeated start writes nothing', () async {
      final disk = FaultDisk({..._consentOnly, ...unrelated});
      expect(await _start(disk), isFalse);
      expect(await persisted(disk), {..._markers, ...unrelated});
      expect(disk.attempts, hasLength(3));
      expect(disk.attempts.toSet(), {
        for (final key in retiredLegacyTelemetryKeys) 'remove $key',
      });
      final settled = disk.attempts.length;
      expect(await _start(disk), isFalse);
      expect(disk.attempts.length, settled);
      expect(network.attempts, isEmpty);
    });

    test('the retired choice alone, store healthy: the Welcome is recorded, '
        'then all three keys go', () async {
      final disk = FaultDisk(_consentOnly);
      expect(await _start(disk), isFalse);
      expect(await persisted(disk), {
        ..._markers,
        onboardingWelcomeSeenKey: true,
      });
      expect(disk.attempts.toSet(), {
        'remove $legacyTelemetryIdentifierKey',
        'remove $legacyTelemetryLabelKey',
        'set $onboardingWelcomeSeenKey',
        'remove $legacyTelemetryConsentKey',
      });
      expect(
        disk.attempts.indexOf('set $onboardingWelcomeSeenKey'),
        lessThan(disk.attempts.indexOf('remove $legacyTelemetryConsentKey')),
        reason: 'the Welcome is confirmed before the choice goes',
      );
    });

    test('the choice\'s value is never read: every stored value, of any '
        'type, leads to exactly the same writes and end state', () async {
      List<String>? writes;
      for (final value in <Object>[true, false, 'true', 0, 'x']) {
        final disk = FaultDisk({
          ..._consentOnly,
          legacyTelemetryConsentKey: value,
        });
        expect(await _start(disk), isFalse, reason: '$value');
        writes ??= List.of(disk.attempts);
        expect(disk.attempts, writes, reason: '$value');
        expect(await persisted(disk), {
          ..._markers,
          onboardingWelcomeSeenKey: true,
        });
      }
    });
  });

  group('W1-06 — a clean installation', () {
    test('nothing stored: the Welcome; no retired key and no new marker '
        'appears', () async {
      final disk = FaultDisk();
      expect(await _start(disk), isTrue);
      expect(await persisted(disk), _markers);
    });

    test('the retired identifier and label alone are not evidence: the '
        'Welcome shows, and they go', () async {
      final disk = FaultDisk({
        ..._markers,
        legacyTelemetryIdentifierKey: _identifier,
        legacyTelemetryLabelKey: _label,
      });
      expect(await _start(disk), isTrue);
      expect(await persisted(disk), _markers);
    });

    test('no start ever stores a key outside the existing registry markers '
        'and the Welcome flag', () async {
      for (final stored in <Map<String, Object>>[
        {},
        _consentOnly,
        {..._consentOnly, historyDeletionPendingKey: true},
      ]) {
        final disk = FaultDisk(stored);
        await _start(disk);
        await _start(disk);
        final keys = (await persisted(disk)).keys.toSet();
        expect(
          keys.difference({...stored.keys, ..._writableKeys}),
          isEmpty,
          reason: '$stored',
        );
      }
    });

    testWidgets('a clean install, through the first frames and a resume: '
        'the Welcome, and no retired key is ever written', (tester) async {
      final run = await launch(tester);
      expect(run.welcomeNeeded, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      for (final key in retiredLegacyTelemetryKeys) {
        expect(
          writesTo(run.disk).where((w) => w.endsWith(' $key')),
          isEmpty,
          reason: key,
        );
      }
      expect(network.attempts, isEmpty);
    });
  });
}
