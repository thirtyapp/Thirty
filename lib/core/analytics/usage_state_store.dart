import 'dart:async';

import 'package:flutter/services.dart';

/// The durable critical-state store's interface (`02_…` §3.2, as corrected by
/// H1-1), and its platform implementation over the native channel
/// `com.thirty.app/usage_state` (`UsageStateStore.kt`).
///
/// **Reads never delete or repair anything.** A leftover
/// `usage_state_v2.tmp` is the evidence of an interrupted commit; it stays on
/// disk until a later complete commit atomically replaces the state file
/// with it. So a recovery that is itself interrupted finds the same evidence
/// again (H1-1).
///
/// **Commits report exactly what is known:**
/// - [UsageCommitStatus.confirmed]: the new state file is in place and both
///   it and its directory were synced. The only outcome that counts as saved.
/// - [UsageCommitStatus.failedBeforeReplace]: a known failure before the
///   atomic replacement. The committed file is unchanged; a partly written
///   temporary file may remain, as evidence. (For an in-place recovery
///   commit: nothing usable reached the unreadable state file, which stays
///   unreadable.) Also the answer when an ordinary commit's durability
///   barrier fails (I2-DUR-1): a valid `.tmp` is never truncated until the
///   existing state file and its directory have been `fsync`ed, so nothing
///   was written and every file is untouched.
/// - [UsageCommitStatus.appliedUnconfirmed]: the replacement happened, but
///   its durability is not confirmed — the directory sync failed, or is
///   unsupported (`EINVAL`).
/// - [UsageCommitStatus.uncertain]: the outcome is unknown — the rename
///   reported an error, or the answer never came back (a lost
///   acknowledgement).
/// - [UsageCommitStatus.refusedNewer]: the file on disk is of a newer
///   format; nothing was written.

/// The channel's name.
const usageStateChannelName = 'com.thirty.app/usage_state';

/// What one file of the store holds, as the native layer read it.
enum UsageFileStatus {
  /// No such file.
  absent,

  /// A complete envelope with a matching checksum and valid UTF-8.
  ok,

  /// Present, but not a complete valid envelope.
  corrupt,

  /// An envelope of a newer, unsupported format. Never touched.
  newer,

  /// The file could not be read.
  ioError,
}

final class UsageStateRead {
  const UsageStateRead({
    required this.main,
    this.mainPayload,
    required this.tmp,
    this.tmpPayload,
    this.recovery = UsageFileStatus.absent,
    this.recoveryPayload,
  });

  static const ioError = UsageStateRead(
    main: UsageFileStatus.ioError,
    tmp: UsageFileStatus.ioError,
    recovery: UsageFileStatus.ioError,
  );

  /// The committed file `usage_state_v2`.
  final UsageFileStatus main;
  final String? mainPayload;

  /// The temporary file `usage_state_v2.tmp`: anything but absent means a
  /// commit was interrupted.
  final UsageFileStatus tmp;

  /// The temporary file's payload, only when its envelope is complete.
  final String? tmpPayload;

  /// The recovery staging file `usage_state_v2.rtmp`: written only by an
  /// I2-W1 build's recovery commits, never by this one (I2-W2-A). Read as a
  /// credential source when the state file is unreadable or missing.
  final UsageFileStatus recovery;
  final String? recoveryPayload;

  bool get interrupted => tmp != UsageFileStatus.absent;
}

enum UsageCommitStatus {
  confirmed,
  failedBeforeReplace,
  appliedUnconfirmed,
  uncertain,
  refusedNewer,
}

final class UsageCommitResult {
  const UsageCommitResult(this.status, [this.stage = '']);

  final UsageCommitStatus status;

  /// Where it stopped (`create`, `write`, `sync`, `rename`, `dir_sync`,
  /// `dir_sync_einval`, `lost_ack`, …): evidence only.
  final String stage;

  bool get confirmed => status == UsageCommitStatus.confirmed;

  @override
  String toString() => 'UsageCommitResult(${status.name}, $stage)';
}

/// The durable store.
abstract interface class UsageStateBackend {
  Future<UsageStateRead> read();

  /// Commits [payload]. With [recoveryInPlace], the native store writes it
  /// straight into the unreadable (or missing) state file and opens neither
  /// `usage_state_v2.tmp` nor `usage_state_v2.rtmp`, so every valid staging
  /// file — possibly the only copy of pending erasure credentials — stays
  /// intact whatever fails (I2-W2-A).
  Future<UsageCommitResult> commit(
    String payload, {
    bool recoveryInPlace = false,
  });
}

/// The platform store. Every call runs on a native background thread. The
/// channel itself does nothing until a call arrives: registering it reads
/// and writes nothing.
class MethodChannelUsageStateBackend implements UsageStateBackend {
  MethodChannelUsageStateBackend({
    this.channel = const MethodChannel(usageStateChannelName),
    this.timeout = const Duration(seconds: 15),
  });

  final MethodChannel channel;
  final Duration timeout;

  @override
  Future<UsageStateRead> read() async {
    try {
      final raw = await channel
          .invokeMapMethod<String, Object?>('read')
          .timeout(timeout);
      if (raw == null) return UsageStateRead.ioError;
      return UsageStateRead(
        main: _status(raw['main']),
        mainPayload: raw['mainPayload'] as String?,
        tmp: _status(raw['tmp']),
        tmpPayload: raw['tmpPayload'] as String?,
        recovery: _status(raw['rtmp']),
        recoveryPayload: raw['rtmpPayload'] as String?,
      );
    } catch (_) {
      return UsageStateRead.ioError;
    }
  }

  @override
  Future<UsageCommitResult> commit(
    String payload, {
    bool recoveryInPlace = false,
  }) async {
    try {
      final raw = await channel
          .invokeMapMethod<String, Object?>('commit', {
            'payload': payload,
            'inPlace': recoveryInPlace,
          })
          .timeout(timeout);
      final stage = raw?['stage'] as String? ?? '';
      return switch (raw?['status']) {
        'ok' => UsageCommitResult(UsageCommitStatus.confirmed, stage),
        'failed' => UsageCommitResult(
          UsageCommitStatus.failedBeforeReplace,
          stage,
        ),
        'applied_unconfirmed' => UsageCommitResult(
          UsageCommitStatus.appliedUnconfirmed,
          stage,
        ),
        'refused_newer' => UsageCommitResult(
          UsageCommitStatus.refusedNewer,
          stage,
        ),
        _ => UsageCommitResult(UsageCommitStatus.uncertain, stage),
      };
    } catch (_) {
      // No answer, a timeout or a channel error: the native write may still
      // have happened. Never a known failure.
      return const UsageCommitResult(UsageCommitStatus.uncertain, 'lost_ack');
    }
  }

  static UsageFileStatus _status(Object? raw) => switch (raw) {
    'absent' => UsageFileStatus.absent,
    'ok' => UsageFileStatus.ok,
    'corrupt' => UsageFileStatus.corrupt,
    'newer' => UsageFileStatus.newer,
    _ => UsageFileStatus.ioError,
  };
}
