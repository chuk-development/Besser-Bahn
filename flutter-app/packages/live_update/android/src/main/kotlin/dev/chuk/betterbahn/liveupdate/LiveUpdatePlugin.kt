package dev.chuk.betterbahn.liveupdate

import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The Live Update channel, as a plugin rather than something hung off
 * `MainActivity`.
 *
 * That is the whole point: the trip has to keep updating while the phone is in a
 * pocket and the UI is gone. The background tracker runs in a headless engine,
 * and a handler registered in `MainActivity.configureFlutterEngine` simply does
 * not exist there — the Live Update would go stale exactly when it matters most.
 * A `FlutterPlugin` attaches to *every* engine, and posting a notification needs
 * only a `Context`.
 */
class LiveUpdatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware,
    PluginRegistry.NewIntentListener {

    companion object {
        private const val CHANNEL = "dev.chuk.betterbahn/live_update"

        /** Intent extra on the chip's tap: the key of the trip it shows. */
        const val EXTRA_TRIP_KEY = "dev.chuk.betterbahn.LIVE_TRIP_KEY"

        /** The plugin of every engine in this process, all on the main thread. */
        private val attached = mutableSetOf<LiveUpdatePlugin>()

        /** Tells Dart, where it runs, that the Live Update was swiped away. */
        fun notifyDismissed() {
            for (plugin in attached) plugin.channel?.invokeMethod("onDismissed", null)
        }
    }

    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activityBinding: ActivityPluginBinding? = null

    /**
     * The trip key a tap on the chip started (or resumed) the activity with.
     * Taken once by Dart (`takeLaunchTripKey`) so a later resume doesn't jump
     * to the trip again.
     */
    private var pendingTripKey: String? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val ctx = binding.applicationContext
        context = ctx
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        attached += this
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attached -= this
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    // --- Tap on the chip → open that trip ------------------------------------

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addOnNewIntentListener(this)
        // Cold start from the chip: the extra rides on the launch intent.
        consumeTripKey(binding.activity.intent)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding = null
    }

    /** App already running (SINGLE_TOP): the tap arrives here. */
    override fun onNewIntent(intent: Intent): Boolean {
        val key = consumeTripKey(intent) ?: return false
        channel?.invokeMethod("onTripTapped", key)
        return false
    }

    private fun consumeTripKey(intent: Intent?): String? {
        val key = intent?.getStringExtra(EXTRA_TRIP_KEY)?.takeIf { it.isNotEmpty() }
        if (key != null) {
            pendingTripKey = key
            intent.removeExtra(EXTRA_TRIP_KEY)
        }
        return key
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context
        if (ctx == null) {
            result.error("NO_CONTEXT", "Plugin is not attached", null)
            return
        }
        when (call.method) {
            "isSupported" -> result.success(TripLiveUpdate.isSupported(ctx))
            "isPromoted" -> result.success(TripLiveUpdate.isPromoted(ctx))
            "hasMetricStyle" -> result.success(Api37.available)
            "takeLaunchTripKey" -> {
                result.success(pendingTripKey)
                pendingTripKey = null
            }
            "forgetDismissed" -> {
                LiveUpdateSchedule.forgetDismissed(ctx)
                result.success(null)
            }
            "cancel" -> {
                LiveUpdateSchedule.clear(ctx)
                TripLiveUpdate.cancel(ctx)
                result.success(null)
            }
            "post" -> {
                val args = call.arguments<Map<String, Any?>>() ?: emptyMap()
                if (LiveUpdateSchedule.isDismissed(ctx, args["tripKey"] as? String)) {
                    result.success(mapOf("promoted" to false, "style" to "dismissed"))
                    return
                }
                val posted = TripLiveUpdate.post(ctx, LiveUpdateArgs.spec(ctx, args))
                LiveUpdateSchedule.store(
                    ctx,
                    args["steps"] as? String,
                    (args["endsAt"] as? Number)?.toLong() ?: 0L,
                )
                result.success(
                    mapOf("promoted" to posted.promoted, "style" to posted.style)
                )
            }
            else -> result.notImplemented()
        }
    }
}
