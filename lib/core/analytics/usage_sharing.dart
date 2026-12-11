import 'dart:async';

import '../config/release_info.dart';
import '../config/telemetry_config.dart';
import 'usage_access.dart';
import 'usage_erase_code.dart';
import 'usage_event.dart';
import 'usage_event_contract.dart';
import 'usage_identity.dart';
import 'usage_outbox.dart';
import 'usage_state.dart';
import 'usage_state_store.dart';
import 'usage_transport.dart';

/// The usage-data sharing core of P1 Option A (`02_…` §3–§4, Revision 2),
/// with the four mandatory H1 corrections of the I-2 mandate:
///
/// - **H1-1** Recovery never destroys the evidence of an interrupted commit
///   before the replacement OFF state, with every recoverable erasure, is
///   confirmed on disk. A repeated crash during recovery finds the same
///   evidence again; an uncertain previous ON state is never restored.
/// - **H1-2** Every collection request — `register`, `events`, `access` — is
///   launched only through [_launchCollection], whose synchronous check
///   ([_authorizeCollection]) requires the committed state, its consent
///   version, endpoint, generation and phase, no withdrawal or recovery in
///   progress, and **positively re-established storage safety** (a confirmed
///   commit in this process since the last uncertainty). The transport
///   repeats the same check immediately before writing the body.
/// - **H1-3** A pending erasure leaves the list only on a valid,
///   authenticated `erased` or `not_found` answer. A `403`, elapsed time, an
///   ambiguous registration or an unauthorized endpoint never retires one;
///   they make it *unconfirmed*, with the fallback offered and bounded
///   retries.
/// - **H1-4** Credentials go only to an endpoint that is canonical **and**
///   explicitly approved, each to its own stored endpoint, never redirected.
///
/// **Inactive in I-2.** Nothing in the app creates a [UsageSharing]: there
/// is no producer, consent UI, start-up hook or scheduler. It is exercised
/// by tests and the debug device harness only. Every trigger — [start],
/// [resume], [runDue], [optIn], [turnOff], [record], [access] — is an
/// explicit call; the core sets no timer and starts nothing by itself.
class UsageSharing {
  UsageSharing({
    required this.backend,
    required UsageOutboxStore outbox,
    required this.transport,
    required this.config,
    UsageIdentitySource? ids,
    DateTime Function()? clock,
    UsagePremiumState Function()? premiumState,
    this.appVersion = ReleaseInfo.appVersion,
  }) : _outboxStore = outbox,
       _ids = ids ?? SecureUsageIdentitySource(),
       _clock = clock ?? DateTime.now,
       _premiumState = premiumState ?? (() => UsagePremiumState.unknown);

  final UsageStateBackend backend;
  final UsageOutboxStore _outboxStore;
  final UsageTransport transport;
  final UsageIdentitySource _ids;
  final DateTime Function() _clock;
  final UsagePremiumState Function() _premiumState;
  final TelemetryConfig config;
  final String appVersion;

  // ── Critical state ────────────────────────────────────────────────────

  UsageLoadState _load = UsageLoadState.notStarted;
  UsageCriticalState _committed = UsageCriticalState.empty;

  /// True only after a commit in this process was **confirmed**, with no
  /// failed, uncertain or unconfirmed commit since (H1-2).
  bool _storageSafe = false;

  /// A replacement happened whose durability isn't confirmed (directory
  /// sync failed or unsupported).
  bool _durabilityUnconfirmed = false;

  _Withdrawal? _withdrawal;
  bool _optInPending = false;
  bool _withdrawAfterOptIn = false;

  /// The generation of an opt-in whose commit wasn't confirmed: its record
  /// may be on disk, so OFF is committed over it — and until that is
  /// confirmed, neither the gate nor a later re-confirmation may open it.
  int? _abandonedOptIn;

  /// The fresh state after an unreadable (`corrupt`) file is not yet
  /// confirmed on disk.
  bool _rewritePending = false;

  /// I2-W1-A / I2-W2-A recovery mode: an unreadable state file is being
  /// replaced from the credentials salvaged out of `.tmp` / `.rtmp`. Until a
  /// commit is confirmed, every commit — the rewrite, erasure bookkeeping,
  /// the hold's release — is written in place into the unreadable state file,
  /// so neither staging file, each possibly the only copy of some of those
  /// credentials, is ever opened; opt-in and collection stay blocked.
  bool _recoveryInPlace = false;

  /// I2-W1-A: more credentials were recoverable than the state can hold.
  /// Nothing is written and nothing is evicted: erasure proceeds from memory
  /// until enough are confirmed by the server for the rest to fit. Every
  /// source file stays intact, through the release too (I2-W2-A).
  bool _recoveryHold = false;
  Future<void> _lock = Future.value();
  Future<void>? _starting;

  // ── Outbox ────────────────────────────────────────────────────────────

  UsageOutboxData _outboxPersisted = UsageOutboxData.empty;
  UsageOutboxData _outboxWorking = UsageOutboxData.empty;
  Future<void> _outboxChain = Future.value();

  // ── Network ───────────────────────────────────────────────────────────

  bool _ingestInFlight = false;
  bool _accessInFlight = false;
  final _registerBackoff = _Backoff();
  final _ingestBackoff = _Backoff();
  final _erasureBackoff = <String, _Backoff>{};
  final _erasureInFlight = <String>{};

  /// Erasures the server confirmed whose removal isn't saved yet.
  final _serverConfirmed = <String>{};
  bool _running = false;
  bool _rerun = false;

  // ── Public state ──────────────────────────────────────────────────────

  UsageLoadState get loadState => _load;

  /// The last state the store **confirmed** (or, for an applied but
  /// unconfirmed replacement, the state now on disk). For tests and the
  /// internal status model only; never shown as is.
  UsageCriticalState get committedState => _committed;

  bool get storageSafe => _storageSafe;

  /// Whether a collection request of [route] could be launched right now.
  bool collectionAuthorized(UsageRoute route) {
    final s = _committed.sharing;
    return s != null && _authorizeCollection(route, s.generation);
  }

  /// The internal status of sharing (`02_…` §10.4 situations; copy is
  /// I-5's).
  UsageSharingStatus get status {
    final targets = _erasureTargets();
    return UsageSharingStatus(
      load: _load,
      phase: _load == UsageLoadState.ok ? _committed.sharing?.phase : null,
      withdrawal: _withdrawal?.state ?? UsageWithdrawalState.none,
      withdrawalServerConfirmed:
          _withdrawal != null &&
          _serverConfirmed.contains(_withdrawal!.identity.installId),
      storageSafe: _storageSafe,
      durabilityUnconfirmed: _durabilityUnconfirmed,
      notice: _load == UsageLoadState.ok ? _committed.notice : null,
      erasures: [for (final t in targets) _erasureStatus(t)],
      optInBlock: _optInBlock(),
    );
  }

  /// The verified-fallback request for one pending erasure — its usage data
  /// ID and erasure-only code, never the key — or `null` unless that erasure
  /// is unconfirmed (H1-3; `02_…` §8.5). Offering it proves nothing: the
  /// entry is kept and retried until the server confirms.
  UsageFallbackRequest? fallbackFor(String installId) {
    for (final t in _erasureTargets()) {
      if (t.installId != installId) continue;
      if (!_erasureStatus(t).fallbackAvailable) return null;
      final code = usageEraseCode(t.installSecret);
      if (code == null) return null;
      return UsageFallbackRequest(installId: t.installId, eraseCode: code);
    }
    return null;
  }

  // ── Recovery (T21, H1-1) ──────────────────────────────────────────────

  /// Reads the critical state and recovers it (`02_…` §4.5, corrected by
  /// H1-1). Writes nothing when no state file exists. Never deletes the
  /// evidence of an interrupted commit: it is consumed only by a confirmed
  /// replacement.
  Future<void> start() => _starting ??= _start().whenComplete(() {
    _starting = null;
  });

  Future<void> _start() async {
    if (_load == UsageLoadState.ok || _load == UsageLoadState.newer) return;
    final read = await backend.read();
    _outboxPersisted = _outboxStore.load();
    _outboxWorking = _outboxPersisted;
    if (read.main == UsageFileStatus.ioError ||
        read.tmp == UsageFileStatus.ioError ||
        read.recovery == UsageFileStatus.ioError) {
      // No write, no deletion, no request that needs a credential (A-14).
      _load = UsageLoadState.unreadable;
      _storageSafe = false;
      return;
    }
    if (read.main == UsageFileStatus.newer ||
        read.tmp == UsageFileStatus.newer ||
        read.recovery == UsageFileStatus.newer) {
      _load = UsageLoadState.newer;
      return;
    }
    UsageStateDecode? recovery;
    if (read.recovery == UsageFileStatus.ok && read.recoveryPayload != null) {
      recovery = decodeUsageState(read.recoveryPayload!);
      if (recovery.status == UsageStateDecodeStatus.newer) {
        _load = UsageLoadState.newer;
        return;
      }
    }
    UsageStateDecode? tmp;
    if (read.tmp == UsageFileStatus.ok && read.tmpPayload != null) {
      tmp = decodeUsageState(read.tmpPayload!);
      if (tmp.status == UsageStateDecodeStatus.newer) {
        _load = UsageLoadState.newer;
        return;
      }
    }
    final tmpState = tmp?.state;

    UsageCriticalState? main;
    var corrupt = false;
    switch (read.main) {
      case UsageFileStatus.absent:
        main = UsageCriticalState.empty;
      case UsageFileStatus.ok:
        final decoded = read.mainPayload == null
            ? UsageStateDecode.corrupt
            : decodeUsageState(read.mainPayload!);
        if (decoded.status == UsageStateDecodeStatus.newer) {
          _load = UsageLoadState.newer;
          return;
        }
        main = decoded.state;
        corrupt = main == null;
      default:
        corrupt = true;
    }

    // I2-W1-A precedence. A valid state file is authoritative: anything in a
    // valid `.tmp` or `.rtmp` beside it is, by construction, already in it,
    // resolved, or a never-committed opt-in (a valid state file comes only
    // from a rename of `.tmp` or a full in-place recovery write, I2-W2-A).
    // An unreadable state file — or a missing one beside a valid `.rtmp`,
    // which only an I2-W1 build's recovery wrote — is rebuilt from the union
    // of every valid staging file, and none of them is ever written.
    final recoveryState = recovery?.state;
    if (corrupt ||
        (read.main == UsageFileStatus.absent && recoveryState != null)) {
      await _recoverCorrupt([?tmpState, ?recoveryState]);
      return;
    }
    _committed = main!;
    _load = UsageLoadState.ok;
    final sharing = _committed.sharing;
    if (read.interrupted) {
      if (sharing != null) {
        // The interrupted write might have been a withdrawal: ON is never
        // resumed. The evidence stays until this OFF is confirmed.
        _beginWithdrawal(
          sharing,
          UsageErasureReason.system,
          UsageNoticeCode.systemOffInterrupted,
        );
        await _completeWithdrawal();
      }
      // With no committed sharing the interrupted write can't have been a
      // withdrawal: OFF, every committed erasure kept, nothing written.
    } else if (sharing != null) {
      if (!_sharingConsistent(sharing)) {
        // T25 / T23: a changed consent version or endpoint, or a build that
        // isn't configured: withdrawn to its own stored endpoint.
        _beginWithdrawal(
          sharing,
          UsageErasureReason.system,
          UsageNoticeCode.systemOffTermsChanged,
        );
        await _completeWithdrawal();
      } else if (sharing.phase == UsageSharingPhase.onUnregistered) {
        // I2-W1-B: a restored ON_UNREGISTERED record can't show that its
        // opt-in was ever confirmed to the person (an uncertain opt-in whose
        // compensating OFF failed looks the same on disk), nor whether its
        // registration reached the server. It is never resumed: it becomes a
        // system erasure with its exact credentials and endpoint, and sharing
        // needs a new explicit opt-in under a new identity.
        _beginWithdrawal(
          sharing,
          UsageErasureReason.system,
          UsageNoticeCode.systemOffUnconfirmedOptIn,
        );
        await _completeWithdrawal();
      } else {
        // A readable ON record alone doesn't prove storage is healthy:
        // collection waits for a confirmed commit in this process (H1-2).
        await _mutate((s) => s);
      }
    }
    _purgeOutboxToCommitted();
  }

  /// `corrupt` (H1-1, R-H1-3, I2-W1-A, I2-W2-A): the state file's own
  /// credentials are not trustworthy. Every erasure — and any identity — in
  /// each complete, valid staging file (`.tmp`, `.rtmp`) is salvaged as an
  /// erasure, exactly (ID, key, creation date, endpoint). A fresh OFF state
  /// holding them all is then committed **in place, into the unreadable
  /// state file**: neither staging file is opened, so none of them is
  /// destroyed before a durable replacement contains its credentials. Until
  /// a commit is confirmed, recovery mode stays on: every commit is in place,
  /// opt-in and collection are blocked. If more credentials are recoverable
  /// than the state can hold, nothing is written and nothing is evicted
  /// (hold). The outbox is cleared; generations continue above any seen.
  Future<void> _recoverCorrupt(List<UsageCriticalState> sources) async {
    final salvaged = <UsageErasureEntry>[];
    final ids = <String>{};
    final today = _today();
    for (final source in sources) {
      for (final e in source.erasures) {
        if (ids.add(e.installId)) salvaged.add(e);
      }
      final s = source.sharing;
      if (s != null && ids.add(s.installId)) {
        salvaged.add(s.toErasure(UsageErasureReason.system, today));
      }
    }
    final generation = [
      for (final source in sources) source.generation,
      _maxOutboxGeneration(),
    ].reduce((a, b) => a > b ? a : b);
    final seq = [
      0,
      for (final source in sources) source.seq,
    ].reduce((a, b) => a > b ? a : b);
    _committed = UsageCriticalState(
      seq: seq,
      generation: generation,
      sharing: null,
      erasures: List.unmodifiable(salvaged),
      notice: UsageNotice(UsageNoticeCode.unreadable, today),
    );
    _load = UsageLoadState.ok;
    _storageSafe = false;
    _recoveryInPlace = true;
    _recoveryHold = salvaged.length > usageErasureCapacity;
    _outboxUpdate((_) => UsageOutboxData.empty);
    if (_recoveryHold) {
      _rewritePending = true;
      return;
    }
    final r = await _mutate((s) => s);
    _rewritePending = r == null || !r.confirmed;
  }

  /// I2-W1-A hold release: once the server has confirmed enough erasures for
  /// the rest to fit, the rest is committed — in place (I2-W2-A), so the
  /// staging files that still hold every unresolved credential, those beyond
  /// the capacity included, stay intact if the release is interrupted.
  /// Erasures the server confirmed are resolved by a valid terminal answer;
  /// nothing else is dropped.
  Future<void> _releaseRecoveryHold() async {
    final remaining = [
      for (final e in _committed.erasures)
        if (!_serverConfirmed.contains(e.installId)) e,
    ];
    if (remaining.length > usageErasureCapacity) return;
    final r = await _mutate(
      (s) => s.copyWith(erasures: remaining),
      releasingHold: true,
    );
    if (r != null && r.confirmed) {
      _recoveryHold = false;
      _rewritePending = false;
      // Those the server confirmed are no longer in the state.
      _serverConfirmed.removeWhere(
        (id) => !_committed.erasures.any((e) => e.installId == id),
      );
    }
  }

  /// Start or resume: retries an unreadable state, a pending withdrawal and
  /// storage confirmation, then [runDue].
  Future<void> resume() async {
    if (_load == UsageLoadState.unreadable ||
        _load == UsageLoadState.notStarted) {
      _load = UsageLoadState.notStarted;
      await start();
    }
    _withdrawal?.retryAt = _clock();
    await runDue();
  }

  // ── Opt-in (T3, T19) ──────────────────────────────────────────────────

  /// Turns sharing on: the **only** place a usage data ID and key are
  /// created. The gate opens only if the commit is confirmed; any other
  /// outcome leaves it closed and, if the record may have reached the disk,
  /// commits OFF again over it.
  Future<UsageOptInResult> optIn() async {
    final block = _optInBlock();
    if (block != null) return UsageOptInResult.blocked(block);
    _optInPending = true;
    try {
      final installId = _ids.newInstallId();
      final secret = _ids.newInstallSecret();
      final today = _today();
      final endpoint = config.endpoint!.value;
      int? generation;
      final r = await _mutate((s) {
        if (s.sharing != null || s.erasures.length >= usageErasureCapacity) {
          return null;
        }
        final g =
            [
              s.generation,
              _maxOutboxGeneration(),
            ].reduce((a, b) => a > b ? a : b) +
            1;
        generation = g;
        return s.copyWith(
          generation: g,
          sharing: () => UsageSharingRecord(
            phase: UsageSharingPhase.onUnregistered,
            consentVersion: usageRequiredConsentVersion,
            consentedOn: today,
            idCreatedOn: today,
            endpoint: endpoint,
            installId: installId,
            installSecret: secret,
            generation: g,
          ),
          notice: () => null,
        );
      });
      final g = generation;
      if (r == null || g == null) {
        return UsageOptInResult.blocked(_optInBlock() ?? UsageOptInBlock.busy);
      }
      if (!r.confirmed) {
        // The key never leaves memory; the gate never opened for it. If the
        // record may have reached the disk, OFF is committed over it.
        if (r.status == UsageCommitStatus.uncertain ||
            r.status == UsageCommitStatus.appliedUnconfirmed) {
          _abandonedOptIn = g;
          await _compensateOptIn();
        }
        return UsageOptInResult.notSaved(r.status);
      }
      _outboxUpdate(
        (_) => UsageOutboxData(
          events: [?_queued(const SharingStarted(), g, today)],
          marks: UsageMarks(
            generation: g,
            appOpenedOn: today,
            blockedCircle: today,
          ),
        ),
      );
      if (_withdrawAfterOptIn) {
        _withdrawAfterOptIn = false;
        await _turnOff();
        return const UsageOptInResult.blocked(
          UsageOptInBlock.withdrawnDuringOptIn,
        );
      }
      return const UsageOptInResult.turnedOn();
    } finally {
      _optInPending = false;
      _withdrawAfterOptIn = false;
    }
  }

  /// Commits OFF over an unconfirmed opt-in's record, until confirmed.
  Future<void> _compensateOptIn() async {
    final g = _abandonedOptIn;
    if (g == null) return;
    final r = await _mutate((s) {
      final sh = s.sharing;
      if (sh != null && sh.generation == g) {
        return s.copyWith(sharing: () => null);
      }
      return s;
    });
    if (r != null && r.confirmed && _committed.sharing?.generation != g) {
      _abandonedOptIn = null;
    }
  }

  UsageOptInBlock? _optInBlock() {
    if (_load == UsageLoadState.notStarted) return UsageOptInBlock.notLoaded;
    if (_load == UsageLoadState.unreadable) return UsageOptInBlock.unreadable;
    if (_load == UsageLoadState.newer) return UsageOptInBlock.newerFormat;
    if (!config.isConfigured || config.endpoint == null) {
      return UsageOptInBlock.notConfigured;
    }
    if (_optInPending || _withdrawal != null || _abandonedOptIn != null) {
      return UsageOptInBlock.busy;
    }
    if (_recoveryInPlace || _recoveryHold) return UsageOptInBlock.recovering;
    if (_committed.sharing != null) return UsageOptInBlock.alreadyOn;
    // At most 7 pending, so this identity's own withdrawal always has a
    // slot (`02_…` §3.4). A full list is never evicted to make room.
    if (_erasureTargets().length > usageErasureCapacity - 1) {
      return UsageOptInBlock.capacity;
    }
    return null;
  }

  // ── Withdrawal (T13, T20, T12, T25, H1-1) ─────────────────────────────

  /// The user turns sharing off. Before any `await`, the gate closes and the
  /// identity becomes stale in memory; then the OFF state, with its erasure
  /// request, is committed. "Saved" is claimed only for a confirmed commit.
  Future<UsageWithdrawalResult> turnOff() {
    if (_optInPending) {
      _withdrawAfterOptIn = true;
      return Future.value(UsageWithdrawalResult.pendingOptIn);
    }
    return _turnOff();
  }

  Future<UsageWithdrawalResult> _turnOff() {
    final existing = _withdrawal;
    if (existing != null) {
      return existing.result ?? Future.value(UsageWithdrawalResult.notSaved);
    }
    final sharing = _load == UsageLoadState.ok ? _committed.sharing : null;
    // An unconfirmed opt-in's record was never in use: OFF is being
    // committed over it already, with no erasure (nothing was ever sent).
    if (sharing == null || sharing.generation == _abandonedOptIn) {
      return Future.value(UsageWithdrawalResult.alreadyOff);
    }
    _beginWithdrawal(
      sharing,
      UsageErasureReason.user,
      UsageNoticeCode.erasurePending,
    );
    return _completeWithdrawal();
  }

  /// Synchronous: closes the gate for this process and purges the queue in
  /// memory. Nothing of [sharing]'s generation can be sent after this.
  void _beginWithdrawal(
    UsageSharingRecord sharing,
    UsageErasureReason reason,
    UsageNoticeCode notice,
  ) {
    _withdrawal = _Withdrawal(sharing, reason, notice);
    _outboxUpdate((_) => UsageOutboxData.empty);
  }

  Future<UsageWithdrawalResult> _completeWithdrawal() {
    final w = _withdrawal!;
    return w.result = _commitWithdrawal(w, immediateAttempts: 4);
  }

  Future<UsageWithdrawalResult> _commitWithdrawal(
    _Withdrawal w, {
    required int immediateAttempts,
  }) async {
    for (var i = 0; i < immediateAttempts; i++) {
      final r = await _mutate((s) => _withdrawn(s, w), withdrawal: true);
      if (r == null) break;
      if (r.confirmed) {
        if (identical(_withdrawal, w)) _withdrawal = null;
        _outboxUpdate((_) => UsageOutboxData.empty);
        return UsageWithdrawalResult.saved;
      }
      w.state =
          r.status == UsageCommitStatus.appliedUnconfirmed ||
              w.state == UsageWithdrawalState.appliedUnconfirmed
          ? UsageWithdrawalState.appliedUnconfirmed
          : UsageWithdrawalState.notSaved;
    }
    if (w.state == UsageWithdrawalState.saving) {
      w.state = UsageWithdrawalState.notSaved;
    }
    w.retryAt = _clock().add(const Duration(seconds: 60));
    return w.state == UsageWithdrawalState.appliedUnconfirmed
        ? UsageWithdrawalResult.appliedUnconfirmed
        : UsageWithdrawalResult.notSaved;
  }

  /// [s] with [w]'s identity withdrawn: sharing removed if it is still that
  /// identity, and its erasure request present. Re-applying it to a state
  /// that already has both is a no-op rewrite — the retry after an
  /// uncertain or unconfirmed commit.
  UsageCriticalState _withdrawn(UsageCriticalState s, _Withdrawal w) {
    final id = w.identity.installId;
    var erasures = s.erasures;
    if (!erasures.any((e) => e.installId == id) &&
        erasures.length < usageErasureCapacity) {
      erasures = [...erasures, w.identity.toErasure(w.reason, _today())];
    }
    final sh = s.sharing;
    return s.copyWith(
      sharing: sh != null && sh.installId == id ? () => null : null,
      erasures: erasures,
      notice: () => UsageNotice(w.notice, _today()),
    );
  }

  /// A system withdrawal of the committed [sharing], if it is still the
  /// current identity (T12, T25, the conservative `409` of H1-3).
  Future<void> _systemWithdraw(
    UsageSharingRecord sharing,
    UsageNoticeCode notice,
  ) async {
    if (_withdrawal != null) return;
    if (_committed.sharing?.installId != sharing.installId) return;
    _beginWithdrawal(sharing, UsageErasureReason.system, notice);
    await _completeWithdrawal();
  }

  // ── Serialized mutation (§3.2) ────────────────────────────────────────

  /// Applies [mutation] to the **latest committed** state, under the lock.
  /// `null` from [mutation] means its preconditions no longer hold: nothing
  /// is written. While a withdrawal is pending, only the withdrawal itself
  /// may write, so no other write can consume its evidence or resurrect ON.
  /// The in-memory committed state changes only on a confirmed commit (or,
  /// for an applied but unconfirmed one, to what is now on disk).
  Future<UsageCommitResult?> _mutate(
    UsageCriticalState? Function(UsageCriticalState committed) mutation, {
    bool withdrawal = false,
    bool releasingHold = false,
  }) {
    final done = Completer<UsageCommitResult?>();
    _lock = _lock.then((_) async {
      try {
        done.complete(await _mutateLocked(mutation, withdrawal, releasingHold));
      } catch (e) {
        done.complete(null);
      }
    });
    return done.future;
  }

  Future<UsageCommitResult?> _mutateLocked(
    UsageCriticalState? Function(UsageCriticalState) mutation,
    bool withdrawal,
    bool releasingHold,
  ) async {
    if (_load != UsageLoadState.ok) return null;
    if (_withdrawal != null && !withdrawal) return null;
    // I2-W1-A: while held, no write may touch any file but the release.
    if (_recoveryHold && !releasingHold) return null;
    final base = _committed;
    final candidate = mutation(base);
    if (candidate == null) return null;
    final next = candidate.copyWith(seq: base.seq + 1);
    if (!next.isValid) return null;
    final r = await backend.commit(
      next.encode(),
      recoveryInPlace: _recoveryInPlace,
    );
    switch (r.status) {
      case UsageCommitStatus.confirmed:
        _committed = next;
        _storageSafe = true;
        _durabilityUnconfirmed = false;
        _rewritePending = false;
        // I2-W1-A / I2-W2-A: the state file now durably holds every salvaged
        // credential not yet resolved; `.tmp` may be used again.
        _recoveryInPlace = false;
      case UsageCommitStatus.appliedUnconfirmed:
        _committed = next;
        _storageSafe = false;
        _durabilityUnconfirmed = true;
      case UsageCommitStatus.failedBeforeReplace:
      case UsageCommitStatus.uncertain:
        _storageSafe = false;
      case UsageCommitStatus.refusedNewer:
        _storageSafe = false;
        _load = UsageLoadState.newer;
    }
    return r;
  }

  // ── The gate and the launch decision point (H1-2) ─────────────────────

  bool _sharingConsistent(UsageSharingRecord s) {
    final endpoint = config.endpoint;
    return config.isConfigured &&
        endpoint != null &&
        s.consentVersion == usageRequiredConsentVersion &&
        s.endpoint == endpoint.value &&
        config.authorization.authorize(s.endpoint) != null;
  }

  /// Whether a producer's event may be queued now: consent committed, no
  /// withdrawal, a consistent configured record. Queueing sends nothing.
  bool get _recordGateOpen {
    if (_load != UsageLoadState.ok || _withdrawal != null) return false;
    final s = _committed.sharing;
    return s != null &&
        s.generation != _abandonedOptIn &&
        _sharingConsistent(s);
  }

  /// The single authorization of every collection request (H1-2). Pure and
  /// synchronous: it is evaluated at launch and again by the transport right
  /// before the body is written.
  bool _authorizeCollection(UsageRoute route, int generation) {
    if (route == UsageRoute.erase) return false;
    if (_load != UsageLoadState.ok) return false;
    if (_withdrawal != null || !_storageSafe || _durabilityUnconfirmed) {
      return false;
    }
    if (_recoveryInPlace || _recoveryHold) return false;
    final s = _committed.sharing;
    if (s == null || s.generation != generation) return false;
    if (_committed.generation != generation) return false;
    if (generation == _abandonedOptIn) return false;
    if (!_sharingConsistent(s)) return false;
    return switch (route) {
      UsageRoute.register => s.phase == UsageSharingPhase.onUnregistered,
      UsageRoute.events || UsageRoute.access => s.phase == UsageSharingPhase.on,
      UsageRoute.erase => false,
    };
  }

  /// Launches one collection request, or returns `null` without sending.
  /// The decision and the hand-off to the transport happen in the same
  /// synchronous step: no `await` lies between them.
  Future<UsageHttpResult>? _launchCollection(
    UsageRoute route,
    int generation,
    Map<String, Object?> Function(UsageSharingRecord s) body,
  ) {
    if (route == UsageRoute.access ? _accessInFlight : _ingestInFlight) {
      return null;
    }
    if (!_authorizeCollection(route, generation)) return null;
    final s = _committed.sharing!;
    final endpoint = config.authorization.authorize(s.endpoint)!;
    if (route == UsageRoute.access) {
      _accessInFlight = true;
    } else {
      _ingestInFlight = true;
    }
    return transport
        .post(
          endpoint,
          route,
          body(s),
          stillAuthorized: () => _authorizeCollection(route, generation),
        )
        .whenComplete(() {
          if (route == UsageRoute.access) {
            _accessInFlight = false;
          } else {
            _ingestInFlight = false;
          }
        });
  }

  /// Whether a completion for [generation] in [phase] is still current
  /// (T26). A stale one is ignored entirely.
  bool _current(int generation, UsageSharingPhase phase) {
    final s = _committed.sharing;
    return _load == UsageLoadState.ok &&
        _withdrawal == null &&
        s != null &&
        s.generation == generation &&
        s.phase == phase;
  }

  // ── Producers (T8) ────────────────────────────────────────────────────

  /// Queues [event] if the gate is open. Synchronous, never throws, never
  /// awaits (`04_…` §3.5 R-9). Dropped otherwise — never captured before
  /// consent, never backfilled. `sharing_started` is the core's own.
  void record(UsageEvent event) {
    try {
      _record(event, null, null);
    } catch (_) {}
  }

  /// Queues a Circle chain event under the observation rules (`04_…` §3.5
  /// R-1…R-3, R-8): [step] is emitted at most once per observed Circle, and
  /// only after its predecessor.
  void recordCircle(String circleId, UsageCircleStep step, UsageEvent event) {
    try {
      _record(event, circleId, step);
    } catch (_) {}
  }

  void _record(UsageEvent event, String? circleId, UsageCircleStep? step) {
    if (event is SharingStarted || !_recordGateOpen) return;
    final g = _committed.sharing!.generation;
    final today = _today();
    final queued = _queued(event, g, today);
    if (queued == null) return;
    _outboxUpdate((current) {
      var marks = current.marks.generation == g
          ? current.marks
          : UsageMarks(generation: g);
      var events = [
        for (final e in current.events)
          if (e.generation == g) e,
      ];
      if (event is AppOpened) {
        if (marks.appOpenedOn == today) return null;
        marks = marks.copyWith(appOpenedOn: today);
      } else if (event is InsightsViewed) {
        if (marks.insightsViewedOn == today) return null;
        marks = marks.copyWith(insightsViewedOn: today);
      }
      if (step != null) {
        if (circleId == null || !isUsageLocalDate(circleId)) return null;
        final circles = {
          for (final MapEntry(:key, :value) in marks.circles.entries)
            key: {...value},
        };
        final bits = circles[circleId];
        if (step == UsageCircleStep.offered) {
          if (bits == null && marks.blockedCircle != circleId) {
            circles[circleId] = {UsageCircleStep.offered};
          }
        } else {
          if (bits == null || bits.contains(step)) return null;
          final requires = switch (step) {
            UsageCircleStep.closed => UsageCircleStep.started,
            UsageCircleStep.reflected => UsageCircleStep.closed,
            UsageCircleStep.completed => UsageCircleStep.guided,
            _ => UsageCircleStep.offered,
          };
          if (!bits.contains(requires)) return null;
          bits.add(step);
        }
        marks = marks.copyWith(circles: pruneUsageCircles(circles));
      }
      events.add(queued);
      if (events.length > usageOutboxCapacity) {
        // The oldest non-anchor event goes first (`02_…` §4.4, E-20).
        final i = events.indexWhere((e) => !e.isAnchor);
        events.removeAt(i < 0 ? 0 : i);
      }
      events = events.length > usageOutboxCapacity
          ? events.sublist(events.length - usageOutboxCapacity)
          : events;
      return UsageOutboxData(events: List.unmodifiable(events), marks: marks);
    });
  }

  UsageQueuedEvent? _queued(UsageEvent event, int generation, String today) {
    final channel = config.channel;
    if (channel == null) return null;
    final eventId = _ids.newEventId();
    final body = usageEventBody(
      event,
      UsageEnvelope(
        eventId: eventId,
        localDate: today,
        appVersion: appVersion,
        buildChannel: channel == TelemetryBuildChannel.production
            ? UsageBuildChannel.production
            : UsageBuildChannel.closedTest,
        premiumState: _premiumState(),
      ),
    );
    if (!isValidUsageEventBody(body)) return null;
    return UsageQueuedEvent(
      eventId: eventId,
      generation: generation,
      body: body,
    );
  }

  /// Applies [change] to the working outbox and saves it. If the save is
  /// not confirmed, the working copy falls back to the last saved one: an
  /// event is sent only if it was durably queued (A-44). `null` from
  /// [change] changes nothing.
  void _outboxUpdate(UsageOutboxData? Function(UsageOutboxData) change) {
    final next = change(_outboxWorking);
    if (next == null) return;
    _outboxWorking = next;
    _outboxChain = _outboxChain.then((_) async {
      final snapshot = _outboxWorking;
      final ok = await _outboxStore.save(snapshot);
      if (ok) {
        _outboxPersisted = snapshot;
      } else {
        _outboxWorking = _outboxPersisted;
      }
    });
  }

  /// Settles every pending outbox save. For callers that must observe the
  /// saved queue (tests, the debug harness).
  Future<void> flushOutboxWrites() => _outboxChain;

  void _purgeOutboxToCommitted() {
    final g = _committed.sharing?.generation;
    final stale = _outboxWorking.events.any((e) => e.generation != g);
    if (g == null && _outboxWorking.events.isEmpty) return;
    if (g == null) {
      _outboxUpdate((_) => UsageOutboxData.empty);
    } else if (stale) {
      _outboxUpdate(
        (o) => o.copyWith(
          events: [
            for (final e in o.events)
              if (e.generation == g) e,
          ],
        ),
      );
    }
  }

  int _maxOutboxGeneration() {
    var max = _outboxWorking.marks.generation;
    for (final o in [_outboxPersisted, _outboxWorking]) {
      for (final e in o.events) {
        if (e.generation > max) max = e.generation;
      }
      if (o.marks.generation > max) max = o.marks.generation;
    }
    return max;
  }

  // ── Due work (T4, T9, T14) ────────────────────────────────────────────

  /// Runs what is due now: a pending withdrawal's retry, storage
  /// re-confirmation, every erasure (never held back by ingest back-off),
  /// then registration and one flush. At most one run at a time.
  Future<void> runDue() async {
    if (_running) {
      _rerun = true;
      return;
    }
    _running = true;
    try {
      do {
        _rerun = false;
        await _runOnce();
      } while (_rerun);
    } finally {
      _running = false;
    }
  }

  Future<void> _runOnce() async {
    if (_load != UsageLoadState.ok) return;
    final now = _clock();
    final w = _withdrawal;
    if (w != null && w.result != null) {
      final retryAt = w.retryAt;
      if (retryAt != null && !now.isBefore(retryAt)) {
        w.result = _commitWithdrawal(w, immediateAttempts: 1);
        await w.result;
      }
    } else if (_recoveryHold) {
      await _releaseRecoveryHold();
    } else if (_abandonedOptIn != null) {
      await _compensateOptIn();
    } else if (_rewritePending ||
        _durabilityUnconfirmed ||
        (_committed.sharing != null && !_storageSafe)) {
      // Re-establish storage safety with a confirmed rewrite of the state.
      // Never when OFF with nothing to confirm: no file is created.
      await _mutate((s) => s);
    }
    await _processErasures();
    await _register();
    await _flush();
  }

  Future<void> _register() async {
    final s = _committed.sharing;
    if (s == null || s.phase != UsageSharingPhase.onUnregistered) return;
    if (!_registerBackoff.due(_clock())) return;
    final g = s.generation;
    final launched = _launchCollection(
      UsageRoute.register,
      g,
      (s) => {
        'install_id': s.installId,
        'install_secret': s.installSecret,
        'consent_version': usageRequiredConsentVersion,
        'id_created_on': s.idCreatedOn,
      },
    );
    if (launched == null) return;
    final r = await launched;
    if (!_current(g, UsageSharingPhase.onUnregistered)) return;
    if (r.isResponse) {
      final result = r.json?['result'];
      final ok =
          r.json?.length == 1 &&
          ((r.status == 201 && result == 'registered') ||
              (r.status == 200 && result == 'already_registered'));
      if (ok) {
        _registerBackoff.reset();
        await _mutate((c) {
          final cs = c.sharing;
          if (cs == null ||
              cs.generation != g ||
              cs.phase != UsageSharingPhase.onUnregistered) {
            return null;
          }
          return c.copyWith(sharing: () => cs.withPhase(UsageSharingPhase.on));
        });
        return;
      }
      if (r.status == 409) {
        // H1-3: a 409 doesn't prove nothing exists under this identity (a
        // lost 201, then a stale retry). No new identity is made from a
        // server answer: the identity is withdrawn and its erasure kept.
        await _systemWithdraw(s, UsageNoticeCode.systemOffIdUnavailable);
        return;
      }
    }
    _registerBackoff.fail(_clock(), retryAfter: r.retryAfter);
  }

  Future<void> _flush() async {
    final s = _committed.sharing;
    if (s == null || s.phase != UsageSharingPhase.on) return;
    final now = _clock();
    if (!_ingestBackoff.due(now)) return;
    final g = s.generation;
    final today = _today();
    // Only durably queued events of this generation, not too old.
    final fresh = [
      for (final e in _outboxPersisted.events)
        if (e.generation == g &&
            _ageDays(e.localDate, today) <= usageEventMaxAgeDays)
          e,
    ];
    if (fresh.length < _outboxPersisted.events.length) {
      // Expired events and other generations' are dropped, never sent.
      _outboxUpdate(
        (o) => o.copyWith(
          events: [
            for (final e in o.events)
              if (e.generation == g &&
                  _ageDays(e.localDate, today) <= usageEventMaxAgeDays)
                e,
          ],
        ),
      );
    }
    if (fresh.isEmpty) return;
    final batch = fresh.take(usageBatchSize).toList();
    final launched = _launchCollection(
      UsageRoute.events,
      g,
      (s) => {
        'install_id': s.installId,
        'install_secret': s.installSecret,
        'events': [for (final e in batch) e.body],
      },
    );
    if (launched == null) return;
    final r = await launched;
    if (!_current(g, UsageSharingPhase.on)) return; // T26: stale, ignored.
    final ids = {for (final e in batch) e.eventId};
    if (r.isResponse) {
      final json = r.json;
      if (r.status == 200 && _validIngest(json, batch.length)) {
        _ingestBackoff.reset();
        _outboxUpdate(
          (o) => o.copyWith(
            events: [
              for (final e in o.events)
                if (!(e.generation == g && ids.contains(e.eventId))) e,
            ],
          ),
        );
        return;
      }
      if (r.status == 401) {
        await _systemWithdraw(s, UsageNoticeCode.systemOffUnrecognised);
        return;
      }
      if (r.status == 400 || r.status == 413) {
        // Never accepted as sent; never repaired and resent.
        _outboxUpdate(
          (o) => o.copyWith(
            events: [
              for (final e in o.events)
                if (!ids.contains(e.eventId)) e,
            ],
          ),
        );
        return;
      }
      if (r.status == 503 && json?['status'] == 'ingest_paused') {
        _ingestBackoff.fail(
          _clock(),
          retryAfter: r.retryAfter,
          minimum: const Duration(hours: 6),
        );
        return;
      }
    }
    _ingestBackoff.fail(_clock(), retryAfter: r.retryAfter);
  }

  static bool _validIngest(Map<String, Object?>? json, int sent) {
    if (json == null || json.length != 4 || json['status'] != 'ok') {
      return false;
    }
    final a = json['accepted'], d = json['duplicates'], x = json['rejected'];
    return a is int &&
        d is int &&
        x is int &&
        a >= 0 &&
        d >= 0 &&
        x >= 0 &&
        a + d + x == sent;
  }

  // ── Erasure (T14–T18, H1-3) ───────────────────────────────────────────

  /// Every pending erasure: the committed list, plus a withdrawal's identity
  /// held in memory until its commit is confirmed (T20).
  List<UsageErasureEntry> _erasureTargets() {
    if (_load != UsageLoadState.ok) return const [];
    final out = [..._committed.erasures];
    final w = _withdrawal;
    if (w != null && !out.any((e) => e.installId == w.identity.installId)) {
      out.add(w.identity.toErasure(w.reason, _today()));
    }
    return out;
  }

  UsageErasureStatus _erasureStatus(UsageErasureEntry e) {
    final authorized = config.authorization.authorize(e.endpoint) != null;
    final first = e.firstFailureOn;
    final failingDays = first == null ? 0 : _ageDays(first, _today());
    final unconfirmed =
        !authorized || e.rejections >= 3 || (first != null && failingDays >= 7);
    return UsageErasureStatus(
      installId: e.installId,
      reason: e.reason,
      requestedOn: e.requestedOn,
      attempts: e.attempts,
      rejections: e.rejections,
      endpointAuthorized: authorized,
      serverConfirmedUnsaved: _serverConfirmed.contains(e.installId),
      fallbackAvailable: unconfirmed,
    );
  }

  Future<void> _processErasures() async {
    for (final target in _erasureTargets()) {
      final id = target.installId;
      if (_erasureInFlight.contains(id)) continue;
      final backoff = _erasureBackoff.putIfAbsent(id, _Backoff.new);
      if (!backoff.due(_clock())) continue;
      // H1-4: only to its own endpoint, and only if that one is approved.
      final endpoint = config.authorization.authorize(target.endpoint);
      if (endpoint == null) continue;
      _erasureInFlight.add(id);
      UsageHttpResult r;
      try {
        r = await transport.post(endpoint, UsageRoute.erase, {
          'install_id': target.installId,
          'install_secret': target.installSecret,
          'id_created_on': target.idCreatedOn,
        }, stillAuthorized: () => _erasureStillPending(id));
      } finally {
        _erasureInFlight.remove(id);
      }
      await _onErasureResult(target, r, backoff);
    }
  }

  bool _erasureStillPending(String id) =>
      _erasureTargets().any((e) => e.installId == id);

  Future<void> _onErasureResult(
    UsageErasureEntry target,
    UsageHttpResult r,
    _Backoff backoff,
  ) async {
    final id = target.installId;
    if (r.outcome == UsageHttpOutcome.cancelled) return;
    final result = r.json?['result'];
    final confirmed =
        r.isResponse &&
        r.status == 200 &&
        r.json?.length == 1 &&
        (result == 'erased' || result == 'not_found');
    if (confirmed) {
      // A valid, authenticated terminal answer: the only exit (H1-3).
      _serverConfirmed.add(id);
      final c = await _mutate((s) {
        if (!s.erasures.any((e) => e.installId == id)) return null;
        return s.copyWith(
          erasures: [
            for (final e in s.erasures)
              if (e.installId != id) e,
          ],
          notice: target.reason == UsageErasureReason.user
              ? () => UsageNotice(UsageNoticeCode.erased, _today())
              : null,
        );
      });
      if (c != null && c.confirmed) {
        _serverConfirmed.remove(id);
        _erasureBackoff.remove(id);
      } else {
        // Kept, and re-sent later; the server then answers `not_found`.
        backoff.fail(_clock());
      }
      return;
    }
    final rejected = r.isResponse && r.status == 403;
    backoff.fail(_clock(), retryAfter: r.retryAfter);
    final today = _today();
    await _mutate((s) {
      final i = s.erasures.indexWhere((e) => e.installId == id);
      if (i < 0) return null;
      final e = s.erasures[i];
      final updated = e.copyWith(
        attempts: e.attempts + 1,
        rejections: rejected ? e.rejections + 1 : e.rejections,
        firstFailureOn: e.firstFailureOn ?? today,
      );
      final status = _erasureStatus(updated);
      return s.copyWith(
        erasures: [...s.erasures]..[i] = updated,
        notice:
            status.fallbackAvailable &&
                s.notice?.code != UsageNoticeCode.unconfirmed
            ? () => UsageNotice(UsageNoticeCode.unconfirmed, today)
            : null,
      );
    });
  }

  // ── Access (T-access, A-51) ───────────────────────────────────────────

  /// Every record sent under the current identity, paged and verified. Only
  /// while ON; a withdrawal or generation change mid-way drops the results.
  Future<UsageAccessResult> access() async {
    final s = _committed.sharing;
    if (s == null || !_authorizeCollection(UsageRoute.access, s.generation)) {
      return const UsageAccessResult(UsageAccessOutcome.unavailable);
    }
    final g = s.generation;
    final result = await fetchUsageAccess(
      launch: (page) =>
          _launchCollection(
            UsageRoute.access,
            g,
            (s) => {
              'install_id': s.installId,
              'install_secret': s.installSecret,
              ...page,
            },
          ) ??
          Future.value(),
      stillCurrent: () => _current(g, UsageSharingPhase.on),
    );
    if (result.outcome == UsageAccessOutcome.unknownInstall &&
        _current(g, UsageSharingPhase.on)) {
      await _systemWithdraw(s, UsageNoticeCode.systemOffUnrecognised);
    }
    return result;
  }

  // ── Dates ─────────────────────────────────────────────────────────────

  String _today() => usageDateKey(_clock());

  static int _ageDays(String date, String today) {
    final a = DateTime.parse('${date}T00:00:00Z');
    final b = DateTime.parse('${today}T00:00:00Z');
    return b.difference(a).inDays;
  }
}

enum UsageLoadState { notStarted, ok, unreadable, newer }

enum UsageWithdrawalState {
  none,

  /// The commit is under way ("Turning off…"). Gate already closed.
  saving,

  /// Not saved: the gate stays closed for this process; the commit is
  /// retried; erasure proceeds with the credentials in memory (T20).
  notSaved,

  /// On disk, but its durability isn't confirmed. Never called saved.
  appliedUnconfirmed,
}

enum UsageWithdrawalResult {
  /// Confirmed durable: OFF, with the erasure request, survives restart.
  saved,
  appliedUnconfirmed,
  notSaved,
  alreadyOff,

  /// Asked during an opt-in: applied as soon as the opt-in settles.
  pendingOptIn,
}

enum UsageOptInBlock {
  notLoaded,
  unreadable,
  newerFormat,
  notConfigured,
  busy,
  alreadyOn,

  /// Eight erasures are pending: none is ever dropped to make room.
  capacity,

  /// The user turned sharing off while it was being turned on: it was
  /// turned on, then withdrawn at once.
  withdrawnDuringOptIn,

  /// I2-W1-A: an unreadable state is still being recovered; storage safety
  /// isn't re-established yet.
  recovering,
}

final class UsageOptInResult {
  const UsageOptInResult.turnedOn() : block = null, commit = null;
  const UsageOptInResult.blocked(UsageOptInBlock this.block) : commit = null;
  const UsageOptInResult.notSaved(UsageCommitStatus this.commit) : block = null;

  final UsageOptInBlock? block;
  final UsageCommitStatus? commit;

  bool get turnedOn => block == null && commit == null;
}

final class UsageErasureStatus {
  const UsageErasureStatus({
    required this.installId,
    required this.reason,
    required this.requestedOn,
    required this.attempts,
    required this.rejections,
    required this.endpointAuthorized,
    required this.serverConfirmedUnsaved,
    required this.fallbackAvailable,
  });

  final String installId;
  final UsageErasureReason reason;
  final String requestedOn;
  final int attempts;
  final int rejections;

  /// False: this build may not contact the entry's endpoint. It is kept,
  /// never sent elsewhere.
  final bool endpointAuthorized;

  /// The server confirmed deletion, but removing the request isn't saved.
  final bool serverConfirmedUnsaved;

  /// Unconfirmed: rejected 3 times, failing for 7 days or more, or its
  /// endpoint not authorized. The fallback is offered; the entry is kept.
  final bool fallbackAvailable;
}

final class UsageSharingStatus {
  const UsageSharingStatus({
    required this.load,
    required this.phase,
    required this.withdrawal,
    required this.withdrawalServerConfirmed,
    required this.storageSafe,
    required this.durabilityUnconfirmed,
    required this.notice,
    required this.erasures,
    required this.optInBlock,
  });

  final UsageLoadState load;
  final UsageSharingPhase? phase;
  final UsageWithdrawalState withdrawal;
  final bool withdrawalServerConfirmed;
  final bool storageSafe;
  final bool durabilityUnconfirmed;
  final UsageNotice? notice;
  final List<UsageErasureStatus> erasures;
  final UsageOptInBlock? optInBlock;
}

/// The verified-fallback deletion request's two values (`02_…` §8.5).
final class UsageFallbackRequest {
  const UsageFallbackRequest({
    required this.installId,
    required this.eraseCode,
  });
  final String installId;
  final String eraseCode;
}

final class _Withdrawal {
  _Withdrawal(this.identity, this.reason, this.notice);
  final UsageSharingRecord identity;
  final UsageErasureReason reason;
  final UsageNoticeCode notice;
  UsageWithdrawalState state = UsageWithdrawalState.saving;
  Future<UsageWithdrawalResult>? result;
  DateTime? retryAt;
}

/// 1 min, 5 min, 30 min, 2 h, 6 h, then every 24 h (`02_…` T6), raised to
/// any `Retry-After` (already clamped to 24 h) and to [fail]'s minimum.
final class _Backoff {
  static const _steps = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 30),
    Duration(hours: 2),
    Duration(hours: 6),
    Duration(hours: 24),
  ];

  int _failures = 0;
  DateTime? _notBefore;

  bool due(DateTime now) => _notBefore == null || !now.isBefore(_notBefore!);

  void fail(DateTime now, {Duration? retryAfter, Duration? minimum}) {
    var d = _steps[_failures < _steps.length ? _failures : _steps.length - 1];
    _failures++;
    if (retryAfter != null && retryAfter > d) d = retryAfter;
    if (minimum != null && minimum > d) d = minimum;
    _notBefore = now.add(d);
  }

  void reset() {
    _failures = 0;
    _notBefore = null;
  }
}
