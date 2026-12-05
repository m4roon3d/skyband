package io.github.m4roon3d.skyband

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The skyband home-screen widget: station artwork, what's on, save, previous / play / next,
 * on a rounded card whose background opacity (0 = fully clear, 100 = solid) is set in the app.
 *
 * Buttons go to the running app through a method channel, so they behave exactly like the in-app
 * buttons. When skyband isn't running, play opens it and starts the last station.
 */
class SkybandWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, mgr: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) render(context, mgr, id)
    }

    override fun onAppWidgetOptionsChanged(context: Context, mgr: AppWidgetManager, id: Int, newOptions: Bundle) {
        render(context, mgr, id)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != ACTION_COMMAND) return
        val cmd = intent.getStringExtra(EXTRA_CMD) ?: return
        val engine = FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId())
        if (engineAlive && engine != null) {
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).invokeMethod("action", cmd)
        } else {
            // skyband was closed since the widget was drawn: redraw so play opens the app.
            engineAlive = false
            refreshAll(context)
        }
    }

    companion object {
        const val CHANNEL = "skyband/widget"
        const val ACTION_COMMAND = "io.github.m4roon3d.skyband.WIDGET_COMMAND"
        const val ACTION_LAUNCH = "io.github.m4roon3d.skyband.WIDGET_LAUNCH"
        const val EXTRA_CMD = "cmd"
        private const val PREFS = "skyband_widget"

        /** True once the Flutter side has talked to us in this process. Resets when the process dies. */
        @Volatile
        var engineAlive = false

        private var artCache: Pair<String, Bitmap>? = null

        fun ids(context: Context): IntArray =
            AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, SkybandWidgetProvider::class.java))

        fun save(context: Context, data: Map<String, Any?>) {
            val e = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            for ((k, v) in data) {
                when (v) {
                    null -> e.remove(k)
                    is String -> e.putString(k, v)
                    is Boolean -> e.putBoolean(k, v)
                    // ARGB colours above 0x7FFFFFFF arrive as Long: keep the low 32 bits.
                    is Number -> e.putInt(k, v.toLong().toInt())
                }
            }
            e.apply()
        }

        fun refreshAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            for (id in ids(context)) render(context, mgr, id)
        }

        private fun render(context: Context, mgr: AppWidgetManager, id: Int) {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val minH = mgr.getAppWidgetOptions(id)?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0) ?: 0
            val compact = minH in 1..99
            val v = RemoteViews(context.packageName, if (compact) R.layout.widget_skyband_compact else R.layout.widget_skyband)

            val alive = engineAlive
            val hasStation = p.getBoolean("hasStation", false)
            val status = if (alive) p.getString("status", "idle") ?: "idle" else "idle"
            val playing = status == "playing" || status == "loading"
            val opacity = p.getInt("opacity", 70).coerceIn(0, 100)
            val glow = p.getBoolean("glow", true)
            val bg = p.getInt("bg", 0xFF070B12.toInt())
            val text = p.getInt("text", 0xFFE2E8F0.toInt())
            val muted = p.getInt("muted", 0xFF94A3B8.toInt())
            val accent = p.getInt("accent", 0xFFFF7A18.toInt())
            val accent2 = p.getInt("accent2", 0xFF2EE59D.toInt())
            val onAccent = p.getInt("onAccent", 0xFF070B12.toInt())
            val gold = p.getInt("gold", 0xFFFBBF24.toInt())

            // Card: the colour is opaque, its strength comes from the image alpha.
            v.setInt(R.id.w_bg, "setColorFilter", bg or 0xFF000000.toInt())
            v.setInt(R.id.w_bg, "setImageAlpha", opacity * 255 / 100)
            val glowAlpha = if (glow) (70 + opacity * 1.3).toInt().coerceAtMost(200) else 0
            v.setInt(R.id.w_glow1, "setColorFilter", accent)
            v.setInt(R.id.w_glow1, "setImageAlpha", glowAlpha)
            v.setInt(R.id.w_glow2, "setColorFilter", accent2)
            v.setInt(R.id.w_glow2, "setImageAlpha", glowAlpha * 2 / 3)

            // Text.
            v.setTextViewText(R.id.w_title, p.getString("title", null) ?: "skyband")
            v.setTextViewText(
                R.id.w_subtitle,
                if (!alive && hasStation) context.getString(R.string.widget_tap_to_resume)
                else p.getString("subtitle", null) ?: context.getString(R.string.widget_tap_to_tune)
            )
            v.setTextColor(R.id.w_title, text)
            v.setTextColor(R.id.w_subtitle, muted)

            // Artwork: the app's generated tile, else the initials on an accent square.
            v.setInt(R.id.w_art_bg, "setColorFilter", accent)
            v.setTextViewText(R.id.w_initial, p.getString("initials", null) ?: "♪")
            v.setTextColor(R.id.w_initial, onAccent)
            val art = loadArt(p.getString("art", null))
            if (art != null) {
                v.setImageViewBitmap(R.id.w_art, art)
                v.setViewVisibility(R.id.w_art, View.VISIBLE)
            } else {
                v.setViewVisibility(R.id.w_art, View.GONE)
            }

            // Controls.
            v.setInt(R.id.w_play_bg, "setColorFilter", accent)
            v.setImageViewResource(R.id.w_play_icon, if (playing) R.drawable.ic_w_pause else R.drawable.ic_w_play)
            v.setInt(R.id.w_play_icon, "setColorFilter", onAccent)
            v.setContentDescription(R.id.w_play, context.getString(if (playing) R.string.widget_pause else R.string.widget_play))
            v.setInt(R.id.w_prev, "setColorFilter", text)
            v.setInt(R.id.w_next, "setColorFilter", text)

            if (!compact) {
                val (label, color) = when (status) {
                    "playing" -> context.getString(R.string.widget_live) to accent2
                    "loading" -> context.getString(R.string.widget_tuning) to gold
                    "paused" -> context.getString(R.string.widget_paused) to muted
                    else -> "skyband" to muted
                }
                v.setTextViewText(R.id.w_status, label)
                v.setTextColor(R.id.w_status, color)
                v.setInt(R.id.w_eq, "setColorFilter", accent2)
                v.setViewVisibility(R.id.w_eq, if (status == "playing") View.VISIBLE else View.GONE)
                v.setTextColor(R.id.w_brand, muted)
                val fav = p.getBoolean("favorite", false)
                v.setImageViewResource(R.id.w_fav, if (fav) R.drawable.ic_w_heart else R.drawable.ic_w_heart_outline)
                v.setInt(R.id.w_fav, "setColorFilter", if (fav) accent else muted)
                v.setViewVisibility(R.id.w_fav, if (alive && hasStation) View.VISIBLE else View.INVISIBLE)
                v.setContentDescription(R.id.w_fav, context.getString(if (fav) R.string.widget_unsave else R.string.widget_save))
            }

            // Taps.
            v.setOnClickPendingIntent(R.id.w_root, openApp(context, null))
            if (alive) {
                v.setOnClickPendingIntent(R.id.w_play, command(context, "toggle", 1))
                v.setOnClickPendingIntent(R.id.w_prev, command(context, "previous", 2))
                v.setOnClickPendingIntent(R.id.w_next, command(context, "next", 3))
                if (!compact) v.setOnClickPendingIntent(R.id.w_fav, command(context, "favorite", 4))
            } else {
                v.setOnClickPendingIntent(R.id.w_play, openApp(context, "play"))
                v.setOnClickPendingIntent(R.id.w_prev, openApp(context, null))
                v.setOnClickPendingIntent(R.id.w_next, openApp(context, null))
            }

            mgr.updateAppWidget(id, v)
        }

        private fun loadArt(path: String?): Bitmap? {
            if (path.isNullOrEmpty()) return null
            artCache?.let { if (it.first == path) return it.second }
            return try {
                val f = File(path)
                if (!f.exists()) return null
                val opts = BitmapFactory.Options().apply { inSampleSize = 2 } // 512 → 256 px: plenty for a widget
                BitmapFactory.decodeFile(path, opts)?.also { artCache = path to it }
            } catch (e: Exception) {
                null
            }
        }

        private fun command(context: Context, cmd: String, code: Int): PendingIntent {
            val i = Intent(context, SkybandWidgetProvider::class.java)
                .setAction(ACTION_COMMAND)
                .putExtra(EXTRA_CMD, cmd)
            return PendingIntent.getBroadcast(context, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        private fun openApp(context: Context, cmd: String?): PendingIntent {
            val i = Intent(context, MainActivity::class.java)
                .setAction(if (cmd != null) ACTION_LAUNCH else Intent.ACTION_MAIN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (cmd != null) i.putExtra(EXTRA_CMD, cmd)
            return PendingIntent.getActivity(context, if (cmd != null) 11 else 10, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
