import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty/core/analytics/usage_event.dart';
import 'package:thirty/core/analytics/usage_identity.dart';
import 'package:thirty/core/analytics/usage_state.dart';
import 'package:thirty/core/analytics/usage_state_store.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

import 'support/usage_fakes.dart';

/// A-42 and A-49 (`11_…` §2.2), with the I-2 mandate's H1 invariants:
/// deterministic randomized interleavings of server answers (201, 200, 409,
/// 401, 403, 503, timeouts, held and late completions), toggles, storage
/// faults, crash points and restarts.
///
/// Seeds are fixed: sequence `i` uses `Random(baseSeed + i)`. A failure names
/// its seed and the step log, so it reproduces exactly.

const a42BaseSeed = 420000;
const a42Sequences = 10000;
const a49BaseSeed = 490000;
const a49Sequences = 1500;

/// One credential, exactly: ID, key, endpoint and creation date (I2-W2-A).
typedef Cred = (String id, String secret, String endpoint, String createdOn);

Set<Cred> credsOfState(UsageCriticalState s) => {
  for (final e in s.erasures)
    (e.installId, e.installSecret, e.endpoint, e.idCreatedOn),
  if (s.sharing case final sh?)
    (sh.installId, sh.installSecret, sh.endpoint, sh.idCreatedOn),
};

UsageCriticalState? _decoded(FakeFile? f) =>
    f is FakeValid ? decodeUsageState(f.payload).state : null;

/// What the world observed, to check the invariants against.
class Observer {
  Observer(this.d, {int seed = 0}) : _synth = Random(seed ^ 0x5a5a5a) {
    final inner = d.network.responder;
    d.network.responder = (r) => answer(r, inner);
    d.network.onSent = checkAtSend;
  }

  final Device d;
  final log = <String>[];

  /// Identities withdrawn by a tap in the current process. A process killed
  /// before its withdrawal wrote anything may read ON again (R-H1-1, A-31),
  /// so this is cleared at each restart.
  final withdrawnThisProcess = <String>{};

  /// Identities whose withdrawal reached the disk: never usable again.
  final withdrawnOnDisk = <String>{};

  /// Identities for which the server sent a confirming erase answer.
  final confirmedErase = <String>{};

  /// I2-W1-B: identities found as ON_UNREGISTERED on disk at a restart, with
  /// the disk-history index at that moment. None may ever be collected for,
  /// nor become the sharing identity of a later commit.
  final restoredUnregistered = <String, int>{};

  /// I2-W1-A / I2-W2-A: the exact credentials whose only valid copies were
  /// staging files (`.tmp`, `.rtmp` or both) when the state file was
  /// corrupted or removed. None may be lost without a confirmed erasure.
  final mustKeep = <Cred>{};

  /// I2-W2-A coverage: which recovery sources were injected.
  final variants = <String>{};

  /// I2-W2-A: the commit count when a fault was armed for an overflow
  /// hold's release commit (the next commit of that process).
  int? releaseArmedAt;
  bool releaseInterrupted = false;

  /// Disk-history indices at which the state file was corrupted on purpose.
  final corruptedAt = <int>{};
  final installs = <String, String>{};
  String mode = 'down';
  int optIns = 0;
  final violations = <String>[];

  UsageCriticalState? get onDisk {
    final p = d.disk.mainPayload;
    return p == null ? null : decodeUsageState(p).state;
  }

  void violate(String what) => violations.add('$what\n  log: ${log.join(' ')}');

  /// Invariants checked at the moment each request's body is sent.
  void checkAtSend(SentRequest r) {
    if (r.route != UsageRoute.erase) {
      final s = onDisk?.sharing;
      if (d.process.lastStatus != UsageCommitStatus.confirmed) {
        violate('collection request ${r.route.name} with uncertain storage');
      }
      if (s == null || s.installId != r.installId) {
        violate('${r.route.name} for an identity not committed as sharing');
      }
      if (r.route == UsageRoute.events && s?.phase != UsageSharingPhase.on) {
        violate('events for an identity not committed as on');
      }
      if (withdrawnThisProcess.contains(r.installId)) {
        violate('${r.route.name} after that identity was withdrawn');
      }
      if (withdrawnOnDisk.contains(r.installId)) {
        violate('${r.route.name} after that withdrawal reached the disk');
      }
      if (restoredUnregistered.containsKey(r.installId)) {
        violate('${r.route.name} for a restored, unconfirmed opt-in');
      }
    }
  }

  /// Every exact credential a valid fake file holds.
  static Set<Cred> credsOf(FakeFile? f) {
    final s = _decoded(f);
    return s == null ? {} : credsOfState(s);
  }

  /// The credentials a fresh process would recover from the disk as it is
  /// now (the start-up precedence): a valid state file is authoritative; an
  /// unreadable one — or a missing one beside a valid `.rtmp` — is rebuilt
  /// from every valid staging file.
  Set<Cred> recoverableNow() =>
      _recoverable(d.disk.main, d.disk.tmp, d.disk.rtmp);

  /// I2-DUR-1: what a fresh process would recover after a power loss now —
  /// every write not yet confirmed durable lost ([FakeDisk.durableView]).
  Set<Cred> recoverableAfterPowerLoss() {
    final v = d.disk.durableView;
    return _recoverable(v.main, v.tmp, v.rtmp);
  }

  static Set<Cred> _recoverable(FakeFile? m, FakeFile? t, FakeFile? r) {
    final main = _decoded(m);
    if (main != null) return credsOfState(main);
    if (m != null || _decoded(r) != null) {
      return {...credsOf(t), ...credsOf(r)};
    }
    return {};
  }

  /// I2-DUR-1 coverage: a new process started on a readable but unconfirmed
  /// state file while protected credentials were still unresolved — the
  /// R-W2-1 precondition.
  bool unconfirmedOverSource = false;

  /// Synthetic credentials come from their own generator — the device's
  /// identities use `Random(seed)` — and never reuse an ID already seen:
  /// two different credentials never share an ID.
  final Random _synth;
  final _usedIds = <String>{};

  /// A fresh synthetic credential, as a pending erasure to an approved
  /// endpoint.
  UsageErasureEntry synthetic(Random rnd) {
    Uint8List b(int n) =>
        Uint8List.fromList([for (var i = 0; i < n; i++) _synth.nextInt(256)]);
    for (final f in [d.disk.main, d.disk.tmp, d.disk.rtmp]) {
      _usedIds.addAll(credsOf(f).map((c) => c.$1));
    }
    var id = usageUuidV4(b(16));
    while (!_usedIds.add(id)) {
      id = usageUuidV4(b(16));
    }
    return UsageErasureEntry(
      installId: id,
      installSecret: usageBase64UrlNoPad(b(32)),
      idCreatedOn: '2027-01-0${1 + rnd.nextInt(8)}',
      endpoint: rnd.nextBool() ? endpointA : endpointB,
      requestedOn: '2027-01-09',
      reason: UsageErasureReason.user,
      attempts: 0,
      rejections: 0,
      firstFailureOn: null,
    );
  }

  /// A restart: records what W1-A and W1-B must protect, and sometimes
  /// corrupts (or removes) the state file while staging files hold the only
  /// valid copies (I2-W2-A): `.tmp` only, `.rtmp` only, disjoint credentials
  /// in both, or more than fit (an overflow hold, with a fault armed for
  /// its release commit).
  void beforeRestart(Random rnd, {required bool mayCorrupt}) {
    final armed = releaseArmedAt;
    if (armed != null && d.disk.commits > armed) releaseInterrupted = true;
    releaseArmedAt = null;
    checkKept('restart');
    final sh = onDisk?.sharing;
    if (d.disk.main is FakeValid &&
        sh != null &&
        sh.phase == UsageSharingPhase.onUnregistered) {
      restoredUnregistered.putIfAbsent(
        sh.installId,
        () => d.disk.mainHistory.length,
      );
    }
    final main = onDisk;
    // An unconfirmed state file is itself the scenario under test (I2-DUR-1):
    // never overwritten by a new injection.
    if (!mayCorrupt || main == null || !d.disk.mainDurable) return;
    if (rnd.nextInt(2) != 0) return;
    final payload = (d.disk.main! as FakeValid).payload;
    UsageCriticalState only(List<UsageErasureEntry> erasures) =>
        UsageCriticalState(
          seq: main.seq,
          generation: main.generation,
          sharing: null,
          erasures: erasures,
          notice: null,
        );
    final variant = const ['tmp', 'rtmp', 'both', 'overflow'][rnd.nextInt(4)];
    switch (variant) {
      case 'tmp':
        // A complete `.tmp` equal to the state: what a kill at CP3 of a
        // re-confirming commit leaves behind.
        if (d.disk.tmp is! FakeValid) d.disk.tmp = FakeValid(payload);
        d.disk.main = const FakeCorrupt();
      case 'rtmp':
        // Counterexample A: the only valid copy is `.rtmp`, beside a
        // corrupt or a missing state file.
        d.disk.rtmp = FakeValid(payload);
        d.disk.tmp = rnd.nextBool() ? null : const FakeCorrupt();
        d.disk.main = rnd.nextBool() ? null : const FakeCorrupt();
        if (d.disk.main == null) variants.add('rtmp-absent-main');
      case 'both':
        final room = usageErasureCapacity - credsOfState(main).length;
        final k = room >= 1 ? 1 + rnd.nextInt(room) : 1;
        d.disk.tmp = FakeValid(payload);
        d.disk.rtmp = FakeValid(
          only([for (var i = 0; i < k; i++) synthetic(rnd)]).encode(),
        );
        d.disk.main = const FakeCorrupt();
      default:
        // Counterexample B: more credentials than fit, across both files.
        final base = [
          ...main.erasures,
          if (main.sharing case final s?)
            s.toErasure(UsageErasureReason.system, '2027-01-10'),
        ];
        while (base.length < usageErasureCapacity) {
          base.add(synthetic(rnd));
        }
        d.disk.tmp = FakeValid(only(base).encode());
        d.disk.rtmp = FakeValid(
          only([
            for (var i = 0; i < 1 + rnd.nextInt(2); i++) synthetic(rnd),
          ]).encode(),
        );
        d.disk.main = const FakeCorrupt();
        // The next commit of this process is the hold's release.
        d.disk.faults.clear();
        final faults = [
          for (final f in DiskFault.values)
            if (f != DiskFault.none) f,
        ];
        d.disk.faults.add(faults[rnd.nextInt(faults.length)]);
        releaseArmedAt = d.disk.commits;
    }
    variants.add(variant);
    // The injected scenario is the disk as it stands (durable).
    d.disk.settle();
    if ((variant == 'tmp' || variant == 'both') && rnd.nextBool()) {
      // I2-DUR-1 (R-W2-1): the recovery write completes but isn't confirmed
      // durable, then the first ordinary write meets a failing barrier.
      const unconfirmed = [
        DiskFault.failSync,
        DiskFault.dirSyncFail,
        DiskFault.dirSyncEinval,
        DiskFault.lostAckApplied,
        DiskFault.crashCP3,
      ];
      const barrier = [
        DiskFault.barrierOpenFail,
        DiskFault.barrierSyncFail,
        DiskFault.barrierCloseFail,
        DiskFault.barrierDirOpenFail,
        DiskFault.barrierDirSyncFail,
        DiskFault.barrierDirSyncEinval,
      ];
      d.disk.faults.clear();
      if (rnd.nextBool()) {
        d.disk.faults
          ..add(unconfirmed[rnd.nextInt(unconfirmed.length)])
          ..add(barrier[rnd.nextInt(barrier.length)]);
        log.add('arm:dur');
      } else {
        // The exact R-W2-1 window: the written state file stays unconfirmed
        // (its data sync failed), the process is killed at its next commit,
        // and the next process's first ordinary write truncates `.tmp` and is
        // then interrupted — safe only if the barrier made the state file
        // durable first.
        const interrupting = [
          DiskFault.failWrite,
          DiskFault.failWritePartial,
          DiskFault.failSync,
          DiskFault.crashCP2,
        ];
        d.disk.faults
          ..add(rnd.nextBool() ? DiskFault.failSync : DiskFault.lostAckApplied)
          ..add(DiskFault.crashCP1)
          ..add(interrupting[rnd.nextInt(interrupting.length)]);
        log.add('arm:dur-restart');
      }
    }
    mustKeep.addAll(credsOf(d.disk.tmp));
    mustKeep.addAll(credsOf(d.disk.rtmp));
    corruptedAt.add(d.disk.mainHistory.length);
    log.add('corrupt:$variant');
  }

  /// W1-A / W2-A: every protected credential is still recoverable exactly —
  /// as a fresh process would read the disk now — or was confirmed erased.
  void checkKept(String at) {
    final recoverable = recoverableNow();
    final durable = recoverableAfterPowerLoss();
    if (at == 'restart' &&
        !d.disk.mainDurable &&
        mustKeep.any((c) => !confirmedErase.contains(c.$1)) &&
        d.disk.main is FakeValid) {
      unconfirmedOverSource = true;
    }
    for (final c in mustKeep) {
      if (!durable.contains(c) && !confirmedErase.contains(c.$1)) {
        violate(
          'a protected credential would be lost by a power loss ($at): '
          '${c.$1}; ops ${d.disk.ops.reversed.take(4).toList()}',
        );
        return;
      }
      if (!recoverable.contains(c) && !confirmedErase.contains(c.$1)) {
        String kind(FakeFile? f) => switch (f) {
          null => 'absent',
          FakeValid() => _decoded(f) == null ? 'invalid' : 'valid',
          FakeCorrupt() => 'corrupt',
          FakeNewer() => 'newer',
        };
        violate(
          'a credential whose only copy was a staging file was lost ($at): '
          '${c.$1}; main ${kind(d.disk.main)}, tmp ${kind(d.disk.tmp)}, '
          'rtmp ${kind(d.disk.rtmp)}',
        );
        return;
      }
    }
  }

  UsageHttpResult answer(SentRequest r, Responder _) {
    UsageHttpResult http(int status, [Map<String, Object?>? json]) =>
        UsageHttpResult(UsageHttpOutcome.response, status: status, json: json);
    switch (mode) {
      case 'down':
        return const UsageHttpResult(UsageHttpOutcome.networkError);
      case 'paused':
        return r.route == UsageRoute.erase
            ? _erase(r)
            : http(503, {'status': 'ingest_paused'});
      case 'reject':
        return r.route == UsageRoute.erase ? http(403) : http(409);
      case 'forget':
        if (r.route == UsageRoute.events) return http(401);
        return _proper(r);
      default:
        return _proper(r);
    }
  }

  UsageHttpResult _erase(SentRequest r) {
    final existed = installs.remove(r.installId) != null;
    confirmedErase.add(r.installId!);
    return UsageHttpResult(
      UsageHttpOutcome.response,
      status: 200,
      json: {'result': existed ? 'erased' : 'not_found'},
    );
  }

  UsageHttpResult _proper(SentRequest r) {
    switch (r.route) {
      case UsageRoute.register:
        final prior = installs[r.installId];
        if (prior == null) {
          installs[r.installId!] = r.secret!;
          return const UsageHttpResult(
            UsageHttpOutcome.response,
            status: 201,
            json: {'result': 'registered'},
          );
        }
        return prior == r.secret
            ? const UsageHttpResult(
                UsageHttpOutcome.response,
                status: 200,
                json: {'result': 'already_registered'},
              )
            : const UsageHttpResult(UsageHttpOutcome.response, status: 409);
      case UsageRoute.events:
        return installs[r.installId] == r.secret
            ? UsageHttpResult(
                UsageHttpOutcome.response,
                status: 200,
                json: {
                  'status': 'ok',
                  'accepted': r.events.length,
                  'duplicates': 0,
                  'rejected': 0,
                },
              )
            : const UsageHttpResult(UsageHttpOutcome.response, status: 401);
      case UsageRoute.erase:
        return _erase(r);
      case UsageRoute.access:
        return const UsageHttpResult(UsageHttpOutcome.response, status: 429);
    }
  }

  /// Invariants over the whole disk history.
  void checkHistory() {
    final sentIds = {for (final r in d.network.sent) r.installId};
    final seenAsSharing = <String>{};
    final retired = <String>{};
    UsageCriticalState? prev;
    for (final (index, p) in d.disk.mainHistory.indexed) {
      // A deliberate corruption breaks the chain: the next valid state is a
      // recovery (checked by checkKept), not a successor of the last one.
      if (corruptedAt.contains(index)) prev = null;
      final s = decodeUsageState(p).state;
      if (s == null) {
        violate('an invalid state was committed');
        continue;
      }
      if (s.erasures.length > usageErasureCapacity) {
        violate('capacity exceeded');
      }
      if (s.sharing != null && s.erasures.length >= usageErasureCapacity) {
        violate('no slot left for the active identity');
      }
      final sh = s.sharing;
      if (sh != null) {
        // Invariant 1: no identity is resurrected after its withdrawal
        // reached the disk; a new identity is new.
        if (retired.contains(sh.installId)) {
          violate('identity resurrected after its withdrawal was on disk');
        }
        if (prev?.sharing?.installId != sh.installId &&
            seenAsSharing.contains(sh.installId)) {
          violate('an old identity came back');
        }
        seenAsSharing.add(sh.installId);
        // I2-W1-B: a restored, unconfirmed opt-in never becomes the sharing
        // identity of any later commit.
        final restoredAt = restoredUnregistered[sh.installId];
        if (restoredAt != null && index >= restoredAt) {
          violate('a restored, unconfirmed opt-in was reactivated');
        }
      }
      if (prev != null) {
        final psh = prev.sharing;
        if (psh != null && sh?.installId != psh.installId) {
          retired.add(psh.installId);
        }
        // Invariant 3: an erasure entry leaves only on a confirmed answer.
        final now = {for (final e in s.erasures) e.installId};
        for (final e in prev.erasures) {
          if (!now.contains(e.installId) &&
              !confirmedErase.contains(e.installId)) {
            violate('erasure entry dropped without confirmation');
          }
        }
        // Every identity that ever left the phone keeps its erasure until
        // confirmed. (An unconfirmed opt-in's record, never sent anywhere,
        // is replaced by OFF with no erasure: A-36.)
        if (psh != null &&
            sh?.installId != psh.installId &&
            sentIds.contains(psh.installId) &&
            !s.erasures.any((e) => e.installId == psh.installId) &&
            !confirmedErase.contains(psh.installId)) {
          violate('a withdrawn identity lost its erasure');
        }
      }
      prev = s;
    }
  }
}

/// How much each run exercised: proof the properties aren't vacuous.
final coverage = <String, int>{};

void _count(String key, bool hit) {
  if (hit) coverage[key] = (coverage[key] ?? 0) + 1;
}

Future<void> runSequence(int seed, {required bool cyclesOnly}) async {
  final rnd = Random(seed);
  final d = Device(seed: seed);
  final o = Observer(d, seed: seed);
  await d.boot();
  final steps = cyclesOnly ? 30 + rnd.nextInt(31) : 8 + rnd.nextInt(18);
  for (var i = 0; i < steps; i++) {
    final roll = rnd.nextInt(cyclesOnly ? 10 : 20);
    if (cyclesOnly) {
      o.mode = rnd.nextInt(6) == 0 ? 'up' : 'down';
      if (roll < 4) {
        o.log.add('on');
        d.core.optIn().ignore();
      } else if (roll < 8) {
        o.log.add('off');
        final id = d.core.committedState.sharing?.installId;
        if (id != null) o.withdrawnThisProcess.add(id);
        d.core.turnOff().ignore();
      } else if (roll < 9) {
        o.log.add('due');
        d.core.runDue().ignore();
      } else {
        o.log.add('restart');
        o.withdrawnThisProcess.clear();
        o.beforeRestart(rnd, mayCorrupt: false);
        await d.boot();
      }
      await pump(6);
      continue;
    }
    switch (roll) {
      case 0 || 1 || 2:
        o.log.add('on');
        d.core.optIn().ignore();
      case 3 || 4:
        o.log.add('off');
        final id = d.core.committedState.sharing?.installId;
        if (id != null) o.withdrawnThisProcess.add(id);
        d.core.turnOff().ignore();
      case 5 || 6 || 7:
        o.log.add('ev');
        d.core.record(const PlanStarted());
      case 8 || 9 || 10:
        o.log.add('due');
        d.core.runDue().ignore();
      case 11:
        o.mode = const [
          'up',
          'down',
          'paused',
          'reject',
          'forget',
        ][rnd.nextInt(5)];
        o.log.add('mode:${o.mode}');
      case 12:
        final f = DiskFault.values[rnd.nextInt(DiskFault.values.length)];
        o.log.add('fault:${f.name}');
        d.disk.faults.add(f);
      case 13:
        o.log.add('hold');
        d.network.hold = !d.network.hold;
      case 14:
        if (d.network.heldCount > 0) {
          o.log.add('release');
          final answers = <UsageHttpResult?>[
            null,
            const UsageHttpResult(UsageHttpOutcome.networkError),
            const UsageHttpResult(UsageHttpOutcome.response, status: 503),
            const UsageHttpResult(UsageHttpOutcome.response, status: 409),
            const UsageHttpResult(UsageHttpOutcome.response, status: 401),
          ];
          d.network.release(answers[rnd.nextInt(answers.length)]).ignore();
        }
      case 15:
        o.log.add('clock');
        d.clock.advance(Duration(minutes: 1 + rnd.nextInt(60 * 30)));
      case 16:
        o.log.add('resume');
        d.core.resume().ignore();
      case 17 || 18:
        o.log.add('restart');
        d.network.hold = false;
        o.withdrawnThisProcess.clear();
        o.beforeRestart(rnd, mayCorrupt: true);
        await d.boot();
      default:
        o.log.add('access');
        d.core.access().ignore();
    }
    // A system withdrawal the core started counts as withdrawn too.
    final s = o.onDisk;
    for (final e in s?.erasures ?? const <UsageErasureEntry>[]) {
      o.withdrawnOnDisk.add(e.installId);
    }
    await pump(6);
    // Any moment could be a kill: a fresh process must recover them now.
    o.checkKept('step $i');
  }
  final armed = o.releaseArmedAt;
  if (armed != null && d.disk.commits > armed) o.releaseInterrupted = true;
  o.checkHistory();
  o.checkKept('end');
  final routes = {for (final r in d.network.sent) r.route};
  final prefix = cyclesOnly ? 'A-49' : 'A-42';
  _count('$prefix sequences', true);
  _count('$prefix with events sent', routes.contains(UsageRoute.events));
  _count('$prefix with register sent', routes.contains(UsageRoute.register));
  _count('$prefix with erase sent', routes.contains(UsageRoute.erase));
  _count('$prefix with a confirmed erasure', o.confirmedErase.isNotEmpty);
  _count(
    '$prefix with a crash point',
    o.log.any((l) => l.startsWith('fault:crash')),
  );
  _count(
    '$prefix with a storage fault',
    o.log.any((l) => l.startsWith('fault:') && !l.contains('crash')),
  );
  _count('$prefix with a restart', o.log.contains('restart'));
  _count('$prefix with a withdrawal on disk', o.withdrawnOnDisk.isNotEmpty);
  _count('$prefix with a cancelled launch', d.network.cancelled > 0);
  _count(
    '$prefix with a restored unconfirmed opt-in',
    o.restoredUnregistered.isNotEmpty,
  );
  _count('$prefix with a sole-copy corruption', o.mustKeep.isNotEmpty);
  _count('$prefix with a .tmp-only source', o.variants.contains('tmp'));
  _count('$prefix with an .rtmp-only source', o.variants.contains('rtmp'));
  _count(
    '$prefix with a missing state file beside .rtmp',
    o.variants.contains('rtmp-absent-main'),
  );
  _count('$prefix with disjoint sources', o.variants.contains('both'));
  _count('$prefix with an overflow hold', o.variants.contains('overflow'));
  _count('$prefix with an interrupted overflow release', o.releaseInterrupted);
  _count('$prefix with a recovery commit', d.disk.recoveryCommits > 0);
  _count(
    '$prefix with a durability barrier',
    d.disk.ops.contains('barrier:ok'),
  );
  _count(
    '$prefix with a failed durability barrier',
    d.disk.ops.any((o) => o.startsWith('barrier:failed')),
  );
  _count(
    '$prefix with a restart onto an unconfirmed state file',
    o.unconfirmedOverSource,
  );
  _count(
    '$prefix reaching 8 pending',
    d.disk.mainHistory.any(
      (p) => decodeUsageState(p).state!.erasures.length == usageErasureCapacity,
    ),
  );
  if (o.violations.isNotEmpty) {
    fail('seed $seed: ${o.violations.first}');
  }
}

void main() {
  test('A-42: $a42Sequences random interleavings keep every invariant '
      '(seeds $a42BaseSeed…${a42BaseSeed + a42Sequences - 1})', () async {
    for (var i = 0; i < a42Sequences; i++) {
      await runSequence(a42BaseSeed + i, cyclesOnly: false);
    }
    // ignore: avoid_print
    print('A-42 coverage: $coverage');
    expect(coverage['A-42 with events sent'], greaterThan(500));
    expect(coverage['A-42 with a confirmed erasure'], greaterThan(500));
    expect(coverage['A-42 with a crash point'], greaterThan(1000));
    expect(coverage['A-42 with a withdrawal on disk'], greaterThan(1000));
    expect(
      coverage['A-42 with a restored unconfirmed opt-in'],
      greaterThan(300),
    );
    expect(coverage['A-42 with a sole-copy corruption'], greaterThan(500));
    // I2-W2-A: every recovery source, and the interrupted overflow release.
    expect(coverage['A-42 with a .tmp-only source'], greaterThan(200));
    expect(coverage['A-42 with an .rtmp-only source'], greaterThan(200));
    expect(
      coverage['A-42 with a missing state file beside .rtmp'],
      greaterThan(100),
    );
    expect(coverage['A-42 with disjoint sources'], greaterThan(200));
    expect(coverage['A-42 with an overflow hold'], greaterThan(200));
    expect(
      coverage['A-42 with an interrupted overflow release'],
      greaterThan(50),
    );
    // I2-DUR-1: the barrier, its failures, and the unconfirmed state file.
    expect(coverage['A-42 with a durability barrier'], greaterThan(500));
    expect(coverage['A-42 with a failed durability barrier'], greaterThan(50));
    expect(
      coverage['A-42 with a restart onto an unconfirmed state file'],
      greaterThan(50),
    );
  }, timeout: const Timeout(Duration(minutes: 20)));

  test(
    'A-49: $a49Sequences sequences of up to 60 opt-in, withdrawal and '
    'restart steps, mostly offline — the list never exceeds 8 and no '
    'entry is lost (seeds $a49BaseSeed…${a49BaseSeed + a49Sequences - 1})',
    () async {
      for (var i = 0; i < a49Sequences; i++) {
        await runSequence(a49BaseSeed + i, cyclesOnly: true);
      }
      // ignore: avoid_print
      print('A-49 coverage: $coverage');
      expect(coverage['A-49 reaching 8 pending'], greaterThan(100));
      expect(
        coverage['A-49 with a restored unconfirmed opt-in'],
        greaterThan(300),
      );
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
