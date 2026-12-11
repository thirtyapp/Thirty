import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_identity.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_state_store.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';

/// I2-W2-A regression tests (GPT-6 independent review of I2-W1,
/// 2026-12-11).
///
/// This file uses only test APIs that exist in both the I2-W1 candidate
/// (`6cd20990`) and the replacement, so the very same bytes run against both,
/// each with its own fake store.
///
/// **The invariant:** at every modeled fault or crash boundary, every
/// unresolved credential that was recoverable before the operation stays
/// recoverable from a valid persisted source — as a fresh process would read
/// the disk — or is resolved by a valid terminal server answer.
///
/// I2-W1 read credentials from both `.tmp` and `.rtmp`, then staged every
/// recovery commit through `.rtmp` (opened with `O_TRUNC`): a valid `.rtmp`
/// that held the only copy could be destroyed before a durable replacement
/// contained it — at the first recovery commit (counterexample A) or at the
/// release of an overflow hold (counterexample B).

Uint8List _bytes(int seed, int n) => Uint8List.fromList([
  for (var i = 0; i < n; i++) (seed * 37 + i * 11 + 5) & 0xff,
]);

/// One credential: exactly what its erasure needs.
typedef Cred = ({String id, String secret, String endpoint, String createdOn});

UsageErasureEntry erasure(int seed, {String endpoint = endpointB}) =>
    UsageErasureEntry(
      installId: usageUuidV4(_bytes(seed, 16)),
      installSecret: usageBase64UrlNoPad(_bytes(seed + 101, 32)),
      idCreatedOn: '2027-01-0${1 + seed % 8}',
      endpoint: endpoint,
      requestedOn: '2027-01-09',
      reason: UsageErasureReason.user,
      attempts: seed % 3,
      rejections: 0,
      firstFailureOn: null,
    );

UsageSharingRecord sharing(int seed, int generation) => UsageSharingRecord(
  phase: UsageSharingPhase.on,
  consentVersion: 2,
  consentedOn: '2027-01-02',
  idCreatedOn: '2027-01-02',
  endpoint: endpointA,
  installId: usageUuidV4(_bytes(seed, 16)),
  installSecret: usageBase64UrlNoPad(_bytes(seed + 101, 32)),
  generation: generation,
);

/// A valid state holding the erasures [seeds] and, with [sharingSeed], an
/// active identity.
UsageCriticalState state(List<int> seeds, {int? sharingSeed, int seq = 30}) =>
    UsageCriticalState(
      seq: seq,
      generation: 5,
      sharing: sharingSeed == null ? null : sharing(sharingSeed, 5),
      erasures: [for (final s in seeds) erasure(s)],
      notice: null,
    );

Set<Cred> credsOf(UsageCriticalState s) => {
  for (final e in s.erasures)
    (
      id: e.installId,
      secret: e.installSecret,
      endpoint: e.endpoint,
      createdOn: e.idCreatedOn,
    ),
  if (s.sharing case final sh?)
    (
      id: sh.installId,
      secret: sh.installSecret,
      endpoint: sh.endpoint,
      createdOn: sh.idCreatedOn,
    ),
};

UsageCriticalState? _decoded(FakeFile? f) =>
    f is FakeValid ? decodeUsageState(f.payload).state : null;

Set<Cred> _credsIn(FakeFile? f) {
  final s = _decoded(f);
  return s == null ? {} : credsOf(s);
}

/// The credentials a fresh process would recover from the disk as it is now:
/// the start-up precedence of both candidates. A valid state file is
/// authoritative; an unreadable one — or a missing one beside a valid
/// `.rtmp` — is rebuilt from every valid staging file.
Set<Cred> recoverableNow(FakeDisk disk) {
  final main = _decoded(disk.main);
  if (main != null) return credsOf(main);
  if (disk.main != null || _decoded(disk.rtmp) != null) {
    return {..._credsIn(disk.tmp), ..._credsIn(disk.rtmp)};
  }
  return {};
}

void expectRecoverable(
  FakeDisk disk,
  Set<Cred> required, {
  Set<String> resolved = const {},
  required String at,
}) {
  final now = recoverableNow(disk);
  for (final c in required) {
    if (resolved.contains(c.id)) continue;
    expect(
      now.contains(c),
      isTrue,
      reason: '$at: credential ${c.id} is no longer recoverable exactly',
    );
  }
}

UsageCriticalState onDisk(Device d) =>
    decodeUsageState(d.disk.mainPayload!).state!;

/// `runDue`, which also ends if the process dies at a crash point.
Future<void> due(Device d) async {
  await Future.any([d.core.runDue(), d.process.died]);
  await pump();
}

/// While recovery isn't durable: no collection, and no opt-in.
Future<void> expectBlocked(Device d) async {
  expect(d.core.collectionAuthorized(UsageRoute.events), isFalse);
  expect(d.core.collectionAuthorized(UsageRoute.register), isFalse);
  expect(d.core.collectionAuthorized(UsageRoute.access), isFalse);
  if (!d.process.dead && d.process.lastStatus != UsageCommitStatus.confirmed) {
    expect(d.core.status.optInBlock, isNotNull);
    expect((await d.core.optIn()).turnedOn, isFalse);
  }
}

/// A server that confirms an erasure only for the exact credential (ID,
/// key, endpoint and creation date) — and answers 403 to anything else.
void exactServer(Device d, Set<Cred> creds) {
  final byId = {for (final c in creds) c.id: c};
  d.network.responder = (r) {
    if (r.route != UsageRoute.erase) return http(401);
    final c = byId[r.installId];
    final exact =
        c != null &&
        r.secret == c.secret &&
        r.endpoint == c.endpoint &&
        r.body['id_created_on'] == c.createdOn;
    return exact ? http(200, {'result': 'erased'}) : http(403);
  };
}

/// Runs the core until every pending erasure is resolved, then checks that
/// each of [creds] was erased with exactly its own credential.
Future<void> expectErasedExactly(Device d, Set<Cred> creds) async {
  exactServer(d, creds);
  for (var i = 0; i < 4; i++) {
    await d.core.runDue();
    d.clock.advance(const Duration(days: 1));
  }
  for (final c in creds) {
    expect(
      d.network
          .of(UsageRoute.erase)
          .any(
            (r) =>
                r.installId == c.id &&
                r.secret == c.secret &&
                r.endpoint == c.endpoint &&
                r.body['id_created_on'] == c.createdOn,
          ),
      isTrue,
      reason: 'no exact erasure request for ${c.id}',
    );
  }
  expect(onDisk(d).erasures, isEmpty);
  expect(onDisk(d).sharing, isNull);
  for (final route in [
    UsageRoute.register,
    UsageRoute.events,
    UsageRoute.access,
  ]) {
    expect(d.network.of(route), isEmpty);
  }
}

/// Every modeled commit fault and crash point shared by both fakes.
const faults = [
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
  DiskFault.crashCP1,
  DiskFault.crashCP2,
  DiskFault.crashCP3,
  DiskFault.crashCP4,
  DiskFault.crashCP5,
];

/// The I2-W1 overflow fixture (`usage_recovery_test.dart`), verbatim.
UsageErasureEntry entry(int i) => UsageErasureEntry(
  installId:
      '7c9e6679-7425-40de-944b-e07fc1f90a${i.toString().padLeft(2, '0')}',
  installSecret: 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdH${'ABCDEFGHIJ'[i]}A',
  idCreatedOn: '2027-01-01',
  endpoint: endpointB,
  requestedOn: '2027-01-05',
  reason: UsageErasureReason.user,
  attempts: 0,
  rejections: 0,
  firstFailureOn: null,
);

Device overflowDevice() {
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
  return d;
}

Cred credOf(UsageErasureEntry e) => (
  id: e.installId,
  secret: e.installSecret,
  endpoint: e.endpoint,
  createdOn: e.idCreatedOn,
);

void main() {
  group('W2-A counterexample A: the sole valid .rtmp survives recovery', () {
    for (final mainFile in ['corrupt', 'absent']) {
      for (final fault in faults) {
        test('$mainFile state file, sole valid .rtmp, recovery ${fault.name}, '
            'restart: every credential kept exactly, then erased', () async {
          final k = state([1, 2], sharingSeed: 3);
          final d = Device();
          d.disk.main = mainFile == 'corrupt' ? const FakeCorrupt() : null;
          d.disk.tmp = mainFile == 'corrupt' ? const FakeCorrupt() : null;
          d.disk.rtmp = FakeValid(k.encode());
          final creds = credsOf(k);
          d.disk.faults.add(fault);
          await d.boot();
          await expectBlocked(d);
          expectRecoverable(d.disk, creds, at: 'after ${fault.name}');
          await d.boot();
          expectRecoverable(d.disk, creds, at: 'after the restart');
          expect(credsOf(onDisk(d)), containsAll(creds));
          await expectErasedExactly(d, creds);
        });
      }
    }
  });

  group('W2-A: two valid staging files with disjoint credentials', () {
    final tmpState = state([11, 12, 13]);
    final rtmpState = state([21, 22], sharingSeed: 23);
    final all = {...credsOf(tmpState), ...credsOf(rtmpState)};

    Device both() {
      final d = Device();
      d.disk.main = const FakeCorrupt();
      d.disk.tmp = FakeValid(tmpState.encode());
      d.disk.rtmp = FakeValid(rtmpState.encode());
      return d;
    }

    test('recovery from both: a durable OFF holding every credential of '
        'both, exactly; then each is erased with its own credential', () async {
      final d = both();
      await d.boot();
      expect(onDisk(d).sharing, isNull);
      expect(credsOf(onDisk(d)), all);
      expect(onDisk(d).notice!.code, UsageNoticeCode.unreadable);
      await expectErasedExactly(d, all);
    });

    for (final fault in faults) {
      test('recovery from both interrupted by ${fault.name}, restart: every '
          'credential of both kept exactly, then erased', () async {
        final d = both();
        d.disk.faults.add(fault);
        await d.boot();
        await expectBlocked(d);
        expectRecoverable(d.disk, all, at: 'after ${fault.name}');
        await d.boot();
        expectRecoverable(d.disk, all, at: 'after the restart');
        expect(credsOf(onDisk(d)), containsAll(all));
        await expectErasedExactly(d, all);
      });
    }
  });

  group('W2-A counterexample B: interrupted overflow release', () {
    final id0 = entry(0).installId;
    final unresolved = {for (var i = 1; i < 9; i++) credOf(entry(i))};

    /// Boots into the hold, lets the server confirm only ID 0, and returns
    /// with the release commit due next.
    Future<Device> heldWithId0Confirmed() async {
      final d = overflowDevice();
      await d.boot();
      expect(d.disk.commits, 0);
      expect(d.core.status.optInBlock, UsageOptInBlock.recovering);
      expect(d.core.status.erasures, hasLength(9));
      d.network.responder = (r) => r.installId == id0
          ? http(200, {'result': 'erased'})
          : const UsageHttpResult(UsageHttpOutcome.networkError);
      await d.core.runDue();
      expect(d.disk.commits, 0, reason: 'still 9 unresolved before release');
      return d;
    }

    test('the release succeeds: IDs 1–8 durable, ID 8 exactly', () async {
      final d = await heldWithId0Confirmed();
      await d.core.runDue();
      expect(credsOf(onDisk(d)), unresolved);
      expect(onDisk(d).erasures.map((e) => e.installId), isNot(contains(id0)));
      await expectErasedExactly(d, unresolved);
    });

    for (final fault in faults) {
      test('release interrupted by ${fault.name} after the server confirmed '
          'only ID 0, restart: ID 8 kept exactly, then erased', () async {
        final d = await heldWithId0Confirmed();
        d.disk.faults.add(fault);
        await due(d);
        await expectBlocked(d);
        expectRecoverable(
          d.disk,
          unresolved,
          at: 'after the release ${fault.name}',
        );
        await d.boot();
        expectRecoverable(d.disk, unresolved, at: 'after the restart');
        expect(
          recoverableNow(d.disk),
          contains(credOf(entry(8))),
          reason: 'ID 8 was never erased and must not be discarded',
        );
        // ID 0 was erased already; the server confirms it again (the
        // `not_found` path is an I-4 dependency). IDs 1–8 need their own.
        await expectErasedExactly(d, {credOf(entry(0)), ...unresolved});
      });
    }
  });

  test('W2-A repeated recovery interruptions across restarts: every '
      'credential of both sources kept at every boundary; no opt-in, '
      'collection or request before a durable OFF; then erased', () async {
    final tmpState = state([31, 32]);
    final rtmpState = state([41, 42], sharingSeed: 43);
    final all = {...credsOf(tmpState), ...credsOf(rtmpState)};
    final d = Device();
    d.disk.main = const FakeCorrupt();
    d.disk.tmp = FakeValid(tmpState.encode());
    d.disk.rtmp = FakeValid(rtmpState.encode());
    // Every commit not given its own fault below fails too (bookkeeping
    // included), so recovery never becomes durable before the last restart.
    d.disk.defaultFault = DiskFault.failWritePartial;
    for (final fault in [
      DiskFault.failCreate,
      DiskFault.failWritePartial,
      DiskFault.crashCP2,
      DiskFault.failWrite,
      DiskFault.crashCP1,
      DiskFault.lostAckNotApplied,
      DiskFault.failSync,
    ]) {
      d.disk.faults.add(fault);
      await d.boot();
      await expectBlocked(d);
      expectRecoverable(d.disk, all, at: 'after ${fault.name}');
      if (!d.process.dead) {
        // A retry in the same process, interrupted again.
        d.disk.faults.add(DiskFault.failWritePartial);
        await due(d);
        await expectBlocked(d);
        expectRecoverable(d.disk, all, at: 'after a retry of ${fault.name}');
      }
    }
    expect(d.network.sent.every((r) => r.route == UsageRoute.erase), isTrue);
    d.disk.defaultFault = DiskFault.none;
    await d.boot();
    await d.core.runDue();
    expect(credsOf(onDisk(d)), containsAll(all));
    expect(onDisk(d).sharing, isNull);
    expect(d.network.sent.every((r) => r.route == UsageRoute.erase), isTrue);
    await expectErasedExactly(d, all);
  });

  group('W2-A: a newer format anywhere is refused without any write', () {
    for (final newer in ['main', 'tmp', 'rtmp']) {
      test('newer $newer: nothing written, every file untouched', () async {
        final valid = state([51, 52]);
        final d = Device();
        d.disk.main = newer == 'main' ? const FakeNewer() : const FakeCorrupt();
        d.disk.tmp = newer == 'tmp'
            ? const FakeNewer()
            : FakeValid(valid.encode());
        d.disk.rtmp = newer == 'rtmp'
            ? const FakeNewer()
            : FakeValid(state([53]).encode());
        final before = (d.disk.main, d.disk.tmp, d.disk.rtmp);
        await d.boot();
        await d.core.runDue();
        expect(d.core.loadState, UsageLoadState.newer);
        expect(d.disk.commits, 0);
        expect((d.disk.main, d.disk.tmp, d.disk.rtmp), before);
        expect((await d.core.optIn()).turnedOn, isFalse);
        expect(d.disk.commits, 0);
        expect(d.network.sent, isEmpty);
      });
    }
  });

  test('W2-A valid-main precedence: stale staging files beside a valid state '
      'file trigger no recovery; .rtmp is never written; erasure uses the '
      'state file\'s exact credentials', () async {
    final mainState = state([61, 62, 63]);
    final d = Device();
    d.disk.setMain(mainState.encode());
    // Leftovers: a `.tmp` subset (H1-1 evidence) and an `.rtmp` holding a
    // subset plus an entry the server already resolved.
    d.disk.tmp = FakeValid(state([61, 62]).encode());
    final staleRtmp = FakeValid(state([62, 64]).encode());
    d.disk.rtmp = staleRtmp;
    await d.boot();
    expect(d.disk.commits, 0);
    expect(credsOf(d.core.committedState), credsOf(mainState));
    expect(d.core.status.optInBlock, isNot(UsageOptInBlock.recovering));
    await expectErasedExactly(d, credsOf(mainState));
    expect(d.disk.rtmp, same(staleRtmp));
    expect(
      d.network.of(UsageRoute.erase).map((r) => r.installId),
      isNot(contains(erasure(64).installId)),
    );
  });

  test('W2-A uncertain and unconfirmed recovery commits keep both sources '
      'protected; only a confirmed commit ends recovery; later ordinary '
      'commits leave every credential recoverable', () async {
    final tmpState = state([71, 72]);
    final rtmpState = state([81]);
    final all = {...credsOf(tmpState), ...credsOf(rtmpState)};
    final d = Device();
    d.disk.main = const FakeCorrupt();
    d.disk.tmp = FakeValid(tmpState.encode());
    d.disk.rtmp = FakeValid(rtmpState.encode());
    d.disk.faults.add(DiskFault.dirSyncEinval);
    await d.boot();
    expect(d.process.lastStatus, UsageCommitStatus.appliedUnconfirmed);
    await expectBlocked(d);
    expectRecoverable(d.disk, all, at: 'after EINVAL');
    d.disk.faults.addAll([DiskFault.lostAckApplied, DiskFault.renameUncertain]);
    await d.core.runDue();
    await d.core.runDue();
    await expectBlocked(d);
    expectRecoverable(d.disk, all, at: 'after uncertain commits');
    await d.core.runDue();
    expect(d.process.lastStatus, UsageCommitStatus.confirmed);
    expect(d.core.status.optInBlock, isNot(UsageOptInBlock.recovering));
    expect(credsOf(onDisk(d)), containsAll(all));
    // Ordinary bookkeeping commits, interrupted, after recovery ended.
    d.serverDown();
    for (final fault in [
      DiskFault.failWritePartial,
      DiskFault.crashCP2,
      DiskFault.crashCP3,
    ]) {
      d.clock.advance(const Duration(days: 1));
      d.disk.faults.add(fault);
      await due(d);
      expectRecoverable(d.disk, all, at: 'after ordinary ${fault.name}');
      if (d.process.dead) await d.boot();
    }
    await d.boot();
    expectRecoverable(d.disk, all, at: 'after the last restart');
    await expectErasedExactly(d, all);
  });
}
