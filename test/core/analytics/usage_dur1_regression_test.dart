import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_state_store.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';
import 'usage_w2_regression_test.dart' as w2;

/// I2-DUR-1 (GPT-6 independent review of I2-W2, 2026-12-11): R-W2-1.
///
/// A readable, checksum-valid state file is not proof that it is durable.
/// After an in-place recovery whose file or directory sync failed, the next
/// process reads a complete state file beside a `.tmp` that may still be
/// the **last durable** copy of an unresolved credential. No ordinary commit
/// may open that `.tmp` with `O_TRUNC` until the state file has been
/// reconfirmed (`UsageStateStore.reconfirmBeforeStaging`, mirrored by the
/// fake): every failure of that barrier refuses the commit, writes nothing,
/// confirms nothing.
///
/// Two views are checked: what a fresh process recovers now
/// ([w2.recoverableNow]), and what it would recover after a power loss now
/// ([FakeDisk.durableView]).
///
/// Replacement-only: b45b90de's fake has no barrier or durability model.
/// The byte-identical comparison is the native probe (A-52).

Set<w2.Cred> recoverableAfterPowerLoss(FakeDisk disk) {
  final v = disk.durableView;
  final copy = FakeDisk()
    ..main = v.main
    ..tmp = v.tmp
    ..rtmp = v.rtmp;
  return w2.recoverableNow(copy);
}

void expectKept(FakeDisk disk, Set<w2.Cred> creds, String at) {
  final now = w2.recoverableNow(disk);
  final durable = recoverableAfterPowerLoss(disk);
  for (final c in creds) {
    expect(now.contains(c), isTrue, reason: '$at: ${c.id} not recoverable');
    expect(
      durable.contains(c),
      isTrue,
      reason: '$at: ${c.id} would be lost by a power loss',
    );
  }
}

const barrierFaults = [
  DiskFault.barrierOpenFail,
  DiskFault.barrierSyncFail,
  DiskFault.barrierCloseFail,
  DiskFault.barrierDirOpenFail,
  DiskFault.barrierDirSyncFail,
  DiskFault.barrierDirSyncEinval,
];

/// A corrupt state file and a `.tmp` that is the only copy of [k]; the
/// in-place recovery ends with [fault]; then a restart (a new process).
Future<Device> unconfirmedRecovery(
  UsageCriticalState k,
  DiskFault fault, {
  bool absentMain = false,
  UsageCriticalState? rtmp,
}) async {
  final d = Device();
  d.disk.main = absentMain ? null : const FakeCorrupt();
  d.disk.tmp = FakeValid(k.encode());
  if (rtmp != null) d.disk.rtmp = FakeValid(rtmp.encode());
  d.disk.faults.add(fault);
  await d.boot();
  expect(d.process.lastStatus, isNot(UsageCommitStatus.confirmed));
  // The state file is complete and readable: the restart reads it as valid.
  expect(d.disk.main, isA<FakeValid>());
  await d.boot();
  expect(d.core.loadState, UsageLoadState.ok);
  expect(d.core.storageSafe, isFalse);
  return d;
}

void expectNothingCollected(Device d) {
  for (final route in [
    UsageRoute.register,
    UsageRoute.events,
    UsageRoute.access,
  ]) {
    expect(d.core.collectionAuthorized(route), isFalse);
    expect(d.network.of(route), isEmpty);
  }
}

void main() {
  final k = w2.state([1, 2], sharingSeed: 3);
  final creds = w2.credsOf(k);

  group('DUR-1-A: complete recovery write, failed file fsync, restart', () {
    for (final barrier in barrierFaults) {
      test('opt-in after the restart: ${barrier.name} refuses it before '
          '.tmp is touched; K kept exactly; then a successful barrier '
          'precedes the truncation', () async {
        final d = await unconfirmedRecovery(k, DiskFault.failSync);
        expect(d.disk.mainDurable, isFalse);
        expectKept(d.disk, creds, 'before the ordinary write');
        final tmpBefore = d.disk.tmp;
        final opsBefore = d.disk.ops.length;
        d.disk.faults.add(barrier);
        final r = await d.core.optIn();
        expect(r.turnedOn, isFalse);
        expect(d.process.lastStatus, UsageCommitStatus.failedBeforeReplace);
        final ops = d.disk.ops.sublist(opsBefore);
        expect(ops, hasLength(1));
        expect(ops.single, startsWith('barrier:failed:'));
        expect(d.disk.tmp, same(tmpBefore));
        expect(d.core.storageSafe, isFalse);
        expectNothingCollected(d);
        expectKept(d.disk, creds, 'after the failed barrier');
        // A power loss now: K comes back from `.tmp`, exactly.
        d.disk.powerLoss();
        await d.boot();
        expectKept(d.disk, creds, 'after a power loss');
        expect(w2.credsOf(w2.onDisk(d)), containsAll(creds));
      });
    }

    test('the barrier succeeds: it runs before the truncation of .tmp, the '
        'state file is then durable, and opt-in is saved', () async {
      final d = await unconfirmedRecovery(k, DiskFault.failSync);
      final opsBefore = d.disk.ops.length;
      final r = await d.core.optIn();
      expect(r.turnedOn, isTrue);
      expect(d.disk.ops.sublist(opsBefore), ['barrier:ok', 'tmp:truncate']);
      expectKept(d.disk, creds, 'after the opt-in');
    });
  });

  group('DUR-1-B: directory durability not confirmed', () {
    for (final recovery in [DiskFault.dirSyncFail, DiskFault.dirSyncEinval]) {
      for (final barrier in [
        DiskFault.barrierDirSyncFail,
        DiskFault.barrierDirSyncEinval,
      ]) {
        test('recovery ${recovery.name}, restart, ordinary write with '
            '${barrier.name}: refused, .tmp untouched, K kept', () async {
          final d = await unconfirmedRecovery(k, recovery);
          final tmpBefore = d.disk.tmp;
          d.disk.faults.add(barrier);
          expect((await d.core.optIn()).turnedOn, isFalse);
          expect(d.disk.ops.last, startsWith('barrier:failed:dir_sync'));
          expect(d.disk.ops, isNot(contains('tmp:truncate')));
          expect(d.disk.tmp, same(tmpBefore));
          expectKept(d.disk, creds, 'after ${barrier.name}');
          expectNothingCollected(d);
        });
      }
    }

    test('a newly created state file whose directory entry was never '
        'confirmed: no ordinary write consumes .tmp before the barrier '
        'succeeds; a power loss loses nothing', () async {
      final r = w2.state([7]);
      final all = {...creds, ...w2.credsOf(r)};
      final d = await unconfirmedRecovery(
        k,
        DiskFault.dirSyncFail,
        absentMain: true,
        rtmp: r,
      );
      expect(d.disk.mainDurable, isFalse, reason: 'its directory entry');
      expectKept(d.disk, all, 'after the restart');
      final tmpBefore = d.disk.tmp;
      for (final barrier in [
        DiskFault.barrierDirSyncFail,
        DiskFault.barrierDirSyncEinval,
      ]) {
        d.disk.faults.add(barrier);
        expect((await d.core.optIn()).turnedOn, isFalse);
        expect(d.disk.tmp, same(tmpBefore));
        expectKept(d.disk, all, 'after ${barrier.name}');
      }
      expect(d.disk.ops, isNot(contains('tmp:truncate')));
      expect((await d.core.optIn()).turnedOn, isTrue);
      expect(d.disk.mainDurable, isTrue);
      expectKept(d.disk, all, 'after the successful barrier');
    });
  });

  group('DUR-1-C: neither ordinary-write entry point bypasses the barrier', () {
    test('explicit opt-in', () async {
      final d = await unconfirmedRecovery(k, DiskFault.failSync);
      final tmpBefore = d.disk.tmp;
      d.disk.faults.add(DiskFault.barrierSyncFail);
      expect((await d.core.optIn()).turnedOn, isFalse);
      expect(d.disk.ops.last, 'barrier:failed:sync');
      expect(d.disk.tmp, same(tmpBefore));
    });

    test('pending-erasure bookkeeping (a failed erasure attempt is '
        'recorded): every bookkeeping commit is refused; .tmp untouched; '
        'erasure itself still proceeds', () async {
      final d = await unconfirmedRecovery(k, DiskFault.failSync);
      final tmpBefore = d.disk.tmp;
      final opsBefore = d.disk.ops.length;
      d.disk.defaultFault = DiskFault.barrierSyncFail;
      final commitsBefore = d.disk.commits;
      await d.core.runDue();
      expect(d.disk.commits, greaterThan(commitsBefore));
      expect(d.network.of(UsageRoute.erase), isNotEmpty);
      final ops = d.disk.ops.sublist(opsBefore);
      expect(ops, isNotEmpty);
      expect(ops.every((o) => o == 'barrier:failed:sync'), isTrue);
      expect(d.disk.tmp, same(tmpBefore));
      expectKept(d.disk, creds, 'after bookkeeping');
      expectNothingCollected(d);
    });

    test('removal after a server-confirmed erasure', () async {
      final d = await unconfirmedRecovery(k, DiskFault.failSync);
      final tmpBefore = d.disk.tmp;
      d.disk.defaultFault = DiskFault.barrierDirSyncEinval;
      w2.exactServer(d, creds);
      await d.core.runDue();
      expect(d.disk.ops, isNot(contains('tmp:truncate')));
      expect(d.disk.tmp, same(tmpBefore));
      // The server answered; removal waits for a confirmed commit.
      expect(w2.credsOf(w2.onDisk(d)), containsAll(creds));
    });
  });

  test('DUR-1-D: barrier failures across three restarts — credentials '
      'exact, nothing collected, never reported durable; then the barrier '
      'succeeds and erasure completes with the exact credentials', () async {
    final d = await unconfirmedRecovery(k, DiskFault.failSync);
    final tmpBefore = d.disk.tmp;
    for (final barrier in [
      DiskFault.barrierOpenFail,
      DiskFault.barrierDirSyncEinval,
      DiskFault.barrierCloseFail,
    ]) {
      d.disk.defaultFault = barrier;
      await d.boot();
      await d.core.runDue();
      expect((await d.core.optIn()).turnedOn, isFalse);
      expect(d.process.lastStatus, UsageCommitStatus.failedBeforeReplace);
      expect(d.core.storageSafe, isFalse);
      expect(d.disk.ops, isNot(contains('tmp:truncate')));
      expect(d.disk.tmp, same(tmpBefore));
      expectKept(d.disk, creds, 'after restart with ${barrier.name}');
      expectNothingCollected(d);
      d.clock.advance(const Duration(days: 1));
    }
    d.disk.defaultFault = DiskFault.none;
    await d.boot();
    await w2.expectErasedExactly(d, creds);
    expect(d.disk.ops, contains('barrier:ok'));
    final firstTruncate = d.disk.ops.indexOf('tmp:truncate');
    expect(d.disk.ops.indexOf('barrier:ok'), lessThan(firstTruncate));
  });

  group('DUR-1-E: normal cases need no barrier, or pass it', () {
    test('a clean first installation opts in with no barrier', () async {
      final d = Device();
      await d.boot();
      d.serverUp();
      expect((await d.core.optIn()).turnedOn, isTrue);
      expect(d.disk.ops.where((o) => o.startsWith('barrier')), isEmpty);
      await d.core.runDue();
      expect(d.core.committedState.sharing!.phase, UsageSharingPhase.on);
    });

    test('a confirmed registered ON restarts, re-confirms with an ordinary '
        'commit (no leftover .tmp, no barrier) and collects', () async {
      final d = Device();
      await d.boot();
      d.serverUp();
      expect((await d.core.optIn()).turnedOn, isTrue);
      await d.core.runDue();
      final opsBefore = d.disk.ops.length;
      await d.boot();
      expect(d.core.storageSafe, isTrue);
      expect(
        d.disk.ops.sublist(opsBefore).where((o) => o.startsWith('barrier')),
        isEmpty,
      );
      expect(d.core.collectionAuthorized(UsageRoute.events), isTrue);
    });

    test('an ON record beside an interrupted .tmp is withdrawn after a '
        'successful barrier (H1-1)', () async {
      final d = Device();
      await d.boot();
      d.serverUp();
      expect((await d.core.optIn()).turnedOn, isTrue);
      await d.core.runDue();
      final id = d.core.committedState.sharing!.installId;
      d.disk.tmp = FakeValid(d.disk.mainPayload!);
      await d.boot();
      expect(d.core.committedState.sharing, isNull);
      expect(
        d.core.committedState.erasures.map((e) => e.installId),
        contains(id),
      );
      expect(d.disk.ops.sublist(d.disk.ops.length - 2), [
        'barrier:ok',
        'tmp:truncate',
      ]);
    });

    test(
      'an unconfirmed opt-in (ON_UNREGISTERED) beside an interrupted '
      '.tmp is still withdrawn; a barrier failure keeps the withdrawal '
      'pending and never registers (W1-B itself: W1 regression tests)',
      () async {
        final d = Device();
        await d.boot();
        expect((await d.core.optIn()).turnedOn, isTrue);
        final s = d.core.committedState.sharing!;
        expect(s.phase, UsageSharingPhase.onUnregistered);
        d.disk.tmp = FakeValid(d.disk.mainPayload!);
        d.disk.faults.add(DiskFault.barrierSyncFail);
        await d.boot();
        expect(d.core.committedState.sharing, isNull);
        expect(d.core.collectionAuthorized(UsageRoute.register), isFalse);
        expect(
          d.core.status.erasures.map((e) => e.installId),
          contains(s.installId),
        );
      },
    );
  });
}
