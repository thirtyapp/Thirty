package com.thirty.app.thirty

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Handler
import android.os.Looper
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileDescriptor
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.security.MessageDigest
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The durable critical-state store of usage-data sharing (P1 Option A,
 * `02_…` §3.2, corrected by I-2 mandate H1-1): one file,
 * `noBackupFilesDir/usage_state_v2`, always replaced whole and atomically.
 *
 * Envelope: `"TUS2"` ‖ format version (u16) ‖ payload length (u32) ‖
 * SHA-256(payload) ‖ payload (strict UTF-8 JSON). The JSON schema itself is
 * validated by Dart (`usage_state.dart`).
 *
 * **Commit** writes `usage_state_v2.tmp`, syncs it, renames it over the
 * state file, then syncs the directory. It answers exactly what is known:
 * `ok` only once the directory sync succeeded; `failed` for a known failure
 * before the replacement (the state file untouched); `applied_unconfirmed`
 * when the replacement happened but the directory sync failed or is
 * unsupported (`EINVAL` included — never reported as durable); `uncertain`
 * when the rename's outcome can't be known; `refused_newer` when the file on
 * disk is of a newer format (nothing written).
 *
 * **Read never deletes or repairs anything.** A leftover temporary file is
 * the evidence of an interrupted commit; it disappears only when a later
 * complete commit's rename replaces the state file with it.
 *
 * **In-place recovery commits (I2-W2-A).** When the state file is
 * unreadable (or missing beside a valid `usage_state_v2.rtmp`), a complete
 * `.tmp` and/or `.rtmp` may hold the only valid copies of pending erasure
 * credentials. Dart then commits with `inPlace`: the envelope is written
 * straight into the state file — which holds nothing trustworthy — synced,
 * closed, and the directory synced. Neither staging file is opened, so both
 * stay byte for byte intact, whatever fails, until Dart sees a confirmed
 * commit. `.rtmp` is never written by this store (an I2-W1 build wrote it);
 * it is only read, as a credential source. At most three files exist.
 *
 * **Durability barrier (I2-DUR-1).** A readable state file is not proof
 * that it is durable: an in-place recovery whose file or directory sync
 * failed leaves a complete state file beside a `.tmp` that may still be the
 * last durable copy of unresolved credentials. So an ordinary commit never
 * opens `.tmp` with `O_TRUNC` while `.tmp` holds a valid envelope until the
 * existing state file has been reconfirmed: validated, opened read-only,
 * `fsync`ed, closed, and its directory `fsync`ed. Any failure (`EINVAL`
 * included) answers `failed` with nothing written; every file is untouched.
 * The check is stateless: it runs in every ordinary commit, in every
 * process, so no remembered success can bypass it.
 *
 * Android framework APIs only; no dependency. All file I/O runs on one
 * background thread. Creating the store or registering its channel touches
 * no file: nothing is read or written until Dart calls.
 */
class UsageStateStore(
    private val dir: File,
    private val ops: UsageFileOps = RealUsageFileOps,
) {
    companion object {
        const val CHANNEL = "com.thirty.app/usage_state"
        const val STATE_FILE = "usage_state_v2"
        const val TEMP_FILE = "usage_state_v2.tmp"
        const val RECOVERY_FILE = "usage_state_v2.rtmp"
        const val ENVELOPE_VERSION = 1
        const val HEADER_BYTES = 4 + 2 + 4 + 32
        const val MAX_PAYLOAD_BYTES = 16384
        private val MAGIC = byteArrayOf(0x54, 0x55, 0x53, 0x32) // "TUS2"

        fun encode(payload: ByteArray, version: Int = ENVELOPE_VERSION): ByteArray {
            val buffer = ByteBuffer.allocate(HEADER_BYTES + payload.size)
            buffer.put(MAGIC)
            buffer.putShort(version.toShort())
            buffer.putInt(payload.size)
            buffer.put(sha256(payload))
            buffer.put(payload)
            return buffer.array()
        }

        fun sha256(bytes: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(bytes)

        /** The status of an envelope's first bytes: newer, ours, or not one. */
        fun headerStatus(head: ByteArray): String {
            if (head.size < 6) return "corrupt"
            for (i in 0 until 4) if (head[i] != MAGIC[i]) return "corrupt"
            val version = ByteBuffer.wrap(head, 4, 2).short.toInt() and 0xffff
            return when {
                version > ENVELOPE_VERSION -> "newer"
                version == ENVELOPE_VERSION -> "ok"
                else -> "corrupt"
            }
        }

        /** `ok` with the payload, `corrupt` or `newer`. */
        fun decode(bytes: ByteArray): Pair<String, String?> {
            val head = headerStatus(bytes)
            if (head != "ok") return head to null
            if (bytes.size < HEADER_BYTES) return "corrupt" to null
            val buffer = ByteBuffer.wrap(bytes)
            buffer.position(6)
            val length = buffer.int.toLong() and 0xffffffffL
            if (length > MAX_PAYLOAD_BYTES || HEADER_BYTES + length != bytes.size.toLong()) {
                return "corrupt" to null
            }
            val checksum = bytes.copyOfRange(10, HEADER_BYTES)
            val payload = bytes.copyOfRange(HEADER_BYTES, bytes.size)
            if (!MessageDigest.isEqual(checksum, sha256(payload))) return "corrupt" to null
            val text = try {
                Charsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(payload))
                    .toString()
            } catch (e: CharacterCodingException) {
                return "corrupt" to null
            }
            return "ok" to text
        }
    }

    private val statePath get() = File(dir, STATE_FILE).path
    private val tempPath get() = File(dir, TEMP_FILE).path
    private val recoveryPath get() = File(dir, RECOVERY_FILE).path

    /** One file: `absent`, `ok` (with payload), `corrupt`, `newer` or `io_error`. */
    fun readFile(path: String): Pair<String, String?> {
        val size = try {
            ops.size(path) ?: return "absent" to null
        } catch (e: Exception) {
            return "io_error" to null
        }
        return try {
            if (size > HEADER_BYTES + MAX_PAYLOAD_BYTES) {
                // Bounded before allocation: only the header is read, to keep
                // a newer format untouched.
                val head = headerStatus(ops.readPrefix(path, 6))
                (if (head == "newer") "newer" else "corrupt") to null
            } else {
                decode(ops.readPrefix(path, size.toInt()))
            }
        } catch (e: Exception) {
            "io_error" to null
        }
    }

    fun read(): Map<String, Any?> {
        val (main, mainPayload) = readFile(statePath)
        val (tmp, tmpPayload) = readFile(tempPath)
        val (recovery, recoveryPayload) = readFile(recoveryPath)
        return mapOf(
            "main" to main,
            "mainPayload" to mainPayload,
            "tmp" to tmp,
            "tmpPayload" to tmpPayload,
            "rtmp" to recovery,
            "rtmpPayload" to recoveryPayload,
        )
    }

    private fun answer(status: String, stage: String) = mapOf("status" to status, "stage" to stage)

    private fun isNewerOnDisk(path: String): Boolean {
        val size = ops.size(path) ?: return false
        if (size < 6) return false
        return headerStatus(ops.readPrefix(path, 6)) == "newer"
    }

    /**
     * [inPlace] `false`: stage through `.tmp`, then rename (every ordinary
     * commit). `true`: write into the unreadable state file itself; neither
     * `.tmp` nor `.rtmp` is opened (I2-W2-A, [commitInPlace]).
     */
    fun commit(payloadText: String, inPlace: Boolean = false): Map<String, String> {
        val payload = payloadText.toByteArray(Charsets.UTF_8)
        if (payload.size > MAX_PAYLOAD_BYTES) return answer("failed", "too_large")
        val stagingPath = tempPath
        try {
            if (isNewerOnDisk(statePath) || isNewerOnDisk(tempPath) || isNewerOnDisk(recoveryPath)) {
                return answer("refused_newer", "check")
            }
        } catch (e: Exception) {
            return answer("failed", "check")
        }
        val envelope = encode(payload)
        if (inPlace) return commitInPlace(envelope)
        reconfirmBeforeStaging()?.let { return it }

        // Steps 1–2: the whole envelope to the staging file, synced.
        val fd = try {
            ops.openForWrite(stagingPath)
        } catch (e: Exception) {
            return answer("failed", "create")
        }
        try {
            var offset = 0
            while (offset < envelope.size) {
                val n = ops.write(fd, envelope, offset, envelope.size - offset)
                if (n <= 0) throw ErrnoException("write", OsConstants.EIO)
                offset += n
            }
        } catch (e: Exception) {
            closeQuietly(fd)
            return answer("failed", "write")
        }
        try {
            ops.sync(fd)
        } catch (e: Exception) {
            closeQuietly(fd)
            return answer("failed", "sync")
        }
        try {
            ops.close(fd)
        } catch (e: Exception) {
            return answer("failed", "close")
        }

        // Step 3: the atomic replacement.
        try {
            ops.rename(stagingPath, statePath)
        } catch (e: Exception) {
            // rename(2) either happened or not. If the temporary file is
            // still there, it didn't: a known failure. Otherwise unknown.
            val tempStillThere = try {
                ops.size(stagingPath) != null
            } catch (e2: Exception) {
                false
            }
            return if (tempStillThere) answer("failed", "rename") else answer("uncertain", "rename")
        }

        // Step 4: the directory, so the rename itself is durable.
        val dirFd = try {
            ops.openDirectory(dir.path)
        } catch (e: Exception) {
            return answer("applied_unconfirmed", "dir_open")
        }
        try {
            ops.syncDirectory(dirFd)
        } catch (e: ErrnoException) {
            closeQuietly(dirFd)
            val stage = if (e.errno == OsConstants.EINVAL) "dir_sync_einval" else "dir_sync"
            return answer("applied_unconfirmed", stage)
        } catch (e: Exception) {
            closeQuietly(dirFd)
            return answer("applied_unconfirmed", "dir_sync")
        }
        closeQuietly(dirFd)
        return answer("ok", "done")
    }

    /**
     * I2-DUR-1: the barrier before an ordinary commit may truncate `.tmp`.
     * `null` when staging may proceed; otherwise the `failed` answer, with
     * nothing written.
     *
     * Needed only while `.tmp` holds a valid envelope (an absent or corrupt
     * one holds nothing to destroy). The state file must then be a valid
     * envelope — reconfirmed by a read-only open, `fsync`, close and a
     * directory `fsync` — or be absent: under the protocol a missing state
     * file beside a valid `.tmp` is a never-committed first opt-in (A-36), with
     * nothing to confirm. A corrupt or unreadable one fails closed: recovery,
     * not an ordinary commit, handles it.
     */
    private fun reconfirmBeforeStaging(): Map<String, String>? {
        val (tmpStatus, _) = readFile(tempPath)
        if (tmpStatus == "io_error") return answer("failed", "barrier_check")
        if (tmpStatus != "ok") return null
        when (readFile(statePath).first) {
            "absent" -> return null
            "ok" -> {}
            else -> return answer("failed", "barrier_invalid_main")
        }
        val fd = try {
            ops.openExisting(statePath)
        } catch (e: Exception) {
            return answer("failed", "barrier_open")
        }
        try {
            ops.sync(fd)
        } catch (e: Exception) {
            closeQuietly(fd)
            return answer("failed", "barrier_sync")
        }
        try {
            ops.close(fd)
        } catch (e: Exception) {
            return answer("failed", "barrier_close")
        }
        val dirFd = try {
            ops.openDirectory(dir.path)
        } catch (e: Exception) {
            return answer("failed", "barrier_dir_open")
        }
        try {
            ops.syncDirectory(dirFd)
        } catch (e: ErrnoException) {
            closeQuietly(dirFd)
            val stage = if (e.errno == OsConstants.EINVAL) "barrier_dir_sync_einval" else "barrier_dir_sync"
            return answer("failed", stage)
        } catch (e: Exception) {
            closeQuietly(dirFd)
            return answer("failed", "barrier_dir_sync")
        }
        closeQuietly(dirFd)
        return null
    }

    /**
     * I2-W2-A: the recovery commit, written into the state file in place.
     * Dart uses it only while the state file is unreadable or missing, and
     * only until a commit is confirmed: the file then holds no trustworthy
     * credential, so truncating it destroys nothing recoverable, while every
     * staging file — the credential sources — is left untouched.
     *
     * Answers exactly what is known:
     * - `failed`: nothing usable reached the file — it could not be opened, or
     *   the write stopped short (a truncated or partial envelope stays
     *   unreadable: its length and checksum can't match);
     * - `uncertain`: the whole envelope was written but its file sync or
     *   close failed — it may or may not be there, or durable;
     * - `applied_unconfirmed`: written, synced and closed, but the directory
     *   sync failed or is unsupported (`EINVAL` included — never `ok`);
     * - `ok`: only once the directory sync succeeded.
     */
    private fun commitInPlace(envelope: ByteArray): Map<String, String> {
        val fd = try {
            ops.openForWrite(statePath)
        } catch (e: Exception) {
            return answer("failed", "inplace_create")
        }
        try {
            var offset = 0
            while (offset < envelope.size) {
                val n = ops.write(fd, envelope, offset, envelope.size - offset)
                if (n <= 0) throw ErrnoException("write", OsConstants.EIO)
                offset += n
            }
        } catch (e: Exception) {
            closeQuietly(fd)
            return answer("failed", "inplace_write")
        }
        try {
            ops.sync(fd)
        } catch (e: Exception) {
            closeQuietly(fd)
            return answer("uncertain", "inplace_sync")
        }
        try {
            ops.close(fd)
        } catch (e: Exception) {
            return answer("uncertain", "inplace_close")
        }
        val dirFd = try {
            ops.openDirectory(dir.path)
        } catch (e: Exception) {
            return answer("applied_unconfirmed", "dir_open")
        }
        try {
            ops.syncDirectory(dirFd)
        } catch (e: ErrnoException) {
            closeQuietly(dirFd)
            val stage = if (e.errno == OsConstants.EINVAL) "dir_sync_einval" else "dir_sync"
            return answer("applied_unconfirmed", stage)
        } catch (e: Exception) {
            closeQuietly(dirFd)
            return answer("applied_unconfirmed", "dir_sync")
        }
        closeQuietly(dirFd)
        return answer("ok", "done")
    }

    private fun closeQuietly(fd: FileDescriptor) {
        try {
            ops.close(fd)
        } catch (e: Exception) {
            // Nothing further depends on it.
        }
    }
}

/** The file operations the store uses: injectable, so a debug self-test can fail each step. */
interface UsageFileOps {
    /** Size in bytes, or `null` if absent. Throws on any other error. */
    fun size(path: String): Long?
    fun readPrefix(path: String, count: Int): ByteArray
    fun openForWrite(path: String): FileDescriptor

    /**
     * Opens an existing file read-only, never truncating or creating it
     * (I2-DUR-1: to `fsync` the state file before `.tmp` may be truncated).
     * By default the same `O_RDONLY` open as [openDirectory].
     */
    fun openExisting(path: String): FileDescriptor = openDirectory(path)
    fun write(fd: FileDescriptor, bytes: ByteArray, offset: Int, count: Int): Int
    fun sync(fd: FileDescriptor)
    fun close(fd: FileDescriptor)
    fun rename(from: String, to: String)
    fun openDirectory(path: String): FileDescriptor
    fun syncDirectory(fd: FileDescriptor)
}

/** `android.system.Os` (API 21+): `fsync` on a file and on a directory, `rename(2)`. */
object RealUsageFileOps : UsageFileOps {
    override fun size(path: String): Long? = try {
        Os.stat(path).st_size
    } catch (e: ErrnoException) {
        if (e.errno == OsConstants.ENOENT) null else throw e
    }

    override fun readPrefix(path: String, count: Int): ByteArray {
        val fd = Os.open(path, OsConstants.O_RDONLY, 0)
        try {
            val out = ByteArray(count)
            var offset = 0
            while (offset < count) {
                val n = Os.read(fd, out, offset, count - offset)
                if (n <= 0) break
                offset += n
            }
            return if (offset == count) out else out.copyOf(offset)
        } finally {
            Os.close(fd)
        }
    }

    override fun openForWrite(path: String): FileDescriptor =
        Os.open(path, OsConstants.O_WRONLY or OsConstants.O_CREAT or OsConstants.O_TRUNC, 384) // 0600

    override fun openExisting(path: String): FileDescriptor = Os.open(path, OsConstants.O_RDONLY, 0)

    override fun write(fd: FileDescriptor, bytes: ByteArray, offset: Int, count: Int): Int =
        Os.write(fd, bytes, offset, count)

    override fun sync(fd: FileDescriptor) = Os.fsync(fd)

    override fun close(fd: FileDescriptor) = Os.close(fd)

    override fun rename(from: String, to: String) = Os.rename(from, to)

    override fun openDirectory(path: String): FileDescriptor = Os.open(path, OsConstants.O_RDONLY, 0)

    override fun syncDirectory(fd: FileDescriptor) = Os.fsync(fd)
}

/**
 * The channel `com.thirty.app/usage_state`. Registering it creates nothing:
 * the store, its directory and its thread exist only from the first call.
 */
object UsageStateChannel {
    private const val SELF_TEST_CLASS = "com.thirty.app.thirty.UsageStateSelfTest"

    fun register(messenger: BinaryMessenger, context: Context) {
        val appContext = context.applicationContext
        val executor: ExecutorService by lazy {
            Executors.newSingleThreadExecutor { r -> Thread(r, "usage-state").apply { isDaemon = true } }
        }
        val store by lazy { UsageStateStore(appContext.noBackupFilesDir) }
        val main = Handler(Looper.getMainLooper())
        MethodChannel(messenger, UsageStateStore.CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> executor.execute {
                    val answer = try {
                        store.read()
                    } catch (e: Exception) {
                        mapOf("main" to "io_error", "tmp" to "io_error", "rtmp" to "io_error")
                    }
                    main.post { result.success(answer) }
                }
                "commit" -> {
                    val payload = call.argument<String>("payload")
                    if (payload == null) {
                        result.error("bad_request", null, null)
                    } else {
                        executor.execute {
                            val answer = try {
                                store.commit(payload, call.argument<Boolean>("inPlace") == true)
                            } catch (e: Exception) {
                                mapOf("status" to "uncertain", "stage" to "unexpected")
                            }
                            main.post { result.success(answer) }
                        }
                    }
                }
                // A-52: the fault-injection self-test exists only in debug
                // builds (src/debug); profile and release builds don't
                // contain it, so this answers "not implemented" there.
                "selfTest" -> {
                    val debuggable = (appContext.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                    if (!debuggable) {
                        result.notImplemented()
                    } else {
                        executor.execute {
                            val report = try {
                                Class.forName(SELF_TEST_CLASS)
                                    .getMethod("run", Context::class.java)
                                    .invoke(null, appContext) as String?
                            } catch (e: Throwable) {
                                null
                            }
                            main.post {
                                if (report == null) result.notImplemented() else result.success(report)
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
