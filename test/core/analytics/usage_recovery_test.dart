import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_event.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';

/// P1 Option A, slice I-2 — recovery, crash points and commit outcomes
/// (`11_…` A-31…A-39, A-14, and the I-2 mandate's H1-1).
///
/// Crash points are simulated on the fake disk exactly as `UsageStateStore.kt`
/// leaves the files (CP1: nothing; CP2: a partial `.tmp`; CP3: a complete
/// `.tmp`; CP4: the state file replaced; CP5: confirmed), and the committing
/// "process" dies there. Each restart is a new core on the same disk.

UsageCriticalState disk(Device d) =>
    decodeUsageState(d.disk.mainPayload!).state!;

Future<Device> on({bool registered = true}) async {
  final d = Device();
  await d.boot();
  if (registered) d.serverUp();
  expect((await d.core.optIn()).turnedOn, isTrue);
  await d.core.flushOutboxWrites();
  if (registered) {
    await d.core.runDue();
    expect(d.core.committedState.sharing!.phase, UsageSharingPhase.on);
  }
  return d;
}

/// The user turns sharing off and the process dies at [cp].
Future<String> killDuringWithdrawal(Device d, DiskFault cp) async {
  final id = d.core.committedState.sharing!.installId;
  d.disk.faults.add(cp);
  final off = d.core.turnOff();
  expect(d.core.status.withdrawal, UsageWithdrawalState.saving);
  await pump();
  // Before CP5 the core never reported the withdrawal as saved.
  if (cp != DiskFault.crashCP5) {
    var settled = false;
    off.then((_) => settled = true);
    await pump();
    expect(settled, isFalse);
  }
  return id;
}

void main() {
  group('A-31…A-35: kill during a withdrawal, then restart', () {
    test('A-31 CP1: ON is read again (R-H1-1); OFF was never shown as '
        'saved; no notice', () async {
      final d = await on();
      final id = await killDuringWithdrawal(d, DiskFault.crashCP1);
      await d.boot();
      expect(d.core.committedState.sharing?.installId, id);
      expect(d.core.committedState.notice, isNull);
    });

    for (final cp in [DiskFault.crashCP2, DiskFault.crashCP3]) {
      test('A-32/A-33 ${cp.name}: interrupted — forced OFF with a system '
          'erasure entry for that identity, erase sent, zero events', () async {
        final d = await on();
        final id = await killDuringWithdrawal(d, cp);
        final events = d.network.of(UsageRoute.events).length;
        d.serverUp(
          registered: {id: d.core.committedState.sharing!.installSecret},
        );
        await d.boot();
        final s = disk(d);
        expect(s.sharing, isNull);
        expect(s.erasures.single.installId, id);
        expect(s.erasures.single.reason, UsageErasureReason.system);
        expect(s.notice!.code, UsageNoticeCode.systemOffInterrupted);
        expect(d.disk.tmp, isNull); // consumed only by the confirmed rename
        d.core.record(const PlanStarted());
        await d.core.runDue();
        expect(d.network.of(UsageRoute.erase).single.installId, id);
        expect(d.network.of(UsageRoute.events).length, events);
      });
    }

    test('A-34 CP4: the committed OFF is read; the user entry is present; '
        'erase sent', () async {
      final d = await on();
      final id = await killDuringWithdrawal(d, DiskFault.crashCP4);
      await d.boot();
      final s = disk(d);
      expect(s.sharing, isNull);
      expect(s.erasures.single.installId, id);
      expect(s.erasures.single.reason, UsageErasureReason.user);
      await d.core.runDue();
      expect(d.network.of(UsageRoute.erase).single.installId, id);
    });

    test('A-35 CP5: OFF; entry present; the erasure-pending notice', () async {
      final d = await on();
      final id = await killDuringWithdrawal(d, DiskFault.crashCP5);
      await d.boot();
      final s = disk(d);
      expect(s.sharing, isNull);
      expect(s.erasures.single.installId, id);
      expect(s.notice!.code, UsageNoticeCode.erasurePending);
    });
  });

  group('H1-1: interrupted recovery is itself crash-safe', () {
    test('an interrupted withdrawal, then an interrupted recovery, then '
        'restart — still OFF with the erasure; never ON', () async {
      final d = await on();
      final id = await killDuringWithdrawal(d, DiskFault.crashCP2);
      // Recovery 1 dies part-way through its own commit.
      d.disk.faults.add(DiskFault.crashCP2);
      await d.boot();
      expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
      expect(d.disk.tmp, isNotNull, reason: 'evidence kept');
      // Recovery 2 dies after syncing the temporary file.
      d.disk.faults.add(DiskFault.crashCP3);
      await d.boot();
      expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
      expect(d.disk.tmp, isNotNull, reason: 'evidence kept');
      // Recovery 3 dies before creating anything.
      d.disk.faults.add(DiskFault.crashCP1);
      await d.boot();
      expect(d.disk.tmp, isNotNull, reason: 'evidence kept');
      // Recovery 4 completes.
      await d.boot();
      final s = disk(d);
      expect(s.sharing, isNull);
      expect(s.erasures.single.installId, id);
      expect(d.disk.tmp, isNull);
      expect(d.network.of(UsageRoute.events), isEmpty.or(hasLength(1)));
      // No restart ever resumed collection.
      for (final payload in d.disk.mainHistory.skip(
        d.disk.mainHistory.indexWhere(
          (p) => decodeUsageState(p).state!.sharing == null,
        ),
      )) {
        expect(decodeUsageState(payload).state!.sharing, isNull);
      }
    });

    test(
      'a recovery commit that fails (not a crash) keeps the evidence, the '
      'gate closed and the erasure going with the credentials in memory',
      () async {
        final d = await on();
        final s0 = d.core.committedState.sharing!;
        await killDuringWithdrawal(d, DiskFault.crashCP2);
        d.disk.defaultFault = DiskFault.failCreate;
        d.serverUp(registered: {s0.installId: s0.installSecret});
        await d.boot();
        expect(d.core.status.withdrawal, UsageWithdrawalState.notSaved);
        expect(d.disk.tmp, isNotNull);
        await d.core.runDue();
        expect(d.network.of(UsageRoute.erase).single.installId, s0.installId);
        expect(d.core.status.withdrawalServerConfirmed, isTrue);
        // Restart, storage still failing: the same evidence, the same answer.
        await d.boot();
        expect(d.core.status.withdrawal, UsageWithdrawalState.notSaved);
        expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
        d.disk.defaultFault = DiskFault.none;
        await d.boot();
        expect(disk(d).sharing, isNull);
        expect(disk(d).erasures.single.installId, s0.installId);
      },
    );

    test('recovery preserves every existing pending erasure', () async {
      final d = Device();
      await d.boot();
      for (var i = 0; i < 3; i++) {
        expect((await d.core.optIn()).turnedOn, isTrue);
        await d.core.turnOff();
      }
      expect((await d.core.optIn()).turnedOn, isTrue);
      final before = [
        for (final e in d.core.committedState.erasures) e.installId,
      ];
      final id = await killDuringWithdrawal(d, DiskFault.crashCP3);
      await d.boot();
      expect([for (final e in disk(d).erasures) e.installId], [...before, id]);
    });

    for (final fault in [
      DiskFault.failSync,
      DiskFault.failRename,
      DiskFault.failWritePartial,
      DiskFault.lostAckNotApplied,
      DiskFault.lostAckApplied,
      DiskFault.renameUncertain,
      DiskFault.dirSyncFail,
      DiskFault.dirSyncEinval,
    ]) {
      test('withdrawal commit ${fault.name}: never reported saved; gate '
          'closed; restart reads OFF', () async {
        final d = await on();
        final id = d.core.committedState.sharing!.installId;
        d.disk.defaultFault = fault;
        final r = await d.core.turnOff();
        expect(r, isNot(UsageWithdrawalResult.saved));
        if (fault == DiskFault.dirSyncFail ||
            fault == DiskFault.dirSyncEinval) {
          expect(r, UsageWithdrawalResult.appliedUnconfirmed);
          expect(
            d.core.status.withdrawal,
            UsageWithdrawalState.appliedUnconfirmed,
          );
        }
        expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
        d.disk.defaultFault = DiskFault.none;
        await d.boot();
        final s = disk(d);
        expect(s.sharing, isNull);
        expect(s.erasures.single.installId, id);
      });
    }

    test('EINVAL on the directory sync is never a durable commit: the opt-in '
        'gate stays closed', () async {
      final d = Device();
      await d.boot();
      d.disk.defaultFault = DiskFault.dirSyncEinval;
      final r = await d.core.optIn();
      expect(r.turnedOn, isFalse);
      expect(d.core.collectionAuthorized(UsageRoute.register), isFalse);
      d.serverUp();
      await d.core.runDue();
      expect(d.network.sent, isEmpty);
    });
  });

  group('A-36 / H1-1: an interrupted or uncertain opt-in never activates', () {
    for (final cp in [
      DiskFault.crashCP1,
      DiskFault.crashCP2,
      DiskFault.crashCP3,
    ]) {
      test(
        'A-36 ${cp.name}: OFF after restart; no identity; no erasure '
        'entry for the never-committed ID; it never appears in a request',
        () async {
          final d = Device();
          await d.boot();
          d.disk.faults.add(cp);
          final optIn = d.core.optIn();
          await pump();
          d.serverUp();
          await d.boot();
          expect(d.core.committedState.sharing, isNull);
          expect(d.core.committedState.erasures, isEmpty);
          await d.core.runDue();
          await d.core.resume();
          expect(d.network.sent, isEmpty);
          expect(d.disk.main, isNull, reason: 'no state file was created');
          optIn.ignore();
        },
      );
    }

    for (final fault in [
      DiskFault.lostAckApplied,
      DiskFault.renameUncertain,
      DiskFault.dirSyncFail,
      DiskFault.dirSyncEinval,
    ]) {
      test(
        'opt-in ${fault.name}: the gate never opens — OFF is committed '
        'over the record, and not even a later re-confirmation can open it',
        () async {
          final d = Device();
          await d.boot();
          d.disk.faults.add(fault);
          // The compensating OFF fails too, at first.
          d.disk.faults.add(DiskFault.failCreate);
          final r = await d.core.optIn();
          expect(r.turnedOn, isFalse);
          d.serverUp();
          d.core.record(const PlanStarted());
          await d.core.runDue(); // retries the compensation, never reaffirms ON
          await d.core.runDue();
          expect(d.network.sent, isEmpty);
          expect(d.core.committedState.sharing, isNull);
          await d.boot();
          expect(d.core.committedState.sharing, isNull);
          await d.core.runDue();
          expect(d.network.sent, isEmpty);
        },
      );
    }

    // I2-W1-B (founder-authorized correction, 2026-12-10). The original I-2
    // expectation here was that the record "resumes only after a confirmed
    // commit in the new process" (R-I2-1). A restored ON_UNREGISTERED record
    // can't show that its opt-in was ever confirmed to the person, nor
    // whether its registration reached the server, so it is now never
    // resumed: it becomes a system erasure with its exact credentials, and a
    // new explicit opt-in is needed.
    for (final cp in [DiskFault.crashCP4, DiskFault.crashCP5]) {
      test('I2-W1-B: kill at ${cp.name} of an opt-in — after restart the '
          'record is never resumed; its identity is a pending erasure with '
          'its exact credentials; no collection request', () async {
        final d = Device();
        await d.boot();
        d.disk.faults.add(cp);
        d.core.optIn().ignore();
        await pump();
        final record = decodeUsageState(d.disk.mainPayload!).state!.sharing!;
        d.serverUp();
        await d.boot();
        final s = disk(d);
        expect(s.sharing, isNull);
        final e = s.erasures.single;
        expect(e.installId, record.installId);
        expect(e.installSecret, record.installSecret);
        expect(e.endpoint, record.endpoint);
        expect(e.idCreatedOn, record.idCreatedOn);
        expect(e.reason, UsageErasureReason.system);
        expect(s.notice!.code, UsageNoticeCode.systemOffUnconfirmedOptIn);
        d.core.record(const PlanStarted());
        await d.core.runDue();
        await d.core.resume();
        for (final route in [
          UsageRoute.register,
          UsageRoute.events,
          UsageRoute.access,
        ]) {
          expect(d.network.of(route), isEmpty, reason: route.name);
        }
        expect(
          d.network.of(UsageRoute.erase).single.secret,
          record.installSecret,
        );
      });
    }
  });

  test('A-37: ON_UNREGISTERED, 201, kill during MarkRegistered at CP2 — '
      'restart withdraws that identity; the server erases it', () async {
    final d = await on(registered: false);
    final s0 = d.core.committedState.sharing!;
    final installs = <String, String>{};
    d.serverUp(registered: installs);
    d.disk.faults.add(DiskFault.crashCP2);
    d.core.runDue().ignore();
    await pump();
    expect(installs.containsKey(s0.installId), isTrue);
    d.serverUp(registered: installs);
    await d.boot();
    final s = disk(d);
    expect(s.sharing, isNull);
    expect(s.erasures.single.installId, s0.installId);
    await d.core.runDue();
    expect(installs.containsKey(s0.installId), isFalse);
    expect(disk(d).erasures, isEmpty);
  });

  group('unreadable, corrupt and newer state', () {
    test('A-38: a corrupt state file — OFF, a fresh state committed with the '
        'unreadable notice, no request with any earlier credential', () async {
      final d = await on();
      final old = d.core.committedState.sharing!;
      d.disk.main = const FakeCorrupt();
      d.serverUp(registered: {old.installId: old.installSecret});
      await d.boot();
      final s = disk(d);
      expect(s.sharing, isNull);
      expect(s.erasures, isEmpty);
      expect(s.notice!.code, UsageNoticeCode.unreadable);
      final sentBefore = d.network.sent.length;
      d.core.record(const PlanStarted());
      await d.core.runDue();
      expect(
        d.network.sent
            .skip(sentBefore)
            .where((r) => r.installId == old.installId),
        isEmpty,
      );
      // A new identity never reuses a generation that queued events used.
      expect((await d.core.optIn()).turnedOn, isTrue);
      expect(
        d.core.committedState.sharing!.generation,
        greaterThan(old.generation),
      );
    });

    test(
      'H1-1: a corrupt state file next to a complete temporary file — '
      'every erasure and the identity in it are salvaged as erasures',
      () async {
        final d = Device();
        await d.boot();
        expect((await d.core.optIn()).turnedOn, isTrue);
        await d.core.turnOff();
        expect((await d.core.optIn()).turnedOn, isTrue);
        final pending = d.core.committedState.erasures.single;
        final active = d.core.committedState.sharing!;
        d.disk.tmp = FakeValid(d.disk.mainPayload!);
        d.disk.main = const FakeCorrupt();
        await d.boot();
        final s = disk(d);
        expect(s.sharing, isNull);
        expect(
          {for (final e in s.erasures) e.installId},
          {pending.installId, active.installId},
        );
        expect(s.notice!.code, UsageNoticeCode.unreadable);
      },
    );

    test('A-14 / A-39: io_error at three starts — no write, no deletion, no '
        'credentialed request; then a readable ON resumes only after a '
        'confirmed commit', () async {
      final d = await on();
      final id = d.core.committedState.sharing!.installId;
      final payload = d.disk.mainPayload;
      final commits = d.disk.commits;
      final sent = d.network.sent.length;
      d.disk.readIoError = true;
      for (var i = 0; i < 3; i++) {
        await d.boot();
        expect(d.core.loadState, UsageLoadState.unreadable);
        d.core.record(const PlanStarted());
        await d.core.resume();
        expect(d.core.status.optInBlock, UsageOptInBlock.unreadable);
      }
      expect(d.disk.commits, commits);
      expect(d.disk.mainPayload, payload);
      expect(d.network.sent.length, sent);
      d.disk.readIoError = false;
      await d.core.resume(); // the same process re-reads
      expect(d.core.loadState, UsageLoadState.ok);
      expect(d.core.committedState.sharing!.installId, id);
      expect(d.disk.commits, commits + 1, reason: 're-confirmed before use');
      expect(d.core.collectionAuthorized(UsageRoute.events), isTrue);
    });

    test('a newer format is never overwritten; sharing is OFF in memory and '
        'can\'t be turned on; nothing is sent', () async {
      for (final newer in [(FakeFile main) => main]) {
        final d = Device();
        d.disk.main = newer(const FakeNewer());
        await d.boot();
        expect(d.core.loadState, UsageLoadState.newer);
        expect(d.core.status.optInBlock, UsageOptInBlock.newerFormat);
        expect((await d.core.optIn()).turnedOn, isFalse);
        await d.core.runDue();
        expect(d.disk.commits, 0);
        expect(d.disk.main, isA<FakeNewer>());
        expect(d.network.sent, isEmpty);
      }
      // A valid envelope whose payload format is newer: the same.
      final d = Device();
      d.disk.setMain('{"format":2,"anything":"from a later build"}');
      await d.boot();
      expect(d.core.loadState, UsageLoadState.newer);
      expect(d.disk.commits, 0);
    });

    test('an absent state stays absent: start, resume and producers create no '
        'file and no outbox', () async {
      final d = Device();
      await d.boot();
      await d.core.resume();
      d.core.record(const AppOpened());
      await d.core.runDue();
      expect(d.disk.main, isNull);
      expect(d.disk.commits, 0);
      expect(d.outbox.raw, isNull);
    });
  });

  test('H1-2: a readable ON record after storage trouble resumes collection '
      'only once a commit is confirmed in this process', () async {
    final d = await on();
    d.core.record(const PlanStarted());
    await d.core.flushOutboxWrites();
    d.disk.defaultFault = DiskFault.failSync;
    await d.boot();
    expect(d.core.committedState.sharing, isNotNull);
    expect(d.core.storageSafe, isFalse);
    final n = d.network.of(UsageRoute.events).length;
    await d.core.runDue();
    expect(d.network.of(UsageRoute.events).length, n);
    // The failed re-confirmation left a temporary file: the next start
    // treats it as interrupted and withdraws (fail closed).
    d.disk.defaultFault = DiskFault.none;
    await d.boot();
    expect(disk(d).sharing, isNull);
    expect(disk(d).notice!.code, UsageNoticeCode.systemOffInterrupted);
  });

  test('I2-W1-A overflow: more recoverable credentials than the state can '
      'hold — nothing is written and nothing evicted; erasure proceeds from '
      'memory; the rest is committed in place once enough are confirmed '
      '(I2-W2-A); .tmp and .rtmp are never touched', () async {
    UsageErasureEntry entry(int i) => UsageErasureEntry(
      installId:
          '7c9e6679-7425-40de-944b-e07fc1f90a${i.toString().padLeft(2, '0')}',
      installSecret:
          'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdH${'ABCDEFGHIJ'[i]}A',
      idCreatedOn: '2027-01-01',
      endpoint: endpointB,
      requestedOn: '2027-01-05',
      reason: UsageErasureReason.user,
      attempts: 0,
      rejections: 0,
      firstFailureOn: null,
    );
    final tmpState = UsageCriticalState(
      seq: 5,
      generation: 3,
      sharing: null,
      erasures: [for (var i = 0; i < 8; i++) entry(i)],
      notice: null,
    );
    final rtmpState = UsageCriticalState(
      seq: 6,
      generation: 3,
      sharing: null,
      erasures: [entry(8)],
      notice: null,
    );
    final d = Device();
    d.disk.main = const FakeCorrupt();
    d.disk.tmp = FakeValid(tmpState.encode());
    d.disk.rtmp = FakeValid(rtmpState.encode());
    final tmpBefore = (d.disk.tmp! as FakeValid).payload;
    final rtmpBefore = (d.disk.rtmp! as FakeValid).payload;
    await d.boot();
    // Hold: no write at all; every source intact; opt-in blocked.
    expect(d.disk.commits, 0);
    expect(d.disk.main, isA<FakeCorrupt>());
    expect(d.core.status.optInBlock, UsageOptInBlock.recovering);
    expect(d.core.status.erasures, hasLength(9));
    // The server confirms only entry 0.
    final first = entry(0).installId;
    d.network.responder = (r) => r.installId == first
        ? http(200, {'result': 'erased'})
        : const UsageHttpResult(UsageHttpOutcome.networkError);
    await d.core.runDue();
    expect(d.disk.commits, 0, reason: 'still 9 unresolved before the release');
    await d.core.runDue();
    final s = disk(d);
    expect(
      {for (final e in s.erasures) e.installId},
      {for (var i = 1; i < 9; i++) entry(i).installId},
    );
    for (var i = 1; i < 9; i++) {
      final e = s.erasures.singleWhere(
        (e) => e.installId == entry(i).installId,
      );
      expect(e.installSecret, entry(i).installSecret);
      expect(e.endpoint, endpointB);
    }
    expect(d.disk.recoveryCommits, d.disk.commits);
    expect((d.disk.tmp! as FakeValid).payload, tmpBefore);
    expect((d.disk.rtmp! as FakeValid).payload, rtmpBefore);
    expect(d.core.status.optInBlock, UsageOptInBlock.capacity);
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
