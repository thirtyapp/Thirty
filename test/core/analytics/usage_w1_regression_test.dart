import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_event.dart';
import 'package:thirty/core/analytics/usage_identity.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';

/// I2-W1 regression tests (GPT-6 G-2 HOLD, 2026-12-10).
///
/// This file uses only test APIs that exist in both the original I-2
/// candidate (`6543aca5`) and the replacement, so the very same bytes run
/// against both: the original is expected to fail the W1-A and W1-B cases,
/// the replacement to pass them.
///
/// - **W1-A:** a corrupt state file beside a complete, valid `.tmp` that is
///   the **only** copy of unresolved erasure credentials. Recovery must never
///   destroy that copy before a durable replacement contains it.
/// - **W1-B:** a restored ON_UNREGISTERED record whose opt-in can't be shown
///   to have been confirmed must never activate after restart.

Uint8List _bytes(int seed, int n) => Uint8List.fromList([
  for (var i = 0; i < n; i++) (seed * 31 + i * 7) & 0xff,
]);

UsageErasureEntry erasure(int seed, {String endpoint = endpointB}) =>
    UsageErasureEntry(
      installId: usageUuidV4(_bytes(seed, 16)),
      installSecret: usageBase64UrlNoPad(_bytes(seed + 100, 32)),
      idCreatedOn: '2027-01-0${1 + seed % 8}',
      endpoint: endpoint,
      requestedOn: '2027-01-09',
      reason: UsageErasureReason.user,
      attempts: seed % 3,
      rejections: 0,
      firstFailureOn: null,
    );

UsageSharingRecord sharingRecord(int seed, int generation) =>
    UsageSharingRecord(
      phase: UsageSharingPhase.on,
      consentVersion: 2,
      consentedOn: '2027-01-02',
      idCreatedOn: '2027-01-02',
      endpoint: endpointA,
      installId: usageUuidV4(_bytes(seed, 16)),
      installSecret: usageBase64UrlNoPad(_bytes(seed + 100, 32)),
      generation: generation,
    );

/// A valid state: [erasureCount] pending erasures, and an active identity
/// when [withSharing].
UsageCriticalState recoverable({
  int erasureCount = 1,
  bool withSharing = false,
}) => UsageCriticalState(
  seq: 40,
  generation: 6,
  sharing: withSharing ? sharingRecord(90, 6) : null,
  erasures: [for (var i = 0; i < erasureCount; i++) erasure(i + 1)],
  notice: null,
);

/// Every credential a state holds: ID → (key, endpoint).
Map<String, (String, String)> credentials(UsageCriticalState s) => {
  for (final e in s.erasures) e.installId: (e.installSecret, e.endpoint),
  if (s.sharing case final sh?) sh.installId: (sh.installSecret, sh.endpoint),
};

UsageCriticalState onDisk(Device d) =>
    decodeUsageState(d.disk.mainPayload!).state!;

/// The device: an unreadable state file, and a complete valid `.tmp` that is
/// the only copy of [state]'s credentials.
Device soleCopy(UsageCriticalState state) {
  final d = Device();
  d.disk.main = const FakeCorrupt();
  d.disk.tmp = FakeValid(state.encode());
  return d;
}

/// Every credential of [expected] is in the final committed state, exactly,
/// as a pending erasure.
void expectPreserved(Device d, UsageCriticalState expected) {
  final now = credentials(onDisk(d));
  for (final MapEntry(key: id, value: cred) in credentials(expected).entries) {
    expect(now[id], cred, reason: 'credential $id lost or altered');
  }
  expect(onDisk(d).sharing, isNull);
}

void main() {
  group(
    'W1-A: the only valid copy of erasure credentials survives recovery',
    () {
      for (final fault in [
        DiskFault.failCreate,
        DiskFault.failWrite,
        DiskFault.failWritePartial,
        DiskFault.failSync,
        DiskFault.failRename,
        DiskFault.renameUncertain,
        DiskFault.dirSyncFail,
        DiskFault.dirSyncEinval,
        DiskFault.lostAckApplied,
        DiskFault.lostAckNotApplied,
      ]) {
        test('recovery commit ${fault.name}, then restart: every credential '
            'is still recovered exactly', () async {
          final state = recoverable(erasureCount: 3, withSharing: true);
          final d = soleCopy(state);
          d.disk.faults.add(fault);
          await d.boot();
          expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
          expect(d.core.collectionAuthorized(UsageRoute.register), isFalse);
          await d.boot();
          await d.core.runDue();
          expectPreserved(d, state);
        });
      }

      for (final cp in [
        DiskFault.crashCP1,
        DiskFault.crashCP2,
        DiskFault.crashCP3,
        DiskFault.crashCP4,
        DiskFault.crashCP5,
      ]) {
        test('recovery killed at ${cp.name}, then restart: every credential is '
            'still recovered exactly', () async {
          final state = recoverable(erasureCount: 2);
          final d = soleCopy(state);
          d.disk.faults.add(cp);
          await d.boot();
          await d.boot();
          expectPreserved(d, state);
        });
      }

      test('repeated interruptions — partial write, kill at CP2, kill at CP3, '
          'failed sync — across four restarts, then a durable OFF holding '
          'every credential; no opt-in or collection before it', () async {
        final state = recoverable(erasureCount: 4, withSharing: true);
        final d = soleCopy(state);
        for (final fault in [
          DiskFault.failWritePartial,
          DiskFault.crashCP2,
          DiskFault.crashCP3,
          DiskFault.failSync,
        ]) {
          // I2-W2 adaptation (disclosed): with in-place recovery, a kill at
          // CP3 leaves a complete, synced state file holding every
          // credential, so the durable OFF can be reached before this loop
          // ends. Opt-in is blocked while the process started from an
          // unreadable state file; once it starts from a valid one, that file
          // must already hold every credential exactly.
          final startedUnreadable = d.disk.main is! FakeValid;
          d.disk.faults.add(fault);
          await d.boot();
          expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
          if (fault == DiskFault.failWritePartial ||
              fault == DiskFault.failSync) {
            if (startedUnreadable) {
              // Recovery not yet durable: storage safety is not re-established.
              expect(d.core.status.optInBlock, isNotNull);
              expect((await d.core.optIn()).turnedOn, isFalse);
            } else {
              // I2-DUR-1: a readable state file is not proof of durability.
              // Opt-in would truncate `.tmp` — here still a durable copy of
              // every credential — so it may proceed only once the barrier
              // has reconfirmed the state file; a failed barrier refuses it
              // and leaves `.tmp` untouched.
              expectPreserved(d, state);
              final tmpBefore = d.disk.tmp;
              d.disk.faults.addFirst(DiskFault.barrierDirSyncEinval);
              expect((await d.core.optIn()).turnedOn, isFalse);
              expect(d.disk.ops.last, 'barrier:failed:dir_sync_einval');
              expect(d.disk.tmp, same(tmpBefore));
              expect(d.core.collectionAuthorized(UsageRoute.register), isFalse);
            }
          }
        }
        await d.boot();
        expectPreserved(d, state);
        expect(onDisk(d).notice!.code, UsageNoticeCode.unreadable);
        expect(d.network.sent, isEmpty);
      });

      test('the preserved credentials are then used for erasure, exactly, and '
          'each entry leaves only on the server\'s confirmation', () async {
        final state = recoverable(erasureCount: 2, withSharing: true);
        final installs = {
          for (final MapEntry(:key, :value) in credentials(state).entries)
            key: value.$1,
        };
        final d = soleCopy(state);
        d.disk.faults.add(DiskFault.failWritePartial);
        await d.boot();
        await d.boot();
        d.serverUp(registered: installs);
        await d.core.runDue();
        final erases = d.network.of(UsageRoute.erase);
        for (final MapEntry(key: id, value: cred) in credentials(
          state,
        ).entries) {
          final r = erases.singleWhere((e) => e.installId == id);
          expect(r.secret, cred.$1);
          expect(r.endpoint, cred.$2);
        }
        expect(installs, isEmpty);
        expect(onDisk(d).erasures, isEmpty);
        for (final route in [
          UsageRoute.register,
          UsageRoute.events,
          UsageRoute.access,
        ]) {
          expect(d.network.of(route), isEmpty);
        }
      });

      test('capacity boundary: 7 erasures and an active identity (8 '
          'credentials) are all preserved; none is evicted; opt-in stays '
          'blocked by capacity', () async {
        final state = recoverable(erasureCount: 7, withSharing: true);
        final d = soleCopy(state);
        d.disk.faults.add(DiskFault.failWritePartial);
        await d.boot();
        await d.boot();
        expectPreserved(d, state);
        expect(onDisk(d).erasures, hasLength(usageErasureCapacity));
        expect((await d.core.optIn()).turnedOn, isFalse);
      });

      test('a newer-format temporary file beside a corrupt state: refused, '
          'nothing written, nothing destroyed', () async {
        final d = Device();
        d.disk.main = const FakeCorrupt();
        d.disk.tmp = const FakeNewer();
        await d.boot();
        await d.core.runDue();
        expect(d.core.loadState, UsageLoadState.newer);
        expect(d.disk.commits, 0);
        expect(d.disk.main, isA<FakeCorrupt>());
        expect(d.disk.tmp, isA<FakeNewer>());
      });
    },
  );

  group('W1-B: a restored, unconfirmed opt-in never activates', () {
    /// No collection request is sent by the current process.
    Future<void> expectNoCollection(Device d) async {
      final before = d.network.sent.length;
      d.core.record(const PlanStarted());
      await d.core.runDue();
      await d.core.resume();
      await d.core.access();
      for (final r in d.network.sent.skip(before)) {
        expect(r.route, UsageRoute.erase, reason: 'only erasure may be sent');
      }
      expect(d.core.collectionAuthorized(UsageRoute.register), isFalse);
    }

    /// Opt-in with [fault], its compensating OFF failing; returns the record
    /// that reached the disk.
    Future<UsageSharingRecord> uncertainOptIn(Device d, DiskFault fault) async {
      await d.boot();
      d.disk.faults
        ..add(fault)
        ..add(DiskFault.failCreate); // the compensating OFF fails
      final r = await d.core.optIn();
      expect(r.turnedOn, isFalse);
      return onDisk(d).sharing!;
    }

    for (final fault in [
      DiskFault.lostAckApplied,
      DiskFault.renameUncertain,
      DiskFault.dirSyncFail,
      DiskFault.dirSyncEinval,
    ]) {
      test('${fault.name} opt-in, failed compensation, immediate restart: no '
          'register, events or access; the identity is a pending erasure '
          'with its exact credentials', () async {
        final d = Device();
        final record = await uncertainOptIn(d, fault);
        d.serverUp();
        await d.boot();
        // Right after the restart: withdrawn, its exact credentials kept.
        final s = onDisk(d);
        expect(s.sharing, isNull);
        final e = s.erasures.singleWhere(
          (e) => e.installId == record.installId,
        );
        expect(e.installSecret, record.installSecret);
        expect(e.endpoint, record.endpoint);
        expect(e.idCreatedOn, record.idCreatedOn);
        await expectNoCollection(d);
        expect(d.outbox.data.events, isEmpty, reason: 'nothing queued');
        // The erasure itself goes out with those exact credentials.
        final erase = d.network.of(UsageRoute.erase).single;
        expect(erase.installId, record.installId);
        expect(erase.secret, record.installSecret);
      });
    }

    for (final cp in [DiskFault.crashCP4, DiskFault.crashCP5]) {
      test('opt-in killed at ${cp.name}, restart: never resumed', () async {
        final d = Device();
        await d.boot();
        d.disk.faults.add(cp);
        d.core.optIn().ignore();
        await pump();
        final record = onDisk(d).sharing!;
        d.serverUp();
        await d.boot();
        expect(onDisk(d).sharing, isNull);
        expect(
          onDisk(d).erasures.map((e) => e.installId),
          contains(record.installId),
        );
        await expectNoCollection(d);
      });
    }

    test('three consecutive restarts without a new opt-in: still never '
        'activated; the erasure stays until the server confirms', () async {
      final d = Device();
      final record = await uncertainOptIn(d, DiskFault.lostAckApplied);
      for (var i = 0; i < 3; i++) {
        await d.boot();
        await expectNoCollection(d);
      }
      expect(onDisk(d).erasures.single.installId, record.installId);
      d.serverUp();
      d.clock.advance(const Duration(minutes: 2)); // past the erase back-off
      await d.core.runDue();
      expect(onDisk(d).erasures, isEmpty);
      expect(onDisk(d).sharing, isNull);
    });

    test(
      'a registration that reached the server before the restart: the '
      'restored identity is not resumed, and its erasure deletes the row',
      () async {
        final d = Device();
        await d.boot();
        final installs = <String, String>{};
        expect((await d.core.optIn()).turnedOn, isTrue);
        final record = d.core.committedState.sharing!;
        d.network.responder = (r) {
          if (r.route == UsageRoute.register) {
            installs[r.installId!] = r.secret!;
          }
          return const UsageHttpResult(UsageHttpOutcome.networkError);
        };
        await d.core.runDue();
        expect(installs.containsKey(record.installId), isTrue);
        d.serverUp(registered: installs);
        await d.boot();
        await expectNoCollection(d);
        expect(installs.containsKey(record.installId), isFalse);
        expect(onDisk(d).sharing, isNull);
      },
    );

    test('a late completion from the previous process can\'t reactivate '
        'sharing, and a new explicit opt-in follows the normal path', () async {
      final d = Device();
      await d.boot();
      expect((await d.core.optIn()).turnedOn, isTrue);
      final old = d.core.committedState.sharing!;
      d.network.hold = true;
      d.core.runDue().ignore();
      await pump();
      expect(d.network.heldCount, 1);
      await d.boot();
      d.network.hold = false;
      d.serverUp();
      await d.network.release();
      await d.core.runDue();
      expect(onDisk(d).sharing, isNull);
      final registers = d.network.of(UsageRoute.register).length;
      expect((await d.core.optIn()).turnedOn, isTrue);
      final fresh = d.core.committedState.sharing!;
      expect(fresh.installId, isNot(old.installId));
      await d.core.runDue();
      final newRegisters = d.network.of(UsageRoute.register).skip(registers);
      expect(newRegisters.map((r) => r.installId).toSet(), {fresh.installId});
      expect(d.core.committedState.sharing!.phase, UsageSharingPhase.on);
    });

    test('capacity: 7 pending erasures and a restored ON_UNREGISTERED identity '
        'become 8 erasures; nothing is evicted; opt-in is blocked', () async {
      final d = Device();
      await d.boot();
      for (var i = 0; i < 7; i++) {
        expect((await d.core.optIn()).turnedOn, isTrue);
        await d.core.turnOff();
      }
      expect((await d.core.optIn()).turnedOn, isTrue);
      final ids = {
        for (final e in d.core.committedState.erasures) e.installId,
        d.core.committedState.sharing!.installId,
      };
      await d.boot();
      expect({for (final e in onDisk(d).erasures) e.installId}, ids);
      expect(onDisk(d).erasures, hasLength(usageErasureCapacity));
      expect((await d.core.optIn()).turnedOn, isFalse);
    });

    test(
      'a confirmed, registered ON state still resumes after restart',
      () async {
        final d = Device();
        await d.boot();
        d.serverUp();
        expect((await d.core.optIn()).turnedOn, isTrue);
        await d.core.runDue();
        expect(d.core.committedState.sharing!.phase, UsageSharingPhase.on);
        final sent = d.network.of(UsageRoute.events).length;
        await d.boot();
        d.core.record(const PlanStarted());
        await d.core.flushOutboxWrites();
        await d.core.runDue();
        expect(d.network.of(UsageRoute.events).length, sent + 1);
        expect(onDisk(d).sharing!.phase, UsageSharingPhase.on);
      },
    );

    test(
      'a withdrawn identity never becomes active again over restarts',
      () async {
        final d = Device();
        final record = await uncertainOptIn(d, DiskFault.lostAckApplied);
        for (var i = 0; i < 3; i++) {
          await d.boot();
          d.serverUp();
          await d.core.runDue();
        }
        for (final p in d.disk.mainHistory.skip(1)) {
          final s = decodeUsageState(p).state;
          if (s?.sharing?.installId == record.installId) {
            expect(
              s!.sharing!.phase,
              UsageSharingPhase.onUnregistered,
              reason: 'only the original uncertain write itself',
            );
          }
        }
        final last = onDisk(d);
        expect(last.sharing, isNull);
        for (final route in [UsageRoute.register, UsageRoute.events]) {
          expect(
            d.network.of(route).where((r) => r.installId == record.installId),
            isEmpty,
          );
        }
      },
    );
  });
}
