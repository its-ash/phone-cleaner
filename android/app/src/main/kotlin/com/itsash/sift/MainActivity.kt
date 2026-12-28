package com.itsash.sift

import android.Manifest
import android.app.ActivityManager
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.SystemClock
import android.os.storage.StorageManager
import android.provider.Settings
import android.provider.Telephony
import com.itsash.tidy.AnalysisCache
import com.itsash.tidy.DeleteCoordinator
import com.itsash.tidy.MediaRef
import com.itsash.tidy.MediaRow
import com.itsash.tidy.Scanner
import com.itsash.tidy.Thumbnails
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.Random
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val smsChannelName = "com.itsash.sift/sms"
    private val mediaChannelName = "com.itsash.tidy/media"
    private val mediaProgressChannelName = "com.itsash.tidy/progress"
    private val storageChannelName = "com.itsash.trim/storage"

    // Distinct from DeleteCoordinator's REQ_BATCH (4101) / REQ_LEGACY (4102)
    private val roleRequestCode = 4201
    private var pendingRole: MethodChannel.Result? = null
    private var roleRequestStart = 0L

    private val main = Handler(Looper.getMainLooper())
    private val smsIo = Executors.newSingleThreadExecutor()
    private val storageIo = Executors.newSingleThreadExecutor()
    private val scanExecutor = Executors.newSingleThreadExecutor()
    private val thumbExecutor = Executors.newFixedThreadPool(3)

    private val cacheLazy = lazy { AnalysisCache(applicationContext) }
    private val cache by cacheLazy
    private val deleterLazy = lazy { DeleteCoordinator(this) }
    private val deleter by deleterLazy
    private var scanner: Scanner? = null
    private var mediaEvents: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. SMS cleaner channel
        MethodChannel(messenger, smsChannelName).setMethodCallHandler(::onSmsCall)

        // 2. Gallery photo/video cleaner channels
        MethodChannel(messenger, mediaChannelName).setMethodCallHandler(::onMediaCall)
        EventChannel(messenger, mediaProgressChannelName).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                mediaEvents = sink
            }

            override fun onCancel(arguments: Any?) {
                mediaEvents = null
            }
        })

        // 3. UFS storage, clutter, IOPS benchmark & RAM/zRAM channel
        MethodChannel(messenger, storageChannelName).setMethodCallHandler(::onStorageCall)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (deleter.onActivityResult(requestCode, resultCode)) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == roleRequestCode) {
            pendingRole?.success(requestOutcome(isDefaultSmsApp(), resultCode))
            pendingRole = null
        }
    }

    override fun onDestroy() {
        scanner?.cancel()
        smsIo.shutdownNow()
        storageIo.shutdownNow()
        scanExecutor.shutdownNow()
        thumbExecutor.shutdownNow()
        if (deleterLazy.isInitialized()) deleter.shutdown()
        if (cacheLazy.isInitialized()) cache.close()
        super.onDestroy()
    }

    // =========================================================================
    // Gallery Media Cleaner (Spruce)
    // =========================================================================

    private fun onMediaCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "deviceInfo" -> result.success(mediaDeviceInfo())
            "startScan" -> startMediaScan(call.argument<Boolean>("force") == true, result)
            "cancelScan" -> {
                scanner?.cancel()
                result.success(null)
            }
            "thumbnail" -> mediaThumbnail(call, result)
            "delete" -> {
                val items = call.argument<List<Map<String, Any>>>("items").orEmpty().map {
                    MediaRef((it["id"] as Number).toLong(), it["video"] == true)
                }
                deleter.delete(items, call.argument<Boolean>("trash") == true, result)
            }
            "open" -> openMedia(call, result)
            else -> result.notImplemented()
        }
    }

    private fun mediaDeviceInfo(): Map<String, Any> {
        val stat = StatFs(Environment.getExternalStorageDirectory().path)
        return mapOf(
            "sdk" to Build.VERSION.SDK_INT,
            "access" to mediaAccessLevel(),
            "freeBytes" to stat.availableBytes,
            "totalBytes" to stat.totalBytes,
        )
    }

    private fun granted(permission: String) =
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun mediaAccessLevel(): String = when {
        Build.VERSION.SDK_INT >= 33 -> when {
            granted(Manifest.permission.READ_MEDIA_IMAGES) && granted(Manifest.permission.READ_MEDIA_VIDEO) -> "full"
            granted(Manifest.permission.READ_MEDIA_IMAGES) || granted(Manifest.permission.READ_MEDIA_VIDEO) -> "partial"
            Build.VERSION.SDK_INT >= 34 && granted("android.permission.READ_MEDIA_VISUAL_USER_SELECTED") -> "partial"
            else -> "none"
        }
        granted(Manifest.permission.READ_EXTERNAL_STORAGE) -> "full"
        else -> "none"
    }

    private fun startMediaScan(force: Boolean, result: MethodChannel.Result) {
        if (scanner != null) return result.error("busy", "A scan is already running.", null)
        val s = Scanner(applicationContext, cache) { p ->
            main.post { mediaEvents?.success(mapOf("phase" to p.phase, "done" to p.done, "total" to p.total)) }
        }
        scanner = s
        scanExecutor.execute {
            try {
                val rows = s.run(force)
                main.post {
                    scanner = null
                    result.success(rows)
                }
            } catch (_: CancellationException) {
                main.post {
                    scanner = null
                    result.error("cancelled", "Scan cancelled.", null)
                }
            } catch (e: Exception) {
                main.post {
                    scanner = null
                    result.error("scan_failed", e.message, null)
                }
            }
        }
    }

    private fun mediaThumbnail(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong() ?: return result.error("args", "id", null)
        val video = call.argument<Boolean>("video") == true
        val size = call.argument<Int>("size") ?: 256
        thumbExecutor.execute {
            val bytes = try {
                Thumbnails.load(applicationContext, id, video, size)?.let { bmp ->
                    ByteArrayOutputStream().also { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()
                }
            } catch (_: Throwable) {
                null
            }
            main.post { result.success(bytes) }
        }
    }

    private fun openMedia(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong() ?: return result.error("args", "id", null)
        val video = call.argument<Boolean>("video") == true
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(MediaRow.uriFor(id, video), if (video) "video/*" else "image/*")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    // =========================================================================
    // UFS Storage, Clutter, Benchmark & RAM/zRAM (Trim)
    // =========================================================================

    private fun onStorageCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "storageStats" -> storageIo.execute {
                val map = readStorageStats()
                runOnUiThread { result.success(map) }
            }
            "memoryStats" -> storageIo.execute {
                val map = readMemoryStats()
                runOnUiThread { result.success(map) }
            }
            "compactStorage" -> storageIo.execute {
                val map = runCompaction()
                runOnUiThread { result.success(map) }
            }
            "openSystemCacheClear" -> {
                openCacheClearDialog()
                result.success(null)
            }
            "openStorageSettings" -> {
                try {
                    startActivity(Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS))
                } catch (_: Exception) {
                    startActivity(Intent(Settings.ACTION_SETTINGS))
                }
                result.success(null)
            }
            "hasStoragePermission" -> result.success(hasAllFilesAccess())
            "requestStoragePermission" -> {
                requestAllFilesAccess()
                result.success(null)
            }
            "scanClutter" -> storageIo.execute {
                val items = scanExternalClutter()
                runOnUiThread { result.success(items) }
            }
            "deletePaths" -> {
                val paths = call.argument<List<String>>("paths") ?: emptyList()
                storageIo.execute {
                    val freed = deletePaths(paths)
                    runOnUiThread { result.success(freed) }
                }
            }
            "benchmarkUfs" -> storageIo.execute {
                val res = runBenchmark()
                runOnUiThread { result.success(res) }
            }
            else -> result.notImplemented()
        }
    }

    private fun hasAllFilesAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) Environment.isExternalStorageManager() else true

    private fun requestAllFilesAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:$packageName"),
                    ),
                )
            } catch (_: Exception) {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            }
        }
    }

    private fun openCacheClearDialog() {
        try {
            startActivity(Intent(StorageManager.ACTION_CLEAR_APP_CACHE))
        } catch (_: Exception) {
            try {
                startActivity(Intent(StorageManager.ACTION_MANAGE_STORAGE))
            } catch (_: Exception) {
                startActivity(Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS))
            }
        }
    }

    private fun readStorageStats(): Map<String, Any> {
        val dataDir = Environment.getDataDirectory()
        val stat = StatFs(dataDir.path)
        val total = stat.totalBytes
        val avail = stat.availableBytes
        val blockSize = stat.blockSizeLong
        val sm = getSystemService(STORAGE_SERVICE) as StorageManager
        val allocatable = try {
            sm.getAllocatableBytes(sm.getUuidForPath(dataDir))
        } catch (_: Exception) {
            avail
        }
        val evictableCache = (allocatable - avail).coerceAtLeast(0L)

        var fsType = "f2fs"
        var discard = false
        try {
            File("/proc/mounts").forEachLine { line ->
                val parts = line.split(" ")
                if (parts.size >= 4 && parts[1] == "/data") {
                    fsType = parts[2]
                    discard = parts[3].contains("discard")
                }
            }
        } catch (_: Exception) {}

        val hardware = when {
            File("/sys/class/block/sda").exists() -> "UFS"
            File("/sys/class/block/mmcblk0").exists() -> "eMMC"
            else -> "UFS / Flash"
        }

        val batt = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val status = batt?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL

        return mapOf(
            "totalBytes" to total,
            "availableBytes" to avail,
            "usedBytes" to (total - avail).coerceAtLeast(0L),
            "evictableCacheBytes" to evictableCache,
            "blockSize" to blockSize,
            "fsType" to fsType.uppercase(),
            "discardMounted" to discard,
            "controller" to hardware,
            "charging" to charging,
        )
    }

    private fun readMemoryStats(): Map<String, Any> {
        val am = getSystemService(ACTIVITY_SERVICE) as ActivityManager
        val info = ActivityManager.MemoryInfo()
        am.getMemoryInfo(info)

        val memMap = mutableMapOf<String, Long>()
        try {
            File("/proc/meminfo").forEachLine { line ->
                val idx = line.indexOf(':')
                if (idx > 0) {
                    val key = line.substring(0, idx).trim()
                    val num = line.substring(idx + 1).trim().split(Regex("\\s+")).firstOrNull()?.toLongOrNull()
                    if (num != null) memMap[key] = num * 1024L
                }
            }
        } catch (_: Exception) {}

        return mapOf(
            "totalBytes" to info.totalMem,
            "availableBytes" to info.availMem,
            "thresholdBytes" to info.threshold,
            "lowMemory" to info.lowMemory,
            "cachedBytes" to (memMap["Cached"] ?: 0L),
            "buffersBytes" to (memMap["Buffers"] ?: 0L),
            "dirtyBytes" to (memMap["Dirty"] ?: 0L),
            "swapTotalBytes" to (memMap["SwapTotal"] ?: 0L),
            "swapFreeBytes" to (memMap["SwapFree"] ?: 0L),
        )
    }

    private fun runCompaction(): Map<String, Any> {
        val before = StatFs(Environment.getDataDirectory().path).availableBytes
        cacheDir.deleteRecursively()
        codeCacheDir.deleteRecursively()
        cacheDir.mkdirs()

        val dataDir = Environment.getDataDirectory()
        val sm = getSystemService(STORAGE_SERVICE) as StorageManager
        var evictedByOs = false
        try {
            val uuid = sm.getUuidForPath(dataDir)
            val allocatable = sm.getAllocatableBytes(uuid)
            if (allocatable > before + 4L * 1024L * 1024L) {
                sm.allocateBytes(uuid, allocatable - 2L * 1024L * 1024L)
                evictedByOs = true
            }
        } catch (_: Exception) {}
        Runtime.getRuntime().gc()
        val after = StatFs(dataDir.path).availableBytes
        return mapOf(
            "freedBytes" to (after - before).coerceAtLeast(0L),
            "evictedByOs" to evictedByOs,
            "availableBytes" to after,
        )
    }

    private fun runBenchmark(): Map<String, Any> {
        val file = File(filesDir, "ufs_bench.bin")
        val seqTotal = 32 * 1024 * 1024
        val chunk = ByteArray(256 * 1024)
        val rng = Random(42)
        rng.nextBytes(chunk)
        try {
            val tWrite0 = System.nanoTime()
            FileOutputStream(file).use { out ->
                var written = 0
                while (written < seqTotal) {
                    out.write(chunk)
                    written += chunk.size
                }
                out.flush()
                out.fd.sync()
            }
            val seqWriteSec = ((System.nanoTime() - tWrite0) / 1_000_000_000.0).coerceAtLeast(0.001)
            val seqWriteMbps = (seqTotal / (1024.0 * 1024.0)) / seqWriteSec

            val readBuf = ByteArray(256 * 1024)
            val tRead0 = System.nanoTime()
            FileInputStream(file).use { inp ->
                while (inp.read(readBuf) > 0) {}
            }
            val seqReadSec = ((System.nanoTime() - tRead0) / 1_000_000_000.0).coerceAtLeast(0.001)
            val seqReadMbps = (seqTotal / (1024.0 * 1024.0)) / seqReadSec

            val block4k = ByteArray(4096)
            rng.nextBytes(block4k)
            val pages = seqTotal / 4096
            val writeOps = 384
            val tRw0 = System.nanoTime()
            RandomAccessFile(file, "rw").use { raf ->
                for (i in 0 until writeOps) {
                    raf.seek(rng.nextInt(pages).toLong() * 4096L)
                    raf.write(block4k)
                }
                raf.fd.sync()
            }
            val randWriteSec = ((System.nanoTime() - tRw0) / 1_000_000_000.0).coerceAtLeast(0.001)
            val randWriteIops = (writeOps / randWriteSec).toInt()

            val readOps = 1500
            val tRr0 = System.nanoTime()
            RandomAccessFile(file, "r").use { raf ->
                for (i in 0 until readOps) {
                    raf.seek(rng.nextInt(pages).toLong() * 4096L)
                    raf.readFully(block4k)
                }
            }
            val randReadSec = ((System.nanoTime() - tRr0) / 1_000_000_000.0).coerceAtLeast(0.001)
            val randReadIops = (readOps / randReadSec).toInt()

            return mapOf(
                "seqReadMbps" to seqReadMbps,
                "seqWriteMbps" to seqWriteMbps,
                "randReadIops" to randReadIops,
                "randWriteIops" to randWriteIops,
            )
        } finally {
            file.delete()
        }
    }

    private fun scanExternalClutter(): List<Map<String, Any>> {
        if (!hasAllFilesAccess()) return emptyList()
        val root = Environment.getExternalStorageDirectory()
        if (!root.exists()) return emptyList()

        val hits = ArrayList<Map<String, Any>>()
        val bySize = HashMap<Long, MutableList<File>>()
        val tempExts = setOf("tmp", "temp", "log", "bak", "old", "crdownload", "part")

        fun walk(dir: File, depth: Int) {
            if (depth > 5) return
            val name = dir.name
            if (name == "Android" && depth == 1) {
                val media = File(dir, "media")
                if (media.isDirectory) walk(media, depth + 1)
                return
            }
            val children = dir.listFiles() ?: return
            if (children.isEmpty() && depth >= 2 && !name.startsWith(".")) {
                hits.add(mapOf("path" to dir.absolutePath, "name" to dir.name, "bytes" to 0L, "kind" to "empty"))
                return
            }
            for (f in children) {
                if (hits.size > 600) return
                if (f.isDirectory) {
                    if (f.name == ".thumbnails") {
                        val sz = folderSize(f, 0)
                        if (sz > 0) {
                            hits.add(
                                mapOf(
                                    "path" to f.absolutePath,
                                    "name" to "Thumbnail cache (${f.parentFile?.name ?: ""})",
                                    "bytes" to sz,
                                    "kind" to "temp",
                                ),
                            )
                        }
                    } else {
                        walk(f, depth + 1)
                    }
                } else if (f.isFile) {
                    val len = f.length()
                    val ext = f.extension.lowercase()
                    when {
                        ext == "apk" || ext == "xapk" -> hits.add(
                            mapOf("path" to f.absolutePath, "name" to f.name, "bytes" to len, "kind" to "apk"),
                        )
                        len == 0L || tempExts.contains(ext) -> hits.add(
                            mapOf("path" to f.absolutePath, "name" to f.name, "bytes" to len, "kind" to "temp"),
                        )
                        else -> {
                            if (len >= 50L * 1024L * 1024L) {
                                hits.add(
                                    mapOf("path" to f.absolutePath, "name" to f.name, "bytes" to len, "kind" to "large"),
                                )
                            }
                            if (len in (64L * 1024L)..(120L * 1024L * 1024L)) {
                                bySize.getOrPut(len) { ArrayList() }.add(f)
                            }
                        }
                    }
                }
            }
        }

        walk(root, 1)

        for ((size, group) in bySize) {
            if (group.size < 2 || hits.size > 650) continue
            val hashes = HashMap<String, File>()
            for (f in group.sortedBy { it.lastModified() }) {
                val h = quickHash(f) ?: continue
                if (hashes.containsKey(h)) {
                    hits.add(mapOf("path" to f.absolutePath, "name" to f.name, "bytes" to size, "kind" to "duplicate"))
                } else {
                    hashes[h] = f
                }
            }
        }
        return hits
    }

    private fun folderSize(dir: File, depth: Int): Long {
        if (depth > 3) return 0L
        var sum = 0L
        val list = dir.listFiles() ?: return 0L
        for (f in list) {
            sum += if (f.isDirectory) folderSize(f, depth + 1) else f.length()
        }
        return sum
    }

    private fun quickHash(file: File): String? {
        return try {
            val md = MessageDigest.getInstance("SHA-256")
            val len = file.length()
            RandomAccessFile(file, "r").use { raf ->
                val buf = ByteArray(8192)
                val n1 = raf.read(buf)
                if (n1 > 0) md.update(buf, 0, n1)
                if (len > 16384) {
                    raf.seek(len / 2)
                    val n2 = raf.read(buf)
                    if (n2 > 0) md.update(buf, 0, n2)
                    raf.seek(len - 8192)
                    val n3 = raf.read(buf)
                    if (n3 > 0) md.update(buf, 0, n3)
                }
            }
            md.digest().joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            null
        }
    }

    private fun deletePaths(paths: List<String>): Long {
        var freed = 0L
        for (p in paths) {
            val f = File(p)
            if (!f.exists()) continue
            val sz = if (f.isDirectory) folderSize(f, 0) else f.length()
            val ok = if (f.isDirectory) f.deleteRecursively() else f.delete()
            if (ok) freed += sz
        }
        return freed
    }

    // =========================================================================
    // SMS & MMS Inbox Cleaner (Sweep)
    // =========================================================================

    private fun onSmsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "defaultSmsApp" -> result.success(defaultSmsApp())
            "roleState" -> result.success(roleState())
            "requestDefaultSmsApp" -> requestDefaultSmsApp(result)
            "restoreDefaultSmsApp" -> result.success(restoreDefaultSmsApp(call.argument<String>("package")))
            "openAppDetails" -> {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                result.success(null)
            }
            "loadMessages" -> smsBackground(result) { loadMessages() }
            "openGoogleMessages" -> result.success(openGoogleMessages())
            "deleteMmsByIds" -> smsDeleteCall(result) {
                val ids = (call.argument<List<Any>>("ids") ?: emptyList()).map { (it as Number).toLong() }
                deleteMmsByIds(ids)
            }
            "deleteMmsById" -> smsDeleteCall(result) {
                deleteMmsById((call.argument<Number>("id") ?: 0).toLong())
            }
            "deleteByIds" -> smsDeleteCall(result) {
                val ids = (call.argument<List<Any>>("ids") ?: emptyList()).map { (it as Number).toLong() }
                deleteByIds(ids)
            }
            "deleteById" -> smsDeleteCall(result) {
                deleteById((call.argument<Number>("id") ?: 0).toLong())
            }
            "deleteThreads" -> smsDeleteCall(result) {
                val ids = (call.argument<List<Any>>("threadIds") ?: emptyList()).map { (it as Number).toLong() }
                deleteThreads(ids)
            }
            else -> result.notImplemented()
        }
    }

    private fun <T> smsBackground(result: MethodChannel.Result, work: () -> T) {
        smsIo.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: SecurityException) {
                main.post { result.error("security", e.message ?: "Permission denied", null) }
            } catch (e: Throwable) {
                main.post { result.error("failed", e.message, null) }
            }
        }
    }

    private fun <T> smsDeleteCall(result: MethodChannel.Result, work: () -> T) {
        if (!isDefaultSmsApp()) {
            result.error("not_default", "Cleaner is not the default SMS app", null)
        } else {
            smsBackground(result, work)
        }
    }

    private fun isDefaultSmsApp(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = getSystemService(RoleManager::class.java)
            if (roles != null && roles.isRoleHeld(RoleManager.ROLE_SMS)) return true
        }
        return Telephony.Sms.getDefaultSmsPackage(this) == packageName
    }

    private fun labelOf(pkg: String?): String? = pkg?.let {
        try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(it, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
    }

    private fun defaultSmsApp(): Map<String, Any?> {
        val pkg = Telephony.Sms.getDefaultSmsPackage(this)
        return mapOf("package" to pkg, "label" to labelOf(pkg), "isSelf" to isDefaultSmsApp())
    }

    private fun roleState(): Map<String, Any?> {
        val pkg = Telephony.Sms.getDefaultSmsPackage(this)
        val available = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            getSystemService(RoleManager::class.java)?.isRoleAvailable(RoleManager.ROLE_SMS) ?: false
        } else {
            true
        }
        return mapOf(
            "sdk" to Build.VERSION.SDK_INT,
            "roleAvailable" to available,
            "roleHeld" to isDefaultSmsApp(),
            "package" to pkg,
            "label" to labelOf(pkg),
            "smsPermission" to granted(Manifest.permission.READ_SMS),
        )
    }

    private fun requestOutcome(granted: Boolean, resultCode: Int, error: String? = null): Map<String, Any?> = mapOf(
        "granted" to granted,
        "resultCode" to resultCode,
        "elapsedMs" to (SystemClock.elapsedRealtime() - roleRequestStart),
        "error" to error,
    )

    private fun requestDefaultSmsApp(result: MethodChannel.Result) {
        roleRequestStart = SystemClock.elapsedRealtime()
        if (isDefaultSmsApp()) {
            result.success(requestOutcome(true, RESULT_OK))
            return
        }
        pendingRole?.success(requestOutcome(false, RESULT_CANCELED))
        pendingRole = result
        val intent: Intent
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = getSystemService(RoleManager::class.java)
            if (roles == null || !roles.isRoleAvailable(RoleManager.ROLE_SMS)) {
                pendingRole = null
                result.success(requestOutcome(false, RESULT_CANCELED, "role_unavailable"))
                return
            }
            intent = roles.createRequestRoleIntent(RoleManager.ROLE_SMS)
        } else {
            intent = Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
                .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, packageName)
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, roleRequestCode)
        } catch (_: ActivityNotFoundException) {
            pendingRole = null
            result.success(requestOutcome(false, RESULT_CANCELED, "no_activity"))
        } catch (e: SecurityException) {
            pendingRole = null
            result.success(requestOutcome(false, RESULT_CANCELED, e.message ?: "security"))
        }
    }

    private fun restoreDefaultSmsApp(pkg: String?): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q && !pkg.isNullOrEmpty() && pkg != packageName) {
            startActivity(
                Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
                    .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, pkg),
            )
            return "requested"
        }
        try {
            startActivity(Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Settings.ACTION_SETTINGS))
        }
        return "settings"
    }

    private fun openGoogleMessages(): String {
        val google = "com.google.android.apps.messaging"
        val launch = packageManager.getLaunchIntentForPackage(google)
            ?: Telephony.Sms.getDefaultSmsPackage(this)?.let { packageManager.getLaunchIntentForPackage(it) }
        if (launch == null) return "none"
        return try {
            startActivity(launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            if (launch.component?.packageName == google || launch.`package` == google) "google" else "default"
        } catch (_: Exception) {
            "none"
        }
    }

    private fun loadMessages(): List<Map<String, Any?>> {
        if (!granted(Manifest.permission.READ_SMS)) {
            throw SecurityException("READ_SMS not granted")
        }
        val out = ArrayList<Map<String, Any?>>()
        loadSms(out)
        try {
            loadMms(out)
        } catch (e: SecurityException) {
            throw e
        } catch (_: Exception) {}
        return out
    }

    private fun loadMms(out: MutableList<Map<String, Any?>>) {
        val mmsUri = Uri.parse("content://mms")
        contentResolver.query(
            mmsUri,
            arrayOf("_id", "thread_id", "date", "msg_box", "read"),
            null,
            null,
            "date DESC",
        )?.use { c ->
            val id = c.getColumnIndexOrThrow("_id")
            val thread = c.getColumnIndexOrThrow("thread_id")
            val date = c.getColumnIndexOrThrow("date")
            val box = c.getColumnIndexOrThrow("msg_box")
            val read = c.getColumnIndexOrThrow("read")
            while (c.moveToNext()) {
                val mmsId = c.getLong(id)
                val boxType = c.getInt(box)
                out.add(
                    mapOf(
                        "kind" to "mms",
                        "id" to mmsId,
                        "threadId" to c.getLong(thread),
                        "address" to mmsAddress(mmsId, boxType),
                        "body" to mmsText(mmsId),
                        "date" to c.getLong(date) * 1000L,
                        "read" to (c.getInt(read) != 0),
                        "box" to boxType,
                    ),
                )
            }
        }
    }

    private fun mmsAddress(mmsId: Long, box: Int): String {
        val wanted = if (box == 2) listOf(151, 137) else listOf(137, 151)
        try {
            contentResolver.query(
                Uri.parse("content://mms/$mmsId/addr"),
                arrayOf("address", "type"),
                null,
                null,
                null,
            )?.use { c ->
                val rows = ArrayList<Pair<Int, String>>()
                while (c.moveToNext()) {
                    val a = c.getString(0) ?: continue
                    if (a.isNotEmpty() && a != "insert-address-token") rows.add(c.getInt(1) to a)
                }
                for (type in wanted) rows.firstOrNull { it.first == type }?.let { return it.second }
                rows.firstOrNull()?.let { return it.second }
            }
        } catch (_: Exception) {}
        return ""
    }

    private fun mmsText(mmsId: Long): String {
        val sb = StringBuilder()
        try {
            contentResolver.query(
                Uri.parse("content://mms/$mmsId/part"),
                arrayOf("_id", "text", "_data"),
                "ct='text/plain'",
                null,
                null,
            )?.use { c ->
                while (c.moveToNext()) {
                    var text = c.getString(1)
                    if (text == null && c.getString(2) != null) {
                        text = try {
                            contentResolver.openInputStream(Uri.parse("content://mms/part/${c.getLong(0)}"))
                                ?.bufferedReader()?.use { it.readText() }
                        } catch (_: Exception) {
                            null
                        }
                    }
                    if (!text.isNullOrBlank()) {
                        if (sb.isNotEmpty()) sb.append('\n')
                        sb.append(text)
                    }
                }
            }
        } catch (_: Exception) {}
        return sb.toString()
    }

    private fun loadSms(out: MutableList<Map<String, Any?>>) {
        contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            arrayOf(
                Telephony.Sms._ID,
                Telephony.Sms.THREAD_ID,
                Telephony.Sms.ADDRESS,
                Telephony.Sms.BODY,
                Telephony.Sms.DATE,
                Telephony.Sms.READ,
                Telephony.Sms.TYPE,
            ),
            null,
            null,
            "${Telephony.Sms.DATE} DESC",
        )?.use { c ->
            val id = c.getColumnIndexOrThrow(Telephony.Sms._ID)
            val thread = c.getColumnIndexOrThrow(Telephony.Sms.THREAD_ID)
            val address = c.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
            val body = c.getColumnIndexOrThrow(Telephony.Sms.BODY)
            val date = c.getColumnIndexOrThrow(Telephony.Sms.DATE)
            val read = c.getColumnIndexOrThrow(Telephony.Sms.READ)
            val type = c.getColumnIndexOrThrow(Telephony.Sms.TYPE)
            while (c.moveToNext()) {
                out.add(
                    mapOf(
                        "kind" to "sms",
                        "box" to c.getInt(type),
                        "id" to c.getLong(id),
                        "threadId" to c.getLong(thread),
                        "address" to (c.getString(address) ?: ""),
                        "body" to (c.getString(body) ?: ""),
                        "date" to c.getLong(date),
                        "read" to (c.getInt(read) != 0),
                    ),
                )
            }
        }
    }

    private fun deleteMmsByIds(ids: List<Long>): Int =
        if (ids.isEmpty()) 0 else contentResolver.delete(Uri.parse("content://mms"), "_id IN (${ids.joinToString(",")})", null)

    private fun deleteMmsById(id: Long): Int =
        contentResolver.delete(Uri.parse("content://mms/$id"), null, null)

    private fun deleteByIds(ids: List<Long>): Int =
        if (ids.isEmpty()) 0
        else contentResolver.delete(Telephony.Sms.CONTENT_URI, "${Telephony.Sms._ID} IN (${ids.joinToString(",")})", null)

    private fun deleteById(id: Long): Int =
        contentResolver.delete(Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, id.toString()), null, null)

    private fun deleteThreads(threadIds: List<Long>): Int {
        var deleted = 0
        for (t in threadIds.distinct()) {
            deleted += contentResolver.delete(Uri.parse("content://mms-sms/conversations/$t"), null, null)
        }
        return deleted
    }
}
