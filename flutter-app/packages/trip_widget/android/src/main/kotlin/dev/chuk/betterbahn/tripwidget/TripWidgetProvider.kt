package dev.chuk.betterbahn.tripwidget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * Home-screen widget: the next or running saved trip (#65).
 *
 * Renders the snapshot the app stored (see [TripWidgetPlugin]) and counts down
 * by itself. While the countdown is short it re-draws every minute with a
 * NON-wakeup alarm: it fires only while the phone is awake anyway, so a widget
 * nobody looks at costs no battery. `updatePeriodMillis` (30 min) is the
 * fallback after a reboot, which clears alarms.
 */
class TripWidgetProvider : AppWidgetProvider() {

    companion object {
        const val PREFS = "trip_widget"
        const val KEY_JSON = "snapshot_json"
        const val ACTION_TICK = "dev.chuk.betterbahn.tripwidget.TICK"

        /**
         * The live_update plugin already reads this extra on the launch intent
         * and opens that trip (cold start and running app). Re-using it means a
         * tap on the widget behaves exactly like a tap on the Live Update chip.
         */
        private const val EXTRA_TRIP_KEY = "dev.chuk.betterbahn.LIVE_TRIP_KEY"

        fun updateAll(ctx: Context) {
            val manager = AppWidgetManager.getInstance(ctx)
            val ids = manager.getAppWidgetIds(ComponentName(ctx, TripWidgetProvider::class.java))
            render(ctx, manager, ids)
        }

        fun hasWidgets(ctx: Context): Boolean = AppWidgetManager.getInstance(ctx)
            .getAppWidgetIds(ComponentName(ctx, TripWidgetProvider::class.java))
            .isNotEmpty()

        private fun render(ctx: Context, manager: AppWidgetManager, ids: IntArray) {
            if (ids.isEmpty()) {
                cancelTick(ctx)
                return
            }
            val now = System.currentTimeMillis()
            val snapshot = load(ctx)
            val shown = TripWidgetModel.pick(snapshot, now)
            val words = snapshot?.words ?: emptyMap()
            val views = if (shown == null) {
                emptyViews(ctx, words)
            } else {
                tripViews(ctx, shown, snapshot?.updatedClock, words)
            }
            for (id in ids) manager.updateAppWidget(id, views)
            scheduleTick(ctx, TripWidgetModel.nextTick(shown, now), now)
        }

        fun load(ctx: Context): Snapshot? {
            val raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY_JSON, null) ?: return null
            return runCatching { parse(JSONObject(raw)) }.getOrNull()
        }

        private fun parse(json: JSONObject): Snapshot {
            val trips = mutableListOf<Trip>()
            val arr = json.optJSONArray("trips")
            if (arr != null) for (i in 0 until arr.length()) {
                val t = arr.getJSONObject(i)
                val phases = mutableListOf<Phase>()
                val pa = t.optJSONArray("phases")
                if (pa != null) for (j in 0 until pa.length()) {
                    val p = pa.getJSONObject(j)
                    phases += Phase(
                        until = p.getLong("until"),
                        at = p.getLong("at"),
                        label = p.optString("label"),
                        clock = p.str("clock"),
                        line = p.str("line"),
                        platform = p.str("platform"),
                        platformChanged = p.optBoolean("platformChanged"),
                        delay = if (p.has("delay") && !p.isNull("delay")) p.getInt("delay") else null,
                        cancelled = p.optBoolean("cancelled"),
                        next = p.str("next"),
                        nextAtRisk = p.optBoolean("nextAtRisk"),
                    )
                }
                trips += Trip(
                    key = t.optString("key"),
                    title = t.optString("title"),
                    day = t.str("day"),
                    phases = phases,
                )
            }
            val words = mutableMapOf<String, String>()
            json.optJSONObject("words")?.let { w ->
                for (k in w.keys()) w.optString(k).takeIf { it.isNotEmpty() }?.let { words[k] = it }
            }
            return Snapshot(trips, json.str("updated"), words)
        }

        private fun JSONObject.str(name: String): String? =
            if (has(name) && !isNull(name)) optString(name).takeIf { it.isNotEmpty() } else null

        /**
         * A widget word: the app's text from the snapshot when it sent one,
         * else the resource (phone language). Both are Java format strings.
         */
        private fun word(ctx: Context, words: Map<String, String>, key: String, res: Int, vararg args: Any): String {
            val sent = words[key]
            if (sent != null) {
                return runCatching { if (args.isEmpty()) sent else sent.format(*args) }
                    .getOrElse { ctx.resources.getString(res, *args) }
            }
            return ctx.resources.getString(res, *args)
        }

        private fun emptyViews(ctx: Context, words: Map<String, String>): RemoteViews =
            RemoteViews(ctx.packageName, R.layout.trip_widget).apply {
                setTextViewText(R.id.trip_empty_title, word(ctx, words, "empty", R.string.trip_widget_empty))
                setTextViewText(R.id.trip_empty_hint, word(ctx, words, "emptyHint", R.string.trip_widget_empty_hint))
                setViewVisibility(R.id.trip_content, View.GONE)
                setViewVisibility(R.id.trip_empty, View.VISIBLE)
                setOnClickPendingIntent(R.id.trip_root, launchIntent(ctx, null))
            }

        private fun tripViews(
            ctx: Context,
            shown: Shown,
            updated: String?,
            sent: Map<String, String>,
        ): RemoteViews {
            val res = ctx.resources
            val p = shown.phase
            val words = TripWidgetModel.Words(
                now = sent["now"] ?: res.getString(R.string.trip_widget_now),
                minutes = sent["minutes"] ?: res.getString(R.string.trip_widget_minutes),
                hours = sent["hours"] ?: res.getString(R.string.trip_widget_hours),
                hoursMinutes = sent["hoursMinutes"] ?: res.getString(R.string.trip_widget_hours_minutes),
            )
            val v = RemoteViews(ctx.packageName, R.layout.trip_widget)
            v.setViewVisibility(R.id.trip_content, View.VISIBLE)
            v.setViewVisibility(R.id.trip_empty, View.GONE)
            v.setTextViewText(R.id.trip_title, shown.trip.title)
            val far = shown.minutes >= 24 * 60
            v.setTextViewText(
                R.id.trip_label,
                if (far) p.label else word(ctx, sent, "labelIn", R.string.trip_widget_label_in, p.label),
            )
            v.setTextViewText(
                R.id.trip_countdown,
                TripWidgetModel.countdown(shown.minutes, shown.trip.day, words),
            )
            v.text(R.id.trip_clock, p.clock)

            // Delay chip: red for late or cancelled, green for on time, gone
            // without live data (no claim we cannot back).
            when {
                p.cancelled -> {
                    v.setTextViewText(R.id.trip_delay, word(ctx, sent, "cancelled", R.string.trip_widget_cancelled))
                    v.setInt(R.id.trip_delay, "setBackgroundResource", R.drawable.trip_widget_chip_bad)
                    v.setViewVisibility(R.id.trip_delay, View.VISIBLE)
                }
                p.delay != null && p.delay >= 1 -> {
                    v.setTextViewText(R.id.trip_delay, res.getString(R.string.trip_widget_delay, p.delay))
                    v.setInt(R.id.trip_delay, "setBackgroundResource", R.drawable.trip_widget_chip_bad)
                    v.setViewVisibility(R.id.trip_delay, View.VISIBLE)
                }
                p.delay != null -> {
                    v.setTextViewText(R.id.trip_delay, word(ctx, sent, "onTime", R.string.trip_widget_on_time))
                    v.setInt(R.id.trip_delay, "setBackgroundResource", R.drawable.trip_widget_chip_good)
                    v.setViewVisibility(R.id.trip_delay, View.VISIBLE)
                }
                else -> v.setViewVisibility(R.id.trip_delay, View.GONE)
            }

            v.text(R.id.trip_line, p.line)
            if (p.platform != null) {
                v.setTextViewText(R.id.trip_platform, word(ctx, sent, "platform", R.string.trip_widget_platform, p.platform))
                v.setInt(
                    R.id.trip_platform,
                    "setBackgroundResource",
                    if (p.platformChanged) R.drawable.trip_widget_chip_bad else R.drawable.trip_widget_chip,
                )
                v.setViewVisibility(R.id.trip_platform, View.VISIBLE)
            } else {
                v.setViewVisibility(R.id.trip_platform, View.GONE)
            }
            v.text(R.id.trip_next, p.next)
            v.text(R.id.trip_updated, updated?.let { word(ctx, sent, "updated", R.string.trip_widget_updated, it) })
            v.setTextColor(
                R.id.trip_next,
                ctx.getColor(if (p.nextAtRisk) R.color.trip_widget_bad else R.color.trip_widget_text_secondary),
            )
            v.setOnClickPendingIntent(R.id.trip_root, launchIntent(ctx, shown.trip.key))
            return v
        }

        private fun RemoteViews.text(id: Int, value: String?) {
            if (value.isNullOrEmpty()) {
                setViewVisibility(id, View.GONE)
            } else {
                setTextViewText(id, value)
                setViewVisibility(id, View.VISIBLE)
            }
        }

        private fun launchIntent(ctx: Context, tripKey: String?): PendingIntent? {
            val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: return null
            launch.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (!tripKey.isNullOrEmpty()) launch.putExtra(EXTRA_TRIP_KEY, tripKey)
            // Request code 65 keeps this apart from the Live Update's own
            // content intent (request code 0), which carries another extra.
            return PendingIntent.getActivity(
                ctx,
                65,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun tickIntent(ctx: Context): PendingIntent = PendingIntent.getBroadcast(
            ctx,
            65,
            Intent(ctx, TripWidgetProvider::class.java).setAction(ACTION_TICK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        private fun scheduleTick(ctx: Context, at: Long?, now: Long) {
            val alarms = ctx.getSystemService(AlarmManager::class.java) ?: return
            if (at == null) {
                alarms.cancel(tickIntent(ctx))
                return
            }
            // ELAPSED_REALTIME (not _WAKEUP): delivered when the device is
            // awake, which is the only time anyone sees the widget. setWindow
            // needs no exact-alarm permission; 20 s of slack is invisible on a
            // minute display.
            val trigger = SystemClock.elapsedRealtime() + (at - now)
            alarms.setWindow(AlarmManager.ELAPSED_REALTIME, trigger, 20_000L, tickIntent(ctx))
        }

        private fun cancelTick(ctx: Context) {
            ctx.getSystemService(AlarmManager::class.java)?.cancel(tickIntent(ctx))
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TICK) updateAll(context)
    }

    override fun onDisabled(context: Context) {
        cancelTick(context)
    }
}
