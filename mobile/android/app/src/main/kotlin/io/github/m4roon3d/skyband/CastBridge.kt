package io.github.m4roon3d.skyband

import android.content.Context
import android.net.Uri
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.cast.framework.media.RemoteMediaClient
import com.google.android.gms.common.images.WebImage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Google Cast with the Default Media Receiver: no receiver app of our own is needed. */
class CastOptionsProvider : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions = CastOptions.Builder()
        .setReceiverApplicationId(CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID)
        .setStopReceiverApplicationWhenEndingSession(true)
        .build()

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}

/**
 * Finds Chromecasts and Cast speakers (Nest, Google TV, many TVs and soundbars) on the Wi-Fi, connects to the
 * one picked in skyband's own list, and plays the station's stream URL on it. Channel "skyband/cast".
 *
 * Dart → native: discover(on), connect(id), load({url, title, subtitle, art, contentType}), play, pause, disconnect.
 * Native → Dart: devices([{id, name, description}]), state({connected, device, playing}).
 */
class CastBridge(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "skyband/cast")
    private var castContext: CastContext? = null
    private var router: MediaRouter? = null
    private var selector: MediaRouteSelector? = null
    private var discovering = false
    private var available = true

    private val routerCallback = object : MediaRouter.Callback() {
        override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) = sendDevices()
        override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) = sendDevices()
        override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) = sendDevices()
    }

    private val sessionListener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarted(session: CastSession, sessionId: String) = sendState()
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) = sendState()
        override fun onSessionEnded(session: CastSession, error: Int) = sendState()
        override fun onSessionStartFailed(session: CastSession, error: Int) {
            channel.invokeMethod("error", "Couldn’t connect (error $error)")
            sendState()
        }
        override fun onSessionSuspended(session: CastSession, reason: Int) = sendState()
        override fun onSessionStarting(session: CastSession) {}
        override fun onSessionEnding(session: CastSession) {}
        override fun onSessionResuming(session: CastSession, sessionId: String) {}
        override fun onSessionResumeFailed(session: CastSession, error: Int) = sendState()
    }

    private val mediaCallback = object : RemoteMediaClient.Callback() {
        override fun onStatusUpdated() = sendState()
    }
    private var watchedClient: RemoteMediaClient? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (!ensure()) {
                result.success(false)
                return@setMethodCallHandler
            }
            when (call.method) {
                "discover" -> {
                    setDiscovery(call.arguments as? Boolean ?: false)
                    result.success(true)
                }
                "connect" -> result.success(connect(call.arguments as? String ?: ""))
                "load" -> {
                    @Suppress("UNCHECKED_CAST")
                    result.success(load(call.arguments as? Map<String, Any?> ?: emptyMap()))
                }
                "play" -> {
                    client()?.play()
                    result.success(client() != null)
                }
                "pause" -> {
                    client()?.pause()
                    result.success(client() != null)
                }
                "disconnect" -> {
                    castContext?.sessionManager?.endCurrentSession(true)
                    result.success(true)
                }
                "state" -> result.success(stateMap())
                else -> result.notImplemented()
            }
        }
    }

    /** Cast needs Google Play services; phones without it simply get no devices. */
    private fun ensure(): Boolean {
        if (castContext != null) return true
        if (!available) return false
        return try {
            val cc = CastContext.getSharedInstance(context)
            castContext = cc
            router = MediaRouter.getInstance(context)
            selector = cc.mergedSelector ?: MediaRouteSelector.Builder()
                .addControlCategory(CastMediaControlIntent.categoryForCast(CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID))
                .build()
            cc.sessionManager.addSessionManagerListener(sessionListener, CastSession::class.java)
            true
        } catch (e: Exception) {
            available = false
            false
        }
    }

    private fun setDiscovery(on: Boolean) {
        val r = router ?: return
        val s = selector ?: return
        if (on && !discovering) {
            r.addCallback(s, routerCallback, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY)
            discovering = true
            sendDevices()
        } else if (!on && discovering) {
            r.removeCallback(routerCallback)
            discovering = false
        }
    }

    private fun castRoutes(): List<MediaRouter.RouteInfo> {
        val r = router ?: return emptyList()
        val s = selector ?: return emptyList()
        return r.routes.filter { !it.isDefault && it.isEnabled && it.matchesSelector(s) }
    }

    private fun sendDevices() {
        channel.invokeMethod("devices", castRoutes().map { mapOf("id" to it.id, "name" to it.name, "description" to (it.description ?: "")) })
    }

    private fun connect(id: String): Boolean {
        val r = router ?: return false
        val route = castRoutes().firstOrNull { it.id == id } ?: return false
        r.selectRoute(route) // the Cast framework starts a session for a selected Cast route
        return true
    }

    private fun session(): CastSession? = castContext?.sessionManager?.currentCastSession

    private fun client(): RemoteMediaClient? {
        val c = session()?.remoteMediaClient
        if (c != null && c !== watchedClient) {
            watchedClient?.unregisterCallback(mediaCallback)
            c.registerCallback(mediaCallback)
            watchedClient = c
        }
        return c
    }

    private fun load(args: Map<String, Any?>): Boolean {
        val c = client() ?: return false
        val url = args["url"] as? String ?: return false
        val meta = MediaMetadata(MediaMetadata.MEDIA_TYPE_MUSIC_TRACK).apply {
            putString(MediaMetadata.KEY_TITLE, args["title"] as? String ?: "skyband")
            putString(MediaMetadata.KEY_ARTIST, args["subtitle"] as? String ?: "")
            (args["art"] as? String)?.takeIf { it.startsWith("http") }?.let { addImage(WebImage(Uri.parse(it))) }
        }
        val info = MediaInfo.Builder(url)
            .setStreamType(MediaInfo.STREAM_TYPE_LIVE)
            .setContentType(args["contentType"] as? String ?: "audio/mpeg")
            .setMetadata(meta)
            .build()
        c.load(MediaLoadRequestData.Builder().setMediaInfo(info).setAutoplay(true).build())
        return true
    }

    private fun stateMap(): Map<String, Any?> {
        val s = session()
        val connected = s != null && s.isConnected
        val c = if (connected) client() else null
        return mapOf(
            "connected" to connected,
            "device" to (s?.castDevice?.friendlyName ?: ""),
            "playing" to (c?.isPlaying ?: false),
            "buffering" to (c?.isBuffering ?: false),
        )
    }

    private fun sendState() = channel.invokeMethod("state", stateMap())

    fun dispose() {
        setDiscovery(false)
        castContext?.sessionManager?.removeSessionManagerListener(sessionListener, CastSession::class.java)
        watchedClient?.unregisterCallback(mediaCallback)
    }
}
