package com.thirty.app.thirty

import android.content.Context
import android.system.ErrnoException
import android.system.OsConstants
import java.io.File
import java.io.FileDescriptor
import java.security.MessageDigest
import java.util.IdentityHashMap

/**
 * A-52 — the usage-state store's device self-test (P1 Option A, I-2).
 *
 * **Debug builds only.** This file lives in `src/debug`: profile and release
 * builds don't contain it, so their `selfTest` call answers "not
 * implemented". It runs only when a debug harness calls the channel.
 *
 * It works in its own directory, `noBackupFilesDir/usage_state_selftest`,
 * on the same filesystem as the real store, and never touches the real
 * `usage_state_v2`. It uses synthetic payloads only.
 *
 * Faults are **simulated** through [UsageFileOps]: an operation fails with a
 * given errno, writes only part of its bytes, or is abandoned at a crash
 * point (the files are left exactly as a process kill at that point would
 * leave them; the process is not killed). Every read and write is real I/O
 * on the device.
 */
object UsageStateSelfTest {
    private class Faults(
        val failAt: String? = null,
        val errno: Int = OsConstants.EIO,
        /** `partial`: the write stores half its bytes, then fails. */
        val partial: Boolean = false,
        /** `renameThenFail`: the rename happens, then reports an error. */
        val renameThenFail: Boolean = false,
        /** I2-DUR-1: fail only the [nth] occurrence of [failAt] (from 1); 0 = every one. */
        val nth: Int = 0,
    ) : UsageFileOps {
        private val real = RealUsageFileOps

        /** I2-DUR-1: every operation, in order, with the file it touched. */
        val trace = mutableListOf<String>()
        private val names = IdentityHashMap<FileDescriptor, String>()
        private val seen = mutableMapOf<String, Int>()
        private fun n(path: String) = File(path).name

        private fun maybeFail(stage: String) {
            if (failAt != stage) return
            val k = (seen[stage] ?: 0) + 1
            seen[stage] = k
            if (nth == 0 || nth == k) {
                trace.add("$stage:FAILED")
                throw ErrnoException(stage, errno)
            }
        }

        override fun size(path: String): Long? = real.size(path)
        override fun readPrefix(path: String, count: Int) =
            real.readPrefix(path, count).also { trace.add("read:${n(path)}") }

        override fun openForWrite(path: String): FileDescriptor {
            maybeFail("create")
            return real.openForWrite(path).also {
                names[it] = n(path)
                trace.add("openTrunc:${n(path)}")
            }
        }

        override fun openExisting(path: String): FileDescriptor {
            maybeFail("open_existing")
            return real.openExisting(path).also {
                names[it] = n(path)
                trace.add("openExisting:${n(path)}")
            }
        }

        override fun write(fd: FileDescriptor, bytes: ByteArray, offset: Int, count: Int): Int {
            if (failAt == "write") {
                if (partial) real.write(fd, bytes, offset, count / 2)
                throw ErrnoException("write", errno)
            }
            return real.write(fd, bytes, offset, count).also { trace.add("write:${names[fd]}") }
        }

        override fun sync(fd: FileDescriptor) {
            maybeFail("sync")
            real.sync(fd)
            trace.add("fsync:${names[fd]}")
        }

        /** `close`: the descriptor is closed, then an error is reported (I2-W2-A). */
        override fun close(fd: FileDescriptor) {
            real.close(fd)
            trace.add("close:${names[fd]}")
            maybeFail("close")
        }
        override fun rename(from: String, to: String) {
            if (renameThenFail) {
                real.rename(from, to)
                throw ErrnoException("rename", OsConstants.EIO)
            }
            maybeFail("rename")
            real.rename(from, to)
            trace.add("rename:${n(from)}>${n(to)}")
        }

        override fun openDirectory(path: String): FileDescriptor {
            maybeFail("dir_open")
            return real.openDirectory(path).also {
                names[it] = "dir"
                trace.add("openDir")
            }
        }

        override fun syncDirectory(fd: FileDescriptor) {
            maybeFail("dir_sync")
            real.syncDirectory(fd)
            trace.add("fsync:dir")
        }
    }

    private class Report {
        val lines = mutableListOf<String>()
        var passed = 0
        var failed = 0

        fun check(case: String, expected: Any?, observed: Any?) {
            val ok = expected == observed
            if (ok) passed++ else failed++
            lines.add(
                "{\"case\":${q(case)},\"expected\":${q(expected.toString())}," +
                    "\"observed\":${q(observed.toString())},\"pass\":$ok}",
            )
        }

        /** I2-DUR-1: a recorded trace; not a check, not counted. */
        fun note(case: String, text: String) {
            lines.add("{\"note\":${q(case)},\"trace\":${q(text)}}")
        }

        private fun q(s: String) = "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
    }

    private fun payload(label: String) =
        "{\"format\":1,\"seq\":1,\"generation\":0,\"sharing\":null,\"erasures\":[],\"notice\":null,\"x\":\"$label\"}"

    private fun digest(file: File): String =
        if (!file.exists()) "absent"
        else MessageDigest.getInstance("SHA-256").digest(file.readBytes())
            .joinToString("") { "%02x".format(it) }

    @JvmStatic
    fun run(context: Context): String {
        val dir = File(context.noBackupFilesDir, "usage_state_selftest")
        dir.deleteRecursively()
        dir.mkdirs()
        val main = File(dir, UsageStateStore.STATE_FILE)
        val tmp = File(dir, UsageStateStore.TEMP_FILE)
        val r = Report()
        fun store(f: Faults = Faults()) = UsageStateStore(dir, f)
        fun state(): String {
            val m = store().read()
            return "${m["main"]}/${m["tmp"]}"
        }
        fun mainPayload() = store().read()["mainPayload"]

        // 1. Nothing yet.
        r.check("absent", "absent/absent", state())

        // 2. A confirmed commit.
        r.check("commit ok", "ok", store().commit(payload("A"))["status"])
        r.check("commit ok: read", "ok/absent", state())
        r.check("commit ok: payload", payload("A"), mainPayload())
        val afterA = digest(main)

        // 3. Each failure before the rename: previous file intact, `failed`.
        for ((stage, faults) in listOf(
            "create" to Faults(failAt = "create"),
            "write" to Faults(failAt = "write"),
            "write_partial" to Faults(failAt = "write", partial = true),
            "sync" to Faults(failAt = "sync"),
            "close" to Faults(failAt = "close"),
            "rename" to Faults(failAt = "rename", errno = OsConstants.EACCES),
        )) {
            tmp.delete()
            val answer = store(faults).commit(payload("B-$stage"))
            r.check("fail $stage: status", "failed", answer["status"])
            r.check("fail $stage: previous intact", afterA, digest(main))
            r.check("fail $stage: payload still A", payload("A"), mainPayload())
            val expectTmp = if (stage == "create") "absent" else "present"
            r.check("fail $stage: tmp evidence", expectTmp, if (tmp.exists()) "present" else "absent")
            r.check("fail $stage: read", "ok/" + (if (stage == "create") "absent" else if (stage == "write" || stage == "write_partial") "corrupt" else "ok"), state())
        }

        // 4. Repeated interruption during recovery: the evidence never
        //    disappears until a complete commit replaces the state file.
        tmp.delete()
        store(Faults(failAt = "write", partial = true)).commit(payload("withdrawal"))
        r.check("recovery: interrupted withdrawal leaves evidence", "ok/corrupt", state())
        store(Faults(failAt = "write", partial = true)).commit(payload("recovery-1"))
        r.check("recovery: 1st interrupted recovery keeps evidence", "ok/corrupt", state())
        store(Faults(failAt = "create")).commit(payload("recovery-2"))
        r.check("recovery: 2nd interrupted recovery keeps evidence", "ok/corrupt", state())
        store(Faults(failAt = "sync")).commit(payload("recovery-3"))
        r.check("recovery: 3rd interrupted recovery keeps evidence", true, tmp.exists())
        r.check("recovery: state still A throughout", payload("A"), mainPayload())
        r.check("recovery: complete commit", "ok", store().commit(payload("OFF"))["status"])
        r.check("recovery: evidence consumed only by the rename", "ok/absent", state())
        r.check("recovery: payload OFF", payload("OFF"), mainPayload())

        // 5. Failures at or after the replacement.
        val renamedThenError = store(Faults(renameThenFail = true)).commit(payload("C"))
        r.check("rename applied then error: uncertain", "uncertain", renamedThenError["status"])
        r.check("rename applied then error: new state on disk", payload("C"), mainPayload())
        val dirOpen = store(Faults(failAt = "dir_open")).commit(payload("D"))
        r.check("dir open failure: applied_unconfirmed", "applied_unconfirmed/dir_open", "${dirOpen["status"]}/${dirOpen["stage"]}")
        val dirSync = store(Faults(failAt = "dir_sync")).commit(payload("E"))
        r.check("dir fsync EIO: applied_unconfirmed", "applied_unconfirmed/dir_sync", "${dirSync["status"]}/${dirSync["stage"]}")
        val einval = store(Faults(failAt = "dir_sync", errno = OsConstants.EINVAL)).commit(payload("F"))
        r.check("dir fsync EINVAL: never ok", "applied_unconfirmed/dir_sync_einval", "${einval["status"]}/${einval["stage"]}")
        r.check("dir fsync EINVAL: replacement visible", payload("F"), mainPayload())

        // 6. Crash points (simulated: operation abandoned, files as a kill leaves them).
        store().commit(payload("G"))
        tmp.delete()
        store(Faults(failAt = "create")).commit(payload("CP1"))
        r.check("CP1: before tmp created", "ok/absent", state())
        store(Faults(failAt = "write", partial = true)).commit(payload("CP2"))
        r.check("CP2: tmp partly written", "ok/corrupt", state())
        tmp.delete()
        store(Faults(failAt = "rename")).commit(payload("CP3"))
        r.check("CP3: tmp synced, before rename", "ok/ok", state())
        r.check("CP3: state still G", payload("G"), mainPayload())
        r.check("CP3: tmp holds the complete new state", payload("CP3"), store().read()["tmpPayload"])
        tmp.delete()
        store(Faults(failAt = "dir_sync")).commit(payload("CP4"))
        r.check("CP4: after rename, before dir fsync", "ok/absent", state())
        r.check("CP4: new state read", payload("CP4"), mainPayload())

        // 7. Corruption.
        store().commit(payload("H"))
        val good = main.readBytes()
        main.writeBytes(good.copyOf(good.size - 3))
        r.check("truncated envelope", "corrupt/absent", state())
        main.writeBytes(good.copyOf().also { it[it.size - 2] = (it[it.size - 2].toInt() xor 0x01).toByte() })
        r.check("bit-flipped payload", "corrupt/absent", state())
        main.writeBytes(good.copyOf().also { it[12] = (it[12].toInt() xor 0x80).toByte() })
        r.check("bit-flipped checksum", "corrupt/absent", state())
        main.writeBytes(good.copyOf().also { it[0] = 0x58 })
        r.check("bad magic", "corrupt/absent", state())
        main.writeBytes(good.copyOf().also { it[9] = (it[9] + 1).toByte() })
        r.check("length mismatch", "corrupt/absent", state())
        val badUtf8 = byteArrayOf(0x7b, 0xc3.toByte(), 0x28, 0x7d)
        main.writeBytes(UsageStateStore.encode(badUtf8))
        r.check("invalid UTF-8 with valid checksum", "corrupt/absent", state())
        main.writeBytes(ByteArray(UsageStateStore.HEADER_BYTES + UsageStateStore.MAX_PAYLOAD_BYTES + 100))
        r.check("oversized file, bounded before allocation", "corrupt/absent", state())

        // 8. A newer format is never touched.
        val newer = UsageStateStore.encode(payload("future").toByteArray(), version = 2)
        main.writeBytes(newer)
        val before = digest(main)
        r.check("newer format: read", "newer/absent", state())
        r.check("newer format: commit refused", "refused_newer", store().commit(payload("I"))["status"])
        r.check("newer format: bytes unchanged", before, digest(main))
        r.check("newer format: no tmp written", false, tmp.exists())

        // 9. A complete leftover temporary file next to a good state file.
        main.delete()
        store().commit(payload("J"))
        tmp.writeBytes(UsageStateStore.encode(payload("K").toByteArray()))
        r.check("leftover tmp: interrupted", "ok/ok", state())
        r.check("leftover tmp: read deletes nothing", true, tmp.exists())

        // 10. I2-W2-A: a recovery commit is written in place into the
        //     unreadable (or missing) state file. Neither staging file is
        //     opened, so every valid source of credentials — `.tmp`, `.rtmp`
        //     or both — stays byte for byte intact at every fault boundary,
        //     checked after each fault with a fresh store's read.
        val rtmp = File(dir, UsageStateStore.RECOVERY_FILE)
        val corruptState = byteArrayOf(0x54, 0x55, 0x53, 0x32, 0, 1, 0, 0, 0, 9, 7, 7)
        val corruptStaging = byteArrayOf(0x54, 0x55, 0x53, 0x32, 0, 1, 0, 0, 0, 5)
        fun envelope(label: String) = UsageStateStore.encode(payload(label).toByteArray())

        /** One source file's set-up: `valid` (with [label]), `corrupt` or `absent`. */
        class Source(val file: File, val kind: String, val label: String) {
            val bytes: ByteArray? = when (kind) {
                "valid" -> envelope(label)
                "corrupt" -> corruptStaging
                else -> null
            }

            fun write() {
                file.delete()
                bytes?.let { file.writeBytes(it) }
            }
        }

        /** "intact" if [source] is exactly as set up — bytes, and a fresh read's status and payload. */
        fun intact(source: Source, readKey: String): String {
            val expected = source.bytes
            if (expected == null) return if (source.file.exists()) "${source.file.name} created" else "intact"
            if (!source.file.exists()) return "${source.file.name} missing"
            if (!source.file.readBytes().contentEquals(expected)) return "${source.file.name} bytes changed"
            val fresh = store().read()
            if (source.kind == "corrupt") {
                return if (fresh[readKey] == "corrupt") "intact" else "${source.file.name} ${fresh[readKey]}"
            }
            if (fresh[readKey] != "ok") return "${source.file.name} ${fresh[readKey]}"
            return if (fresh[readKey + "Payload"] == payload(source.label)) "intact" else "${source.file.name} payload changed"
        }

        fun bothIntact(t: Source, rt: Source): String {
            val a = intact(t, "tmp")
            val b = intact(rt, "rtmp")
            return if (a == "intact" && b == "intact") "intact" else "$a/$b"
        }

        val boundaries = listOf(
            Triple("create", Faults(failAt = "create"), "failed"),
            Triple("truncate_then_write", Faults(failAt = "write"), "failed"),
            Triple("write_partial", Faults(failAt = "write", partial = true), "failed"),
            Triple("sync", Faults(failAt = "sync"), "uncertain"),
            Triple("close", Faults(failAt = "close"), "uncertain"),
            Triple("dir_open", Faults(failAt = "dir_open"), "applied_unconfirmed"),
            Triple("dir_sync", Faults(failAt = "dir_sync"), "applied_unconfirmed"),
            Triple("dir_sync_einval", Faults(failAt = "dir_sync", errno = OsConstants.EINVAL), "applied_unconfirmed"),
            Triple("none", Faults(), "ok"),
        )
        // The equivalence classes of a recovery's sources.
        for ((config, kinds) in listOf(
            "rtmp_only_corrupt_main" to Triple("corrupt", "corrupt", "valid"),
            "rtmp_only_absent_main" to Triple("absent", "absent", "valid"),
            "tmp_only" to Triple("corrupt", "valid", "absent"),
            "disjoint" to Triple("corrupt", "valid", "valid"),
        )) {
            val (mainKind, tKind, rtKind) = kinds
            for ((stage, faults, expected) in boundaries) {
                val t = Source(tmp, tKind, "TMP-$config")
                val rt = Source(rtmp, rtKind, "RTMP-$config")
                main.delete()
                if (mainKind == "corrupt") main.writeBytes(corruptState)
                t.write()
                rt.write()
                val mainBefore = digest(main)
                val answer = store(faults).commit(payload("REC-$config-$stage"), inPlace = true)
                val case = "W2-A $config $stage"
                r.check("$case: status", expected, answer["status"])
                r.check("$case: both sources intact (bytes + fresh read)", "intact", bothIntact(t, rt))
                val fresh = store().read()
                when (stage) {
                    "create" -> r.check("$case: state file untouched", mainBefore, digest(main))
                    "truncate_then_write", "write_partial" ->
                        r.check("$case: state file unreadable", "corrupt", fresh["main"])
                    else -> r.check(
                        "$case: state file holds the recovery",
                        "ok:" + payload("REC-$config-$stage"),
                        "${fresh["main"]}:${fresh["mainPayload"]}",
                    )
                }
            }
        }

        // Repeated interruption of the same recovery, then success: both
        // sources never change, and afterwards the valid state file is read
        // first while the stale sources stay as they were.
        for (config in listOf("disjoint", "rtmp_only_absent_main")) {
            val t = Source(tmp, if (config == "disjoint") "valid" else "absent", "TMP-R-$config")
            val rt = Source(rtmp, "valid", "RTMP-R-$config")
            main.delete()
            if (config == "disjoint") main.writeBytes(corruptState)
            t.write()
            rt.write()
            for ((i, fault) in listOf(
                Faults(failAt = "write", partial = true),
                Faults(failAt = "create"),
                Faults(failAt = "sync"),
                Faults(failAt = "write"),
                Faults(failAt = "close"),
                Faults(failAt = "dir_sync", errno = OsConstants.EINVAL),
            ).withIndex()) {
                store(fault).commit(payload("REP-$config-$i"), inPlace = true)
                r.check("W2-A repeated $config: interruption ${i + 1}", "intact", bothIntact(t, rt))
            }
            r.check("W2-A repeated $config: confirmed", "ok", store().commit(payload("REP-$config-OK"), inPlace = true)["status"])
            r.check("W2-A repeated $config: durable recovery", "ok:" + payload("REP-$config-OK"), "${store().read()["main"]}:${store().read()["mainPayload"]}")
            r.check("W2-A repeated $config: sources still intact", "intact", bothIntact(t, rt))
        }

        // The overflow release (counterexample B): `.tmp` holds IDs 0–7,
        // `.rtmp` holds ID 8; the release (IDs 1–8) is retried through every
        // boundary, then confirmed. ID 8's only copy never changes.
        run {
            val t = Source(tmp, "valid", "OVERFLOW-TMP-IDS-0-7")
            val rt = Source(rtmp, "valid", "OVERFLOW-RTMP-ID-8")
            main.writeBytes(corruptState)
            t.write()
            rt.write()
            for ((stage, faults, expected) in boundaries.dropLast(1)) {
                val answer = store(faults).commit(payload("RELEASE-IDS-1-8"), inPlace = true)
                r.check("W2-A overflow release $stage: status", expected, answer["status"])
                r.check("W2-A overflow release $stage: ID 8 copy intact", "intact", intact(rt, "rtmp"))
                r.check("W2-A overflow release $stage: IDs 0-7 copy intact", "intact", intact(t, "tmp"))
            }
            r.check("W2-A overflow release: confirmed", "ok", store().commit(payload("RELEASE-IDS-1-8"), inPlace = true)["status"])
            r.check("W2-A overflow release: durable", payload("RELEASE-IDS-1-8"), mainPayload())
            r.check("W2-A overflow release: ID 8 copy still intact", "intact", intact(rt, "rtmp"))
        }

        // Reference: staging through `.rtmp` (the I2-W1 recovery mechanism)
        // truncates it on open, destroying a sole copy before any write.
        run {
            val rt = Source(rtmp, "valid", "SOLE-RTMP")
            rt.write()
            val fd = RealUsageFileOps.openForWrite(rtmp.path)
            RealUsageFileOps.close(fd)
            r.check("W2-A reference: opening .rtmp for staging destroys the sole copy", "rtmp bytes changed", intact(rt, "rtmp").replace("usage_state_v2.", ""))
        }

        // A newer format anywhere: the in-place commit is refused and nothing changes.
        for (which in listOf("main", "tmp", "rtmp")) {
            main.writeBytes(corruptState)
            Source(tmp, "valid", "TMP-NEWER").write()
            Source(rtmp, "valid", "RTMP-NEWER").write()
            val target = when (which) {
                "main" -> main
                "tmp" -> tmp
                else -> rtmp
            }
            target.writeBytes(UsageStateStore.encode(payload("future").toByteArray(), version = 2))
            val before = listOf(main, tmp, rtmp).map { digest(it) }
            r.check("W2-A newer $which: read", "newer", store().read()[which])
            r.check(
                "W2-A newer $which: in-place commit refused",
                "refused_newer",
                store().commit(payload("R"), inPlace = true)["status"],
            )
            r.check("W2-A newer $which: no file changed", before, listOf(main, tmp, rtmp).map { digest(it) })
        }

        // 11. I2-DUR-1: before an ordinary commit may truncate a valid `.tmp`,
        //     the existing state file is reconfirmed (validated, opened
        //     read-only, fsynced, closed, directory fsynced). The state file
        //     here is complete but never confirmed durable; `.tmp` holds the
        //     last durable copy of a credential.
        val tmpName = UsageStateStore.TEMP_FILE
        val mainName = UsageStateStore.STATE_FILE
        fun durSetUp(mainKind: String, withRtmp: Boolean): Pair<Source, Source> {
            for (f in listOf(main, tmp, rtmp)) f.delete()
            when (mainKind) {
                "valid" -> main.writeBytes(envelope("DUR-MAIN-COMPLETE-UNCONFIRMED"))
                "corrupt" -> main.writeBytes(corruptState)
            }
            val t = Source(tmp, "valid", "DUR-TMP-SOLE-K")
            val rt = Source(rtmp, if (withRtmp) "valid" else "absent", "DUR-RTMP")
            t.write()
            rt.write()
            return t to rt
        }
        // Fault injectors count occurrences: a fresh one for every commit.
        val barrierFaults = listOf<Triple<String, () -> Faults, String>>(
            Triple("open", { Faults(failAt = "open_existing") }, "barrier_open"),
            Triple("fsync", { Faults(failAt = "sync", nth = 1) }, "barrier_sync"),
            Triple("close", { Faults(failAt = "close", nth = 1) }, "barrier_close"),
            Triple("dir_open", { Faults(failAt = "dir_open", nth = 1) }, "barrier_dir_open"),
            Triple("dir_fsync_eio", { Faults(failAt = "dir_sync", nth = 1) }, "barrier_dir_sync"),
            Triple("dir_fsync_einval", { Faults(failAt = "dir_sync", nth = 1, errno = OsConstants.EINVAL) }, "barrier_dir_sync_einval"),
        )
        for (withRtmp in listOf(false, true)) {
            for ((name, makeFaults, stage) in barrierFaults) {
                val faults = makeFaults()
                val (t, rt) = durSetUp("valid", withRtmp)
                val mainBefore = digest(main)
                val answer = store(faults).commit(payload("ORD-$name"))
                val case = "DUR-1 barrier $name${if (withRtmp) " (with .rtmp)" else ""}"
                r.check("$case: failed, not confirmed", "failed/$stage", "${answer["status"]}/${answer["stage"]}")
                r.check("$case: .tmp/.rtmp intact (bytes + fresh read)", "intact", bothIntact(t, rt))
                r.check("$case: no O_TRUNC of .tmp", false, faults.trace.contains("openTrunc:$tmpName"))
                r.check("$case: state file unchanged", mainBefore, digest(main))
            }
        }
        // A corrupt state file is never "reconfirmed": it fails closed.
        run {
            val (t, rt) = durSetUp("corrupt", true)
            val faults = Faults()
            val answer = store(faults).commit(payload("ORD-INVALID"))
            r.check("DUR-1 invalid state file: refused", "failed/barrier_invalid_main", "${answer["status"]}/${answer["stage"]}")
            r.check("DUR-1 invalid state file: .tmp/.rtmp intact", "intact", bothIntact(t, rt))
            r.check("DUR-1 invalid state file: no O_TRUNC of .tmp", false, faults.trace.contains("openTrunc:$tmpName"))
        }
        // Success: the exact order, then ordinary staging.
        run {
            durSetUp("valid", true)
            val faults = Faults()
            val answer = store(faults).commit(payload("ORD-OK"))
            r.check("DUR-1 reconfirmed: ordinary commit ok", "ok", answer["status"])
            val tr = faults.trace
            val trunc = tr.indexOf("openTrunc:$tmpName")
            val open = tr.indexOf("openExisting:$mainName")
            val validate = tr.subList(0, maxOf(open, 0)).lastIndexOf("read:$mainName")
            val fsyncMain = tr.indexOf("fsync:$mainName")
            val closeMain = tr.indexOf("close:$mainName")
            val fsyncDir = tr.indexOf("fsync:dir")
            val ordered = validate in 0 until open && open < fsyncMain && fsyncMain < closeMain &&
                closeMain < fsyncDir && fsyncDir < trunc
            r.check(
                "DUR-1 reconfirmed: order validate < openExisting(M) < fsync(M) < close(M) < fsync(dir) < O_TRUNC(.tmp)",
                true,
                ordered,
            )
            r.check("DUR-1 reconfirmed: M opened only read-only before staging", false, tr.subList(0, trunc).contains("openTrunc:$mainName"))
            r.note("DUR-1 reconfirmed: operation trace", tr.joinToString(" "))
            r.check("DUR-1 reconfirmed: new state durable", "ok:" + payload("ORD-OK"), "${store().read()["main"]}:${store().read()["mainPayload"]}")
        }
        // No barrier where there is nothing to destroy or nothing to confirm.
        run {
            for (f in listOf(main, tmp, rtmp)) f.delete()
            main.writeBytes(envelope("DUR-MAIN"))
            val noTmp = Faults()
            r.check("DUR-1 no .tmp: ordinary commit ok", "ok", store(noTmp).commit(payload("ORD-NO-TMP"))["status"])
            r.check("DUR-1 no .tmp: no reconfirmation needed", false, noTmp.trace.contains("openExisting:$mainName"))
            main.delete()
            tmp.writeBytes(envelope("FIRST-OPT-IN-NEVER-COMMITTED"))
            val noMain = Faults()
            r.check("DUR-1 no state file (A-36): ordinary commit ok", "ok", store(noMain).commit(payload("ORD-NO-MAIN"))["status"])
            r.check("DUR-1 no state file (A-36): nothing to reconfirm", false, noMain.trace.contains("openExisting:$mainName"))
        }
        // Repeated failures across separate stores (restarts), then success.
        run {
            val (t, rt) = durSetUp("valid", true)
            for ((i, faults) in listOf(
                Faults(failAt = "open_existing"),
                Faults(failAt = "sync", nth = 1),
                Faults(failAt = "dir_sync", nth = 1, errno = OsConstants.EINVAL),
                Faults(failAt = "close", nth = 1),
            ).withIndex()) {
                val answer = store(faults).commit(payload("REP-$i"))
                r.check("DUR-1 repeated ${i + 1}: not ok", true, answer["status"] != "ok")
                r.check("DUR-1 repeated ${i + 1}: .tmp/.rtmp intact", "intact", bothIntact(t, rt))
            }
            r.check("DUR-1 repeated: then reconfirmed and committed", "ok", store().commit(payload("REP-OK"))["status"])
            r.check("DUR-1 repeated: durable state", payload("REP-OK"), mainPayload())
        }
        // A newly created state file whose directory entry was never confirmed.
        run {
            for (f in listOf(main, tmp, rtmp)) f.delete()
            val t = Source(tmp, "valid", "NEW-TMP-K")
            val rt = Source(rtmp, "valid", "NEW-RTMP")
            t.write()
            rt.write()
            val rec = store(Faults(failAt = "dir_sync")).commit(payload("NEW-RECOVERY"), inPlace = true)
            r.check("DUR-1 new state file: in-place recovery unconfirmed", "applied_unconfirmed", rec["status"])
            val faults = Faults(failAt = "dir_sync", nth = 1)
            val answer = store(faults).commit(payload("NEW-ORD"))
            r.check("DUR-1 new state file: ordinary commit refused", "failed/barrier_dir_sync", "${answer["status"]}/${answer["stage"]}")
            r.check("DUR-1 new state file: .tmp/.rtmp intact", "intact", bothIntact(t, rt))
            r.check("DUR-1 new state file: no O_TRUNC of .tmp", false, faults.trace.contains("openTrunc:$tmpName"))
            r.check("DUR-1 new state file: then ok", "ok", store().commit(payload("NEW-ORD-OK"))["status"])
        }
        // The byte-identical comparison probe (also run against b45b90de).
        for ((case, expected, observed) in UsageStateDurabilityProbe.run(context.noBackupFilesDir)) {
            if (expected == "trace") r.note(case, observed) else r.check(case, expected, observed)
        }

        dir.deleteRecursively()
        return "{\"passed\":${r.passed},\"failed\":${r.failed},\"cases\":[" + r.lines.joinToString(",") + "]}"
    }
}

// ── BEGIN UsageStateDurabilityProbe: byte-identical I2-DUR-1 comparison block ──
/**
 * I2-DUR-1 — the durability-ordering probe (debug builds only).
 *
 * It traces the real [UsageStateStore] through a [UsageFileOps] wrapper that
 * implements only the nine operations every candidate's store has, so these
 * same bytes compile and run against the I2-W2 candidate (b45b90de) and its
 * replacement.
 *
 * **The scenario.** The state file holds a complete envelope that was never
 * confirmed durable (an in-place recovery whose file sync failed), beside a
 * valid `.tmp` that is the last durable copy of an unresolved credential. An
 * ordinary commit follows.
 *
 * **The property.** `.tmp` may be opened with `O_TRUNC` only after the state
 * file was `fsync`ed and then its directory `fsync`ed — and if that
 * reconfirmation fails (`EINVAL` here), `.tmp` must stay byte for byte
 * intact.
 *
 * Real I/O in its own directory; the failure is simulated; synthetic
 * payloads only. Returns `(case, expected, observed)` triples; an expected
 * value of `trace` marks a recorded operation trace, not a check.
 */
object UsageStateDurabilityProbe {
    private class Trace(private val failDirSyncErrno: Int? = null) : UsageFileOps {
        val events = mutableListOf<String>()
        private val names = java.util.IdentityHashMap<FileDescriptor, String>()
        private val real = RealUsageFileOps
        private fun n(path: String) = File(path).name

        override fun size(path: String): Long? = real.size(path)
        override fun readPrefix(path: String, count: Int): ByteArray =
            real.readPrefix(path, count).also { events.add("read:${n(path)}") }

        override fun openForWrite(path: String): FileDescriptor {
            events.add("openTrunc:${n(path)}")
            return real.openForWrite(path).also { names[it] = n(path) }
        }

        override fun write(fd: FileDescriptor, bytes: ByteArray, offset: Int, count: Int): Int =
            real.write(fd, bytes, offset, count).also { events.add("write:${names[fd]}") }

        override fun sync(fd: FileDescriptor) {
            real.sync(fd)
            events.add("fsync:${names[fd] ?: "?"}")
        }

        override fun close(fd: FileDescriptor) {
            real.close(fd)
            events.add("close:${names[fd] ?: "?"}")
        }

        override fun rename(from: String, to: String) {
            real.rename(from, to)
            events.add("rename:${n(from)}>${n(to)}")
        }

        /** Every read-only open: a directory, or (via the default) an existing file. */
        override fun openDirectory(path: String): FileDescriptor {
            val name = if (File(path).isDirectory) "dir" else n(path)
            return real.openDirectory(path).also {
                names[it] = name
                events.add("openReadOnly:$name")
            }
        }

        override fun syncDirectory(fd: FileDescriptor) {
            val errno = failDirSyncErrno
            if (errno != null) {
                events.add("fsync:dir FAILED($errno)")
                throw ErrnoException("fsync", errno)
            }
            real.syncDirectory(fd)
            events.add("fsync:${names[fd]}")
        }
    }

    private fun payload(label: String) =
        "{\"format\":1,\"seq\":1,\"generation\":0,\"sharing\":null,\"erasures\":[],\"notice\":null,\"x\":\"$label\"}"

    /** The trace up to the first `O_TRUNC` open of `.tmp` (or all of it). */
    private fun beforeTruncation(events: List<String>): List<String> {
        val i = events.indexOf("openTrunc:${UsageStateStore.TEMP_FILE}")
        return if (i < 0) events else events.subList(0, i)
    }

    @JvmStatic
    fun run(root: File): List<Triple<String, String, String>> {
        val out = mutableListOf<Triple<String, String, String>>()
        val dir = File(root, "usage_state_dur_probe")
        val main = File(dir, UsageStateStore.STATE_FILE)
        val tmp = File(dir, UsageStateStore.TEMP_FILE)
        val sole = UsageStateStore.encode(payload("TMP-SOLE-DURABLE-COPY-K").toByteArray())
        fun setUp() {
            dir.deleteRecursively()
            dir.mkdirs()
            main.writeBytes(UsageStateStore.encode(payload("MAIN-COMPLETE-UNCONFIRMED").toByteArray()))
            tmp.writeBytes(sole)
        }

        // P1: the order of operations before `.tmp` is truncated.
        setUp()
        val ordered = Trace()
        val ok = UsageStateStore(dir, ordered).commit(payload("ORDINARY"))
        val prefix = beforeTruncation(ordered.events)
        val mainSync = prefix.indexOf("fsync:${UsageStateStore.STATE_FILE}")
        val dirSync = prefix.indexOf("fsync:dir")
        val truncated = ordered.events.contains("openTrunc:${UsageStateStore.TEMP_FILE}")
        out.add(
            Triple(
                "DUR-1 probe P1: .tmp opened with O_TRUNC only after the state file and then its directory were fsynced",
                "reconfirmed before O_TRUNC",
                if (!truncated) "no O_TRUNC (${ok["status"]})"
                else if (mainSync >= 0 && dirSync > mainSync) "reconfirmed before O_TRUNC"
                else "O_TRUNC of .tmp without prior reconfirmation",
            ),
        )
        out.add(Triple("DUR-1 probe P1: commit status", "ok", ok["status"].toString()))
        out.add(Triple("DUR-1 probe P1: trace up to the O_TRUNC of .tmp", "trace", prefix.joinToString(" ")))

        // P2: the reconfirmation fails (directory fsync EINVAL): `.tmp` intact.
        setUp()
        val failing = Trace(failDirSyncErrno = OsConstants.EINVAL)
        val answer = UsageStateStore(dir, failing).commit(payload("ORDINARY"))
        out.add(Triple("DUR-1 probe P2 (dir fsync EINVAL): never ok", "true", (answer["status"] != "ok").toString()))
        out.add(
            Triple(
                "DUR-1 probe P2 (dir fsync EINVAL): no O_TRUNC of .tmp",
                "false",
                failing.events.contains("openTrunc:${UsageStateStore.TEMP_FILE}").toString(),
            ),
        )
        val tmpState = when {
            !tmp.exists() -> "tmp missing"
            !tmp.readBytes().contentEquals(sole) -> "tmp bytes changed"
            else -> {
                val fresh = UsageStateStore(dir).read()
                if (fresh["tmpPayload"] == payload("TMP-SOLE-DURABLE-COPY-K")) "intact" else "tmp ${fresh["tmp"]}"
            }
        }
        out.add(Triple("DUR-1 probe P2 (dir fsync EINVAL): .tmp byte-identical and fresh-read intact", "intact", tmpState))
        out.add(Triple("DUR-1 probe P2: trace", "trace", failing.events.joinToString(" ") + " -> " + answer))

        dir.deleteRecursively()
        return out
    }
}
// ── END UsageStateDurabilityProbe ──
