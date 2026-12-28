package com.livingforest.plugin

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import androidx.core.content.FileProvider
import org.godotengine.godot.Dictionary
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Godot 4 Android plugin v2 singleton "LivingForestAndroid".
 * Exposes only the contract from docs/STAGE_002_CONTRACTS.md section 6.
 * Called from GDScript via src/android/android_bridge.gd (exact method names, no snake_case mapping).
 */
class LivingForestAndroid(godot: Godot) : GodotPlugin(godot) {

    override fun getPluginName(): String = "LivingForestAndroid"

    @UsedByGodot
    fun getElapsedRealtimeMs(): Double = SystemClock.elapsedRealtime().toDouble()

    @UsedByGodot
    fun getBootId(): String {
        return try {
            val file = File("/proc/sys/kernel/random/boot_id")
            if (!file.canRead()) return ""
            file.readText().trim()
        } catch (_: Exception) {
            ""
        }
    }

    @UsedByGodot
    fun hasNotificationPermission(): Boolean {
        val context = activity ?: return false
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            return false
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        return if (Build.VERSION.SDK_INT >= 24) manager.areNotificationsEnabled() else true
    }

    @UsedByGodot
    fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < 33) return
        val host = activity ?: return
        if (host.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        host.runOnUiThread {
            host.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_CODE_NOTIFICATIONS)
        }
    }

    @UsedByGodot
    fun canScheduleExact(): Boolean {
        val context = activity ?: return false
        if (Build.VERSION.SDK_INT < 31) return true
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return alarm.canScheduleExactAlarms()
    }

    @UsedByGodot
    fun scheduleFocusEnd(sessionId: String, triggerAtUtcMs: Double, title: String, body: String): String {
        val context = activity ?: return STATUS_UNAVAILABLE
        if (!hasNotificationPermission()) return STATUS_NO_PERMISSION
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return STATUS_UNAVAILABLE
        FocusAlarmReceiver.ensureChannel(context)
        val triggerAt = triggerAtUtcMs.toLong()
        val intent = Intent(context, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FOCUS_END
            putExtra(FocusAlarmReceiver.EXTRA_SESSION_ID, sessionId)
            putExtra(FocusAlarmReceiver.EXTRA_NOTIFICATION_ID, FocusAlarmReceiver.notificationId(sessionId))
            putExtra(FocusAlarmReceiver.EXTRA_TITLE, title)
            putExtra(FocusAlarmReceiver.EXTRA_BODY, body)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            FocusAlarmReceiver.requestCode(sessionId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return try {
            if (Build.VERSION.SDK_INT >= 31 && !alarm.canScheduleExactAlarms()) {
                alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                STATUS_SCHEDULED_INEXACT
            } else {
                alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                STATUS_SCHEDULED_EXACT
            }
        } catch (_: SecurityException) {
            try {
                alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                STATUS_SCHEDULED_INEXACT
            } catch (_: Exception) {
                STATUS_UNAVAILABLE
            }
        } catch (_: Exception) {
            STATUS_UNAVAILABLE
        }
    }

    @UsedByGodot
    fun cancelFocusEnd(sessionId: String) {
        val context = activity ?: return
        val intent = Intent(context, FocusAlarmReceiver::class.java).apply {
            action = FocusAlarmReceiver.ACTION_FOCUS_END
        }
        val pending = PendingIntent.getBroadcast(
            context,
            FocusAlarmReceiver.requestCode(sessionId),
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pending != null) {
            (context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager)?.cancel(pending)
            pending.cancel()
        }
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
            ?.cancel(FocusAlarmReceiver.notificationId(sessionId))
    }

    // --- Auto-update: install a downloaded APK in-place via FileProvider + system installer ---
    // The app package name and signing key stay identical across releases, so Android updates
    // the existing installation and keeps all user data (no uninstall required).

    @UsedByGodot
    fun canRequestPackageInstalls(): Boolean {
        val context = activity ?: return false
        return if (Build.VERSION.SDK_INT >= 26) context.packageManager.canRequestPackageInstalls() else true
    }

    @UsedByGodot
    fun openInstallPermissionSettings() {
        val host = activity ?: return
        if (Build.VERSION.SDK_INT < 26) return
        host.runOnUiThread {
            try {
                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${host.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                host.startActivity(intent)
            } catch (_: Exception) {
            }
        }
    }

    @UsedByGodot
    fun installUpdate(apkPath: String): Dictionary {
        val result = Dictionary()
        val host = activity ?: return updateFail(result, "unavailable")
        val file = File(apkPath)
        if (!file.exists() || !file.isFile || file.length() <= 0L) return updateFail(result, "invalid_file")
        if (Build.VERSION.SDK_INT >= 26 && !host.packageManager.canRequestPackageInstalls()) {
            return updateFail(result, "permission_required")
        }
        return try {
            val uri = FileProvider.getUriForFile(host, "${host.packageName}.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            host.runOnUiThread {
                try {
                    host.startActivity(intent)
                } catch (_: Exception) {
                }
            }
            result["ok"] = true
            result["error"] = ""
            result
        } catch (_: Exception) {
            updateFail(result, "install_failed")
        }
    }

    private fun updateFail(result: Dictionary, code: String): Dictionary {
        result["ok"] = false
        result["error"] = code
        return result
    }

    // --- Stage 007: Storage Access Framework (ACTION_CREATE_DOCUMENT / ACTION_OPEN_DOCUMENT) ---
    // The GDScript side (BackupController.pick_*) is synchronous, so we block the calling Godot
    // thread on a latch while the Android UI thread shows the system picker and delivers
    // onMainActivityResult. No storage permissions are required.
    private val safLock = Object()
    private var safBusy = false
    private var safRequestCode = 0
    private var safLatch: CountDownLatch? = null
    private var safResultCode = Activity.RESULT_CANCELED
    private var safData: Intent? = null

    private data class SafOutcome(val status: String, val uri: Uri?) {
        fun error(): String = when (status) {
            "cancelled" -> "cancelled"
            "busy" -> "unavailable"
            else -> "io_error"
        }
    }

    override fun onMainActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        synchronized(safLock) {
            if (requestCode == safRequestCode && safLatch != null) {
                safResultCode = resultCode
                safData = data
                safLatch?.countDown()
            }
        }
    }

    @UsedByGodot
    fun pickExportFile(suggestedName: String, mime: String, content: String): Dictionary {
        val result = Dictionary()
        val host = activity ?: return safFail(result, "unavailable")
        val bytes = content.toByteArray(Charsets.UTF_8)
        if (bytes.size > MAX_BACKUP_BYTES) return safFail(result, "file_too_large")
        val safeName = suggestedName.ifBlank { "living-forest-backup.json" }
        val safeMime = mime.ifBlank { "application/json" }
        val outcome = launchSaf(host, REQUEST_EXPORT) {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = safeMime
                putExtra(Intent.EXTRA_TITLE, safeName)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            host.startActivityForResult(intent, REQUEST_EXPORT)
        }
        val uri = outcome.uri
        if (outcome.status != "ok" || uri == null) return safFail(result, outcome.error())
        return try {
            val stream = host.contentResolver.openOutputStream(uri, "wt") ?: return safFail(result, "io_error")
            stream.use {
                it.write(bytes)
                it.flush()
            }
            result["ok"] = true
            result["error"] = ""
            result
        } catch (_: Exception) {
            safFail(result, "io_error")
        }
    }

    @UsedByGodot
    fun pickImportFile(mime: String): Dictionary {
        val result = Dictionary()
        val host = activity ?: return safFail(result, "unavailable")
        val safeMime = mime.ifBlank { "application/json" }
        val outcome = launchSaf(host, REQUEST_IMPORT) {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = safeMime
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            host.startActivityForResult(intent, REQUEST_IMPORT)
        }
        val uri = outcome.uri
        if (outcome.status != "ok" || uri == null) return safFail(result, outcome.error())
        return try {
            val resolver = host.contentResolver
            var declaredLength = -1L
            try {
                resolver.openAssetFileDescriptor(uri, "r")?.use { afd -> declaredLength = afd.length }
            } catch (_: Exception) {
            }
            if (declaredLength > MAX_BACKUP_BYTES) return safFail(result, "file_too_large")
            val input = resolver.openInputStream(uri) ?: return safFail(result, "io_error")
            val bytes = input.use { readLimited(it, MAX_BACKUP_BYTES) } ?: return safFail(result, "file_too_large")
            result["ok"] = true
            result["content"] = String(bytes, Charsets.UTF_8)
            result["error"] = ""
            result
        } catch (_: Exception) {
            safFail(result, "io_error")
        }
    }

    private fun safFail(result: Dictionary, code: String): Dictionary {
        result["ok"] = false
        result["error"] = code
        return result
    }

    private fun launchSaf(host: Activity, code: Int, launch: () -> Unit): SafOutcome {
        val latch: CountDownLatch
        synchronized(safLock) {
            if (safBusy) return SafOutcome("busy", null)
            safBusy = true
            safRequestCode = code
            safResultCode = Activity.RESULT_CANCELED
            safData = null
            latch = CountDownLatch(1)
            safLatch = latch
        }
        return try {
            runOnUiThread {
                try {
                    launch()
                } catch (_: Exception) {
                    synchronized(safLock) {
                        safResultCode = Activity.RESULT_CANCELED
                        safData = null
                        latch.countDown()
                    }
                }
            }
            val finished = latch.await(SAF_TIMEOUT_MS, TimeUnit.MILLISECONDS)
            synchronized(safLock) {
                val resultCode = safResultCode
                val data = safData
                safBusy = false
                safLatch = null
                safRequestCode = 0
                if (!finished || resultCode != Activity.RESULT_OK) {
                    SafOutcome("cancelled", null)
                } else {
                    val uri = data?.data
                    if (uri == null) SafOutcome("cancelled", null) else SafOutcome("ok", uri)
                }
            }
        } catch (_: Exception) {
            synchronized(safLock) {
                safBusy = false
                safLatch = null
                safRequestCode = 0
            }
            SafOutcome("error", null)
        }
    }

    private fun readLimited(input: InputStream, maxBytes: Int): ByteArray? {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(65536)
        var total = 0
        while (true) {
            val read = input.read(buffer)
            if (read <= 0) break
            total += read
            if (total > maxBytes) return null
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }

    companion object {
        const val REQUEST_CODE_NOTIFICATIONS = 4102
        const val REQUEST_EXPORT = 4301
        const val REQUEST_IMPORT = 4302
        const val MAX_BACKUP_BYTES = 32 * 1024 * 1024
        const val SAF_TIMEOUT_MS = 600_000L
        const val STATUS_SCHEDULED_EXACT = "scheduled_exact"
        const val STATUS_SCHEDULED_INEXACT = "scheduled_inexact"
        const val STATUS_NO_PERMISSION = "no_permission"
        const val STATUS_UNAVAILABLE = "unavailable"
    }
}
