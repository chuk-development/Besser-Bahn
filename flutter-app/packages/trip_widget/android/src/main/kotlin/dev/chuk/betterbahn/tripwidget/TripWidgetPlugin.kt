package dev.chuk.betterbahn.tripwidget

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Takes the snapshot from Dart, stores it, and redraws the widgets.
 *
 * A plugin (not a MainActivity channel) so it exists in every engine the app
 * starts, the same reasoning as live_update. Storing needs only a Context.
 */
class TripWidgetPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private var channel: MethodChannel? = null
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.chuk.betterbahn/trip_widget")
            .also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context
        if (ctx == null) {
            result.error("NO_CONTEXT", "Plugin is not attached", null)
            return
        }
        when (call.method) {
            "publish" -> {
                val json = call.argument<String>("json")
                ctx.getSharedPreferences(TripWidgetProvider.PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putString(TripWidgetProvider.KEY_JSON, json)
                    .apply()
                runCatching { TripWidgetProvider.updateAll(ctx) }
                result.success(null)
            }
            "hasWidgets" -> result.success(runCatching { TripWidgetProvider.hasWidgets(ctx) }.getOrDefault(false))
            else -> result.notImplemented()
        }
    }
}
