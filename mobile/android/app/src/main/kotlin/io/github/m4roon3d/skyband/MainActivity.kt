package io.github.m4roon3d.skyband

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity keeps playback alive in the background and wires lock-screen / notification controls.
// This adds two small channels: the home-screen widget, and the system file picker for encrypted backups.
class MainActivity : AudioServiceActivity() {
    private var widgetChannel: MethodChannel? = null
    private var pendingFile: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var cast: CastBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        takeWidgetIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeWidgetIntent(intent)
    }

    /** A widget button that had to open skyband first. Delivered now if Dart is running, else on request. */
    private fun takeWidgetIntent(i: Intent?) {
        if (i != null && i.action == Intent.ACTION_VIEW) {
            takeShareLink(i)
            return
        }
        if (i == null || i.action != SkybandWidgetProvider.ACTION_LAUNCH) return
        val cmd = i.getStringExtra(SkybandWidgetProvider.EXTRA_CMD) ?: return
        i.removeExtra(SkybandWidgetProvider.EXTRA_CMD)
        val ch = widgetChannel
        if (ch != null && SkybandWidgetProvider.engineAlive) ch.invokeMethod("action", cmd) else launchAction = cmd
    }

    /**
     * Listen together: a shared link. The share's parameters (u, n, s, la, lo…) come from the web app's
     * "Open in app" (an extra) or from the link's #fragment, and go to Dart as "link:<parameters>".
     */
    private fun takeShareLink(i: Intent) {
        val data = i.data ?: return
        val params = i.getStringExtra("skyband_share") ?: data.encodedFragment ?: data.encodedQuery ?: return
        i.data = null
        val cmd = "link:$params"
        val ch = widgetChannel
        if (ch != null && SkybandWidgetProvider.engineAlive) ch.invokeMethod("action", cmd) else launchAction = cmd
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createPlaybackChannel()
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        cast = CastBridge(applicationContext, messenger)

        widgetChannel = MethodChannel(messenger, SkybandWidgetProvider.CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                        SkybandWidgetProvider.save(applicationContext, args)
                        SkybandWidgetProvider.engineAlive = true
                        SkybandWidgetProvider.refreshAll(applicationContext)
                        result.success(null)
                    }
                    "takeLaunchAction" -> {
                        SkybandWidgetProvider.engineAlive = true
                        result.success(launchAction)
                        launchAction = null
                    }
                    "hasWidget" -> result.success(SkybandWidgetProvider.ids(applicationContext).isNotEmpty())
                    "pin" -> result.success(requestPin())
                    "notificationsEnabled" -> result.success(notificationsEnabled())
                    "requestNotifications" -> requestNotifications(result)
                    "diagnose" -> result.success(diagnose())
                    "openShazam" -> result.success(openShazam())
                    "openNotificationSettings" -> {
                        result.success(openNotificationSettings())
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(messenger, "skyband/files").setMethodCallHandler { call, result ->
            if (handleAutoBackup(call, result)) return@setMethodCallHandler
            if (pendingFile != null) {
                result.error("busy", "A file picker is already open", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "save" -> {
                    val name = call.argument<String>("name") ?: "skyband-backup.skyband"
                    pendingBytes = call.argument<ByteArray>("bytes")
                    pendingFile = result
                    val i = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/octet-stream")
                        .putExtra(Intent.EXTRA_TITLE, name)
                    launchPicker(i, REQ_SAVE)
                }
                "open" -> {
                    pendingFile = result
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*")
                    launchPicker(i, REQ_OPEN)
                }
                "pickFolder" -> {
                    pendingFile = result
                    launchPicker(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                    ), REQ_TREE)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * audio_service makes its channel "low" (silent) importance, and some phones (Vivo, Xiaomi, Oppo…) fold
     * silent notifications away and leave them off the lock screen. Created here first, before Dart starts,
     * the channel is normal importance but still makes no sound and no vibration, and shows on the lock screen.
     */
    private fun createPlaybackChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java) ?: return
        nm.deleteNotificationChannel(OLD_PLAYBACK_CHANNEL)
        if (nm.getNotificationChannel(PLAYBACK_CHANNEL) != null) return
        val ch = NotificationChannel(PLAYBACK_CHANNEL, "Now playing", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "Play, skip and save from the lock screen and notification shade"
            setSound(null, null)
            enableVibration(false)
            enableLights(false)
            setShowBadge(false)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(ch)
    }

    /**
     * Hands the song over to Shazam, which on Android can hear audio playing in other apps (headphones too)
     * while skyband keeps playing. Without Shazam installed, opens its Play Store page.
     */
    private fun openShazam(): String {
        val pkg = "com.shazam.android"
        val launch = packageManager.getLaunchIntentForPackage(pkg)
        if (launch != null) {
            return try {
                startActivity(launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                "opened"
            } catch (e: Exception) {
                "failed"
            }
        }
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("market://details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            "store"
        } catch (e: Exception) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://play.google.com/store/apps/details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                "store"
            } catch (e2: Exception) {
                "failed"
            }
        }
    }

    /** What Android reports about skyband's player notification, service and restrictions. For Settings › Lock screen › Check. */
    private fun diagnose(): Map<String, Any?> {
        val out = linkedMapOf<String, Any?>()
        out["Phone"] = "${Build.MANUFACTURER} ${Build.MODEL}"
        out["Android"] = "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})"
        out["Build"] = Build.DISPLAY
        out["Installed from"] = try {
            if (Build.VERSION.SDK_INT >= 30) packageManager.getInstallSourceInfo(packageName).installingPackageName ?: "unknown"
            else @Suppress("DEPRECATION") packageManager.getInstallerPackageName(packageName) ?: "unknown"
        } catch (e: Exception) { "unknown" }
        out["Notifications allowed"] = notificationsEnabled()
        val nm = getSystemService(NotificationManager::class.java)
        if (nm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = nm.getNotificationChannel(PLAYBACK_CHANNEL)
            out["Channel"] = if (ch == null) "missing" else
                "importance ${ch.importance}, lock screen ${ch.lockscreenVisibility}, sound ${if (ch.sound == null) "none" else "yes"}"
            out["Other channels"] = nm.notificationChannels.filter { it.id != PLAYBACK_CHANNEL }
                .joinToString { "${it.id.substringAfterLast('.')}:${it.importance}" }.ifEmpty { "none" }
        }
        if (nm != null) {
            val posted = try { nm.activeNotifications.toList() } catch (e: Exception) { emptyList() }
            out["Notifications showing"] = posted.size
            out["Player notification"] = posted.firstOrNull { Build.VERSION.SDK_INT < 26 || it.notification.channelId == PLAYBACK_CHANNEL }?.let { sbn ->
                val n = sbn.notification
                val style = n.extras?.getString("android.template")?.substringAfterLast('$') ?: "none"
                val session = if (n.extras?.containsKey("android.mediaSession") == true) "with session" else "NO session"
                "posted (id ${sbn.id}, ${style}, ${session}, ongoing ${(n.flags and android.app.Notification.FLAG_ONGOING_EVENT) != 0}, foreground ${(n.flags and android.app.Notification.FLAG_FOREGROUND_SERVICE) != 0})"
            } ?: "NOT posted"
        }
        val am = getSystemService(android.app.ActivityManager::class.java)
        @Suppress("DEPRECATION")
        val svc = try { am?.getRunningServices(50)?.firstOrNull { it.service.className.endsWith("AudioService") } } catch (e: Exception) { null }
        out["Player service"] = if (svc == null) "not running" else "running, foreground ${svc.foreground}"
        val pm = getSystemService(android.os.PowerManager::class.java)
        out["Battery optimisation"] = if (pm?.isIgnoringBatteryOptimizations(packageName) == true) "off (unrestricted)" else "on"
        if (Build.VERSION.SDK_INT >= 28) {
            val usm = getSystemService(android.app.usage.UsageStatsManager::class.java)
            out["Standby bucket"] = usm?.appStandbyBucket
        }
        if (Build.VERSION.SDK_INT >= 28) out["Background restricted"] = am?.isBackgroundRestricted
        out["Log"] = recentLog()
        return out
    }

    /** skyband's own recent log lines about the player service, notifications and audio (apps may read their own log). */
    private fun recentLog(): String = try {
        val p = Runtime.getRuntime().exec(arrayOf("logcat", "-d", "-t", "1500", "--pid=${android.os.Process.myPid()}"))
        val keep = Regex("(?i)foreground|startForeground|AudioService|AudioHardening|notification|FGS|Exception|denied|not allowed|focus")
        val lines = p.inputStream.bufferedReader().readLines().filter { keep.containsMatchIn(it) }
        p.destroy()
        if (lines.isEmpty()) "nothing relevant" else lines.takeLast(25).joinToString("\n") { it.take(300) }
    } catch (e: Exception) {
        "unavailable (${e.message})"
    }

    /** The media notification is what Android turns into lock-screen controls. */
    private fun notificationsEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return true
        val nm = getSystemService(NotificationManager::class.java) ?: return true
        return nm.areNotificationsEnabled()
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (notificationsEnabled()) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < 33 || pendingPermission != null) {
            result.success(false)
            return
        }
        pendingPermission = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFY)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_NOTIFY) return
        pendingPermission?.success(notificationsEnabled())
        pendingPermission = null
    }

    private fun openNotificationSettings(): Boolean = try {
        val i = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(android.net.Uri.parse("package:$packageName"))
        }
        startActivity(i)
        true
    } catch (e: Exception) {
        false
    }

    private fun requestPin(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val mgr = getSystemService(AppWidgetManager::class.java) ?: return false
        if (!mgr.isRequestPinAppWidgetSupported) return false
        return mgr.requestPinAppWidget(ComponentName(this, SkybandWidgetProvider::class.java), null, null)
    }

    private val io = java.util.concurrent.Executors.newSingleThreadExecutor()

    /** Folder and secret calls for automatic backups. They never open a picker, so they run even while one is open. */
    private fun handleAutoBackup(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result): Boolean {
        val ctx = applicationContext
        val main = android.os.Handler(mainLooper)
        fun off(work: () -> Any?) {
            io.execute {
                try {
                    val v = work()
                    main.post { result.success(v) }
                } catch (e: Exception) {
                    main.post { result.error("io", e.message ?: "Backup folder error", null) }
                }
            }
        }
        val tree = call.argument<String>("folder")?.let { android.net.Uri.parse(it) }
        when (call.method) {
            "folderAvailable" -> off { tree != null && AutoBackupFolder.available(ctx, tree) }
            "listFolder" -> off { AutoBackupFolder.list(ctx, tree!!) }
            "writeToFolder" -> off { AutoBackupFolder.write(ctx, tree!!, call.argument<String>("name")!!, call.argument<ByteArray>("bytes")!!); true }
            "readFromFolder" -> off { AutoBackupFolder.read(ctx, tree!!, call.argument<String>("name")!!) }
            "deleteFromFolder" -> off { AutoBackupFolder.delete(ctx, tree!!, call.argument<String>("name")!!); true }
            "releaseFolder" -> off { if (tree != null) AutoBackupFolder.release(ctx, tree); true }
            "getSecret" -> off { AutoBackupFolder.getSecret(ctx, call.argument<String>("name")!!) }
            "putSecret" -> off { AutoBackupFolder.putSecret(ctx, call.argument<String>("name")!!, call.argument<String>("value")); true }
            else -> return false
        }
        return true
    }

    private fun launchPicker(i: Intent, code: Int) {
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(i, code)
        } catch (e: Exception) {
            pendingFile?.error("no_picker", "No file picker on this phone", null)
            pendingFile = null
            pendingBytes = null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_SAVE && requestCode != REQ_OPEN && requestCode != REQ_TREE) return
        val result = pendingFile ?: return
        val bytes = pendingBytes
        pendingFile = null
        pendingBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(if (requestCode == REQ_SAVE) false else null)
            return
        }
        if (requestCode == REQ_TREE) {
            try {
                AutoBackupFolder.takePermission(applicationContext, uri)
                result.success(mapOf("uri" to uri.toString(), "name" to AutoBackupFolder.displayName(applicationContext, uri)))
            } catch (e: Exception) {
                result.error("io", e.message ?: "Couldn't use that folder", null)
            }
            return
        }
        try {
            if (requestCode == REQ_SAVE) {
                contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes ?: ByteArray(0)) }
                    ?: throw IllegalStateException("Couldn't open that location")
                result.success(true)
            } else {
                val read = contentResolver.openInputStream(uri)?.use { input ->
                    val out = java.io.ByteArrayOutputStream()
                    val buf = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        total += n
                        if (total > MAX_BACKUP_BYTES) throw IllegalStateException("That file is too big to be a skyband backup")
                        out.write(buf, 0, n)
                    }
                    out.toByteArray()
                } ?: throw IllegalStateException("Couldn't open that file")
                result.success(read)
            }
        } catch (e: Exception) {
            result.error("io", e.message ?: "File error", null)
        }
    }

    companion object {
        private const val REQ_SAVE = 4101
        private const val REQ_OPEN = 4102
        private const val REQ_NOTIFY = 4103
        private const val REQ_TREE = 4104

        /** Must match androidNotificationChannelId in Dart (main.dart). */
        const val PLAYBACK_CHANNEL = "io.github.m4roon3d.skyband.nowplaying"
        private const val OLD_PLAYBACK_CHANNEL = "io.github.m4roon3d.skyband.playback"
        private const val MAX_BACKUP_BYTES = 8 * 1024 * 1024

        /** Survives activity recreation; read once by Dart at start. */
        @Volatile
        var launchAction: String? = null
    }
}
