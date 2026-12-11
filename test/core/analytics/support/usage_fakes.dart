import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'package:thirty/core/analytics/usage_identity.dart';
import 'package:thirty/core/analytics/usage_outbox.dart';
import 'package:thirty/core/analytics/usage_sharing.dart';
import 'package:thirty/core/analytics/usage_state_store.dart';
import 'package:thirty/core/analytics/usage_transport.dart';
import 'package:thirty/core/config/telemetry_config.dart';

/// Synthetic endpoints. Never real projects; never contacted.
const endpointA = 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co/functions/v1/usage';
const endpointB = 'https://bbbbbbbbbbbbbbbbbbbb.supabase.co/functions/v1/usage';
const endpointC = 'https://cccccccccccccccccccc.supabase.co/functions/v1/usage';
const policyUrl = 'https://thirty-policy.test.invalid/privacy';
const contact = 'privacy@thirty-contact.test';

TelemetryConfig testConfig({
  String url = endpointA,
  String channel = 'closed_test',
  Set<String> approved = const {endpointA, endpointB},
}) => TelemetryConfig.parse(
  url: url,
  channel: channel,
  privacyPolicyUrl: policyUrl,
  privacyContact: contact,
  authorization: UsageEndpointAuthorization(approved),
);

/// What a commit does on the fake disk — mirroring `UsageStateStore.kt`.
enum DiskFault {
  none,
  failCreate,
  failWrite,
  failWritePartial,
  failSync,

  /// The close after a complete, synced write fails (I2-W2-A).
  failClose,
  failRename,
  renameUncertain,
  dirSyncFail,
  dirSyncEinval,
  lostAckApplied,
  lostAckNotApplied,

  /// Process death at a crash point (`11_…` §2.2): the files stay as a kill
  /// leaves them, and the committing process is dead.
  crashCP1,
  crashCP2,
  crashCP3,
  crashCP4,
  crashCP5,

  /// I2-DUR-1: the durability barrier before an ordinary commit may
  /// truncate a valid `.tmp` fails at one of its steps (`UsageStateStore.kt`
  /// `reconfirmBeforeStaging`). Nothing is written. Where no barrier runs (no
  /// valid `.tmp`, no state file, or an in-place commit), there is no such
  /// step and the commit proceeds.
  barrierOpenFail,
  barrierSyncFail,
  barrierCloseFail,
  barrierDirOpenFail,
  barrierDirSyncFail,
  barrierDirSyncEinval,
}

/// The content of one fake file.
sealed class FakeFile {
  const FakeFile();
}

final class FakeValid extends FakeFile {
  const FakeValid(this.payload);
  final String payload;
}

final class FakeCorrupt extends FakeFile {
  const FakeCorrupt();
}

final class FakeNewer extends FakeFile {
  const FakeNewer();
}

/// A thrown process death; nothing after it runs in that "process".
class SimulatedProcessDeath implements Exception {}

/// The device: a directory with `usage_state_v2` and `usage_state_v2.tmp`,
/// shared by every "process" (engine instance) started on it.
class FakeDisk {
  FakeFile? main;
  FakeFile? tmp;

  /// The recovery staging file `usage_state_v2.rtmp`: written only by an
  /// I2-W1 build; this store only reads it (I2-W2-A).
  FakeFile? rtmp;

  /// How many commits were recovery commits (in place, I2-W2-A).
  int recoveryCommits = 0;

  /// Faults for the next commits, in order; then [defaultFault].
  final faults = Queue<DiskFault>();
  DiskFault defaultFault = DiskFault.none;
  bool readIoError = false;

  /// While set, commits wait for it.
  Completer<void>? commitGate;

  /// Every confirmed-or-not payload that reached `main`, in order.
  final mainHistory = <String>[];
  int commits = 0;
  int reads = 0;

  /// Sets the state file directly, as already durable (test set-up).
  void setMain(String payload) {
    main = FakeValid(payload);
    mainHistory.add(payload);
  }

  /// I2-DUR-1: the operations of ordinary commits, in order:
  /// `barrier:ok`, `barrier:failed:<step>`, `tmp:truncate`.
  final ops = <String>[];

  /// I2-DUR-1 durability model. Files set directly by a test are durable. A
  /// commit that wrote a file without confirming it leaves its last durable
  /// content in [durableView]: what a power loss could leave behind.
  bool mainDurable = true;
  FakeFile? _durableMain;
  bool tmpDurable = true;
  FakeFile? _durableTmp;

  void _putMain(FakeFile f, {required bool durable}) {
    if (!durable && mainDurable) {
      _durableMain = main;
      mainDurable = false;
    }
    main = f;
    if (f case FakeValid(:final payload)) mainHistory.add(payload);
    if (durable) _confirmMain();
  }

  void _confirmMain() {
    mainDurable = true;
    _durableMain = null;
  }

  void _putTmp(FakeFile? f, {required bool durable, FakeFile? durableCopy}) {
    tmp = f;
    tmpDurable = durable;
    _durableTmp = durable ? null : durableCopy;
  }

  /// What the disk would hold after a power loss now: every unconfirmed
  /// write lost (`.rtmp` is never written).
  ({FakeFile? main, FakeFile? tmp, FakeFile? rtmp}) get durableView => (
    main: mainDurable ? main : _durableMain,
    tmp: tmpDurable ? tmp : _durableTmp,
    rtmp: rtmp,
  );

  /// A power loss: the disk becomes its [durableView].
  void powerLoss() {
    final v = durableView;
    main = v.main;
    tmp = v.tmp;
    settle();
  }

  /// Everything on disk is taken as durable (a scenario's starting state).
  void settle() {
    mainDurable = true;
    _durableMain = null;
    tmpDurable = true;
    _durableTmp = null;
  }

  String? get mainPayload => switch (main) {
    FakeValid(:final payload) => payload,
    _ => null,
  };

  FakeProcess process() => FakeProcess(this);
}

/// One process's view of the disk: dies at a crash point.
class FakeProcess implements UsageStateBackend {
  FakeProcess(this.disk);
  final FakeDisk disk;
  final _died = Completer<void>();
  bool _dead = false;

  bool get dead => _dead;
  set dead(bool value) {
    _dead = value;
    if (value && !_died.isCompleted) _died.complete();
  }

  /// Completes when this process dies.
  Future<void> get died => _died.future;

  @override
  Future<UsageStateRead> read() {
    if (dead) return Completer<UsageStateRead>().future;
    disk.reads++;
    if (disk.readIoError) return Future.value(UsageStateRead.ioError);
    (UsageFileStatus, String?) view(FakeFile? f) => switch (f) {
      null => (UsageFileStatus.absent, null),
      FakeValid(:final payload) => (UsageFileStatus.ok, payload),
      FakeCorrupt() => (UsageFileStatus.corrupt, null),
      FakeNewer() => (UsageFileStatus.newer, null),
    };
    final (m, mp) = view(disk.main);
    final (t, tp) = view(disk.tmp);
    final (rc, rp) = view(disk.rtmp);
    return Future.value(
      UsageStateRead(
        main: m,
        mainPayload: mp,
        tmp: t,
        tmpPayload: tp,
        recovery: rc,
        recoveryPayload: rp,
      ),
    );
  }

  @override
  Future<UsageCommitResult> commit(
    String payload, {
    bool recoveryInPlace = false,
  }) async {
    if (dead) return Completer<UsageCommitResult>().future;
    final gate = disk.commitGate;
    if (gate != null) await gate.future;
    if (dead) return Completer<UsageCommitResult>().future;
    final result = await _commit(payload, recoveryInPlace);
    lastStatus = result.status;
    return result;
  }

  /// The outcome of this process's latest answered commit.
  UsageCommitStatus? lastStatus;

  Future<UsageCommitResult> _commit(String payload, bool recoveryInPlace) {
    disk.commits++;
    if (recoveryInPlace) disk.recoveryCommits++;

    if (disk.main is FakeNewer ||
        disk.tmp is FakeNewer ||
        disk.rtmp is FakeNewer) {
      return Future.value(
        const UsageCommitResult(UsageCommitStatus.refusedNewer, 'check'),
      );
    }
    final fault = disk.faults.isEmpty
        ? disk.defaultFault
        : disk.faults.removeFirst();
    UsageCommitResult res(UsageCommitStatus s, String stage) =>
        UsageCommitResult(s, stage);
    Future<UsageCommitResult> die() {
      dead = true;
      return Completer<UsageCommitResult>().future;
    }

    if (recoveryInPlace) return _commitInPlace(payload, fault, res, die);

    // I2-DUR-1: mirrors `UsageStateStore.reconfirmBeforeStaging`. A valid
    // `.tmp` is never truncated before the existing state file has been
    // reconfirmed (fsync of the file, then of its directory).
    if (disk.tmp is FakeValid && disk.main != null) {
      if (disk.main is! FakeValid) {
        disk.ops.add('barrier:failed:invalid_main');
        return Future.value(
          res(UsageCommitStatus.failedBeforeReplace, 'barrier_invalid_main'),
        );
      }
      final failed = switch (fault) {
        DiskFault.barrierOpenFail => 'open',
        DiskFault.barrierSyncFail => 'sync',
        DiskFault.barrierCloseFail => 'close',
        DiskFault.barrierDirOpenFail => 'dir_open',
        DiskFault.barrierDirSyncFail => 'dir_sync',
        DiskFault.barrierDirSyncEinval => 'dir_sync_einval',
        _ => null,
      };
      if (failed != null) {
        disk.ops.add('barrier:failed:$failed');
        return Future.value(
          res(UsageCommitStatus.failedBeforeReplace, 'barrier_$failed'),
        );
      }
      disk.ops.add('barrier:ok');
      disk._confirmMain();
    }

    // Ordinary staging through `.tmp`: opened with O_TRUNC, written, synced,
    // closed, renamed over the state file, then the directory synced.
    void opened() {
      disk.ops.add('tmp:truncate');
      disk._putTmp(disk.tmp, durable: false, durableCopy: const FakeCorrupt());
    }

    void syncedTmp(FakeFile f) => disk._putTmp(f, durable: true);
    void renamed({required bool durable}) {
      disk._putMain(FakeValid(payload), durable: durable);
      if (durable) {
        disk._putTmp(null, durable: true);
      } else {
        // The rename itself may not survive: the synced staging data might.
        disk._putTmp(null, durable: false, durableCopy: FakeValid(payload));
      }
    }

    switch (fault) {
      case DiskFault.none:
      // A barrier fault when no barrier was needed: there is no such step.
      case DiskFault.barrierOpenFail:
      case DiskFault.barrierSyncFail:
      case DiskFault.barrierCloseFail:
      case DiskFault.barrierDirOpenFail:
      case DiskFault.barrierDirSyncFail:
      case DiskFault.barrierDirSyncEinval:
        opened();
        renamed(durable: true);
        return Future.value(res(UsageCommitStatus.confirmed, 'done'));
      case DiskFault.failCreate:
        return Future.value(
          res(UsageCommitStatus.failedBeforeReplace, 'create'),
        );
      case DiskFault.failWrite:
      case DiskFault.failWritePartial:
        opened();
        disk._putTmp(
          const FakeCorrupt(),
          durable: false,
          durableCopy: const FakeCorrupt(),
        );
        return Future.value(
          res(UsageCommitStatus.failedBeforeReplace, 'write'),
        );
      case DiskFault.failSync:
        opened();
        disk._putTmp(
          FakeValid(payload),
          durable: false,
          durableCopy: const FakeCorrupt(),
        );
        return Future.value(res(UsageCommitStatus.failedBeforeReplace, 'sync'));
      case DiskFault.failClose:
        opened();
        syncedTmp(FakeValid(payload));
        return Future.value(
          res(UsageCommitStatus.failedBeforeReplace, 'close'),
        );
      case DiskFault.failRename:
        opened();
        syncedTmp(FakeValid(payload));
        return Future.value(
          res(UsageCommitStatus.failedBeforeReplace, 'rename'),
        );
      case DiskFault.renameUncertain:
        opened();
        renamed(durable: false);
        return Future.value(res(UsageCommitStatus.uncertain, 'rename'));
      case DiskFault.dirSyncFail:
        opened();
        renamed(durable: false);
        return Future.value(
          res(UsageCommitStatus.appliedUnconfirmed, 'dir_sync'),
        );
      case DiskFault.dirSyncEinval:
        opened();
        renamed(durable: false);
        return Future.value(
          res(UsageCommitStatus.appliedUnconfirmed, 'dir_sync_einval'),
        );
      case DiskFault.lostAckApplied:
        opened();
        renamed(durable: false);
        return Future.value(res(UsageCommitStatus.uncertain, 'lost_ack'));
      case DiskFault.lostAckNotApplied:
        opened();
        syncedTmp(FakeValid(payload));
        return Future.value(res(UsageCommitStatus.uncertain, 'lost_ack'));
      case DiskFault.crashCP1:
        return die();
      case DiskFault.crashCP2:
        opened();
        disk._putTmp(
          const FakeCorrupt(),
          durable: false,
          durableCopy: const FakeCorrupt(),
        );
        return die();
      case DiskFault.crashCP3:
        opened();
        syncedTmp(FakeValid(payload));
        return die();
      case DiskFault.crashCP4:
        opened();
        renamed(durable: false);
        return die();
      case DiskFault.crashCP5:
        opened();
        renamed(durable: true);
        dead = true;
        return Future.value(res(UsageCommitStatus.confirmed, 'done'));
    }
  }

  /// I2-W2-A: mirrors `UsageStateStore.commitInPlace` — the payload goes
  /// straight into the state file (`open(O_TRUNC)`, write, sync, close, then
  /// the directory sync). `.tmp` and `.rtmp` are never touched. There is no
  /// rename: a rename fault stands for the step in its place, the close after
  /// the complete write (the outcome is not known). There is no barrier
  /// either: a barrier fault has no step here.
  ///
  /// Durability (I2-DUR-1 model): the data is durable once the file sync
  /// succeeded, but its directory entry only if the directory sync succeeded
  /// or the state file already existed durably.
  Future<UsageCommitResult> _commitInPlace(
    String payload,
    DiskFault fault,
    UsageCommitResult Function(UsageCommitStatus, String) res,
    Future<UsageCommitResult> Function() die,
  ) {
    Future<UsageCommitResult> answer(UsageCommitStatus s, String stage) =>
        Future.value(res(s, stage));
    final existedDurably = disk.main != null && disk.mainDurable;
    void written({required bool fileSynced, bool dirSynced = false}) =>
        disk._putMain(
          FakeValid(payload),
          durable: fileSynced && (dirSynced || existedDurably),
        );
    switch (fault) {
      case DiskFault.none:
      case DiskFault.barrierOpenFail:
      case DiskFault.barrierSyncFail:
      case DiskFault.barrierCloseFail:
      case DiskFault.barrierDirOpenFail:
      case DiskFault.barrierDirSyncFail:
      case DiskFault.barrierDirSyncEinval:
        written(fileSynced: true, dirSynced: true);
        return answer(UsageCommitStatus.confirmed, 'done');
      case DiskFault.failCreate:
        return answer(UsageCommitStatus.failedBeforeReplace, 'inplace_create');
      case DiskFault.failWrite:
      case DiskFault.failWritePartial:
        // Truncated, then a short write: no complete envelope.
        disk._putMain(const FakeCorrupt(), durable: false);
        return answer(UsageCommitStatus.failedBeforeReplace, 'inplace_write');
      case DiskFault.failSync:
        written(fileSynced: false);
        return answer(UsageCommitStatus.uncertain, 'inplace_sync');
      case DiskFault.failClose:
      case DiskFault.failRename:
      case DiskFault.renameUncertain:
        written(fileSynced: true);
        return answer(UsageCommitStatus.uncertain, 'inplace_close');
      case DiskFault.dirSyncFail:
        written(fileSynced: true);
        return answer(UsageCommitStatus.appliedUnconfirmed, 'dir_sync');
      case DiskFault.dirSyncEinval:
        written(fileSynced: true);
        return answer(UsageCommitStatus.appliedUnconfirmed, 'dir_sync_einval');
      case DiskFault.lostAckApplied:
        written(fileSynced: false);
        return answer(UsageCommitStatus.uncertain, 'lost_ack');
      case DiskFault.lostAckNotApplied:
        return answer(UsageCommitStatus.uncertain, 'lost_ack');
      case DiskFault.crashCP1:
        return die();
      case DiskFault.crashCP2:
        // Killed after the truncation, mid-write.
        disk._putMain(const FakeCorrupt(), durable: false);
        return die();
      case DiskFault.crashCP3:
      case DiskFault.crashCP4:
        // Killed after the complete, synced write, before the directory sync.
        written(fileSynced: true);
        return die();
      case DiskFault.crashCP5:
        written(fileSynced: true, dirSynced: true);
        dead = true;
        return answer(UsageCommitStatus.confirmed, 'done');
    }
  }
}

/// The outbox's SharedPreferences value, shared across processes.
class FakeOutboxDisk {
  String? raw;
  bool failSaves = false;

  /// Saves are held (never land) — a write lost with its process.
  bool loseSaves = false;
  int saves = 0;

  UsageOutboxData get data => UsageOutboxData.decode(raw);

  FakeOutboxStore store(FakeProcess process) => FakeOutboxStore(this, process);
}

class FakeOutboxStore implements UsageOutboxStore {
  FakeOutboxStore(this.disk, this.process);
  final FakeOutboxDisk disk;
  final FakeProcess process;

  @override
  UsageOutboxData load() => UsageOutboxData.decode(disk.raw);

  @override
  Future<bool> save(UsageOutboxData data) {
    if (process.dead || disk.loseSaves) return Completer<bool>().future;
    if (disk.failSaves) return Future.value(false);
    disk.saves++;
    disk.raw = data.events.isEmpty && data.marks.generation == 0
        ? null
        : data.encode();
    return Future.value(true);
  }
}

/// One request the core handed to the transport.
class SentRequest {
  SentRequest(this.endpoint, this.route, this.body);
  final String endpoint;
  final UsageRoute route;
  final Map<String, Object?> body;

  String? get installId => body['install_id'] as String?;
  String? get secret => body['install_secret'] as String?;
  List<Map<String, Object?>> get events => [
    for (final e in (body['events'] as List? ?? const []))
      e as Map<String, Object?>,
  ];

  @override
  String toString() => '${route.name}->${endpoint.substring(8, 12)}';
}

typedef Responder = FutureOr<UsageHttpResult> Function(SentRequest request);

/// The network. Every request is recorded only if its launch re-check
/// passes at the moment of sending, as the real transport does.
class FakeNetwork {
  final sent = <SentRequest>[];
  int cancelled = 0;

  /// Answers; by default the server is unreachable.
  Responder responder = (_) =>
      const UsageHttpResult(UsageHttpOutcome.networkError);

  /// When set, requests wait for [release].
  bool hold = false;

  /// Called synchronously as a request is handed to the transport — right
  /// after the core's launch decision, before the body is written.
  void Function(UsageRoute route)? onLaunch;

  /// Called synchronously when a request's body is actually sent.
  void Function(SentRequest request)? onSent;
  final _held = <(SentRequest, Completer<UsageHttpResult>)>[];

  FakeTransport transport(FakeProcess process) => FakeTransport(this, process);

  int get heldCount => _held.length;

  /// Completes the oldest held request with [result] (or the responder's).
  Future<void> release([UsageHttpResult? result]) async {
    final (req, c) = _held.removeAt(0);
    c.complete(result ?? await responder(req));
    await pump();
  }

  List<SentRequest> of(UsageRoute route) => [
    for (final s in sent)
      if (s.route == route) s,
  ];
}

class FakeTransport implements UsageTransport {
  FakeTransport(this.network, this.process);
  final FakeNetwork network;
  final FakeProcess process;

  @override
  Future<UsageHttpResult> post(
    UsageEndpoint endpoint,
    UsageRoute route,
    Map<String, Object?> body, {
    required bool Function() stillAuthorized,
  }) async {
    if (process.dead) return Completer<UsageHttpResult>().future;
    network.onLaunch?.call(route);
    // The real transport connects first, then re-checks right before the
    // body: one microtask stands in for the connection.
    await Future<void>.value();
    if (process.dead) return Completer<UsageHttpResult>().future;
    if (!stillAuthorized()) {
      network.cancelled++;
      return const UsageHttpResult(UsageHttpOutcome.cancelled);
    }
    final req = SentRequest(endpoint.value, route, Map.of(body));
    network.sent.add(req);
    network.onSent?.call(req);
    if (network.hold) {
      final c = Completer<UsageHttpResult>();
      network._held.add((req, c));
      final r = await c.future;
      if (process.dead) return Completer<UsageHttpResult>().future;
      return r;
    }
    final r = await network.responder(req);
    if (process.dead) return Completer<UsageHttpResult>().future;
    return r;
  }
}

/// Deterministic identities: valid shapes, seeded.
class SeededIds implements UsageIdentitySource {
  SeededIds([int seed = 1]) : _r = Random(seed);
  final Random _r;
  Uint8List _bytes(int n) =>
      Uint8List.fromList([for (var i = 0; i < n; i++) _r.nextInt(256)]);
  @override
  String newInstallId() => usageUuidV4(_bytes(16));
  @override
  String newInstallSecret() => usageBase64UrlNoPad(_bytes(32));
  @override
  String newEventId() => usageUuidV4(_bytes(16));
}

class FakeClock {
  FakeClock([DateTime? start]) : now = start ?? DateTime(2027, 1, 10, 9);
  DateTime now;
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

/// Lets every pending microtask and zero-delay future run.
Future<void> pump([int rounds = 20]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// One phone: the disk, the outbox, the network and the clock, and the
/// engine of the current "process".
class Device {
  Device({TelemetryConfig? config, int seed = 1})
    : config = config ?? testConfig(),
      ids = SeededIds(seed);

  final disk = FakeDisk();
  final outbox = FakeOutboxDisk();
  final network = FakeNetwork();
  final clock = FakeClock();
  final SeededIds ids;
  TelemetryConfig config;
  late FakeProcess process;
  late UsageSharing core;

  /// Starts a new process (the previous one, if any, is killed).
  Future<UsageSharing> boot({TelemetryConfig? config}) async {
    if (config != null) this.config = config;
    kill();
    process = disk.process();
    core = UsageSharing(
      backend: process,
      outbox: outbox.store(process),
      transport: network.transport(process),
      config: this.config,
      ids: ids,
      clock: clock.call,
    );
    await Future.any([core.start(), process.died]);
    await pump();
    return core;
  }

  bool _booted = false;

  void kill() {
    if (_booted) process.dead = true;
    _booted = true;
  }

  /// A server that answers like the accepted protocol.
  void serverUp({Map<String, String>? registered, bool eraseNotFound = false}) {
    final installs = registered ?? <String, String>{};
    network.responder = (r) {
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
          if (installs[r.installId] != r.secret) {
            return const UsageHttpResult(
              UsageHttpOutcome.response,
              status: 401,
            );
          }
          return UsageHttpResult(
            UsageHttpOutcome.response,
            status: 200,
            json: {
              'status': 'ok',
              'accepted': r.events.length,
              'duplicates': 0,
              'rejected': 0,
            },
          );
        case UsageRoute.erase:
          final existed = installs.remove(r.installId) != null;
          return UsageHttpResult(
            UsageHttpOutcome.response,
            status: 200,
            json: {
              'result': existed && !eraseNotFound ? 'erased' : 'not_found',
            },
          );
        case UsageRoute.access:
          return const UsageHttpResult(UsageHttpOutcome.response, status: 401);
      }
    };
  }

  void serverDown() =>
      network.responder = (_) =>
          const UsageHttpResult(UsageHttpOutcome.networkError);
}

UsageHttpResult http(
  int status, [
  Map<String, Object?>? json,
  Duration? retryAfter,
]) => UsageHttpResult(
  UsageHttpOutcome.response,
  status: status,
  json: json,
  retryAfter: retryAfter,
);
