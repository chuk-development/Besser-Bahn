package dev.chuk.betterbahn.liveupdate

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * The steps a running trip still has ahead of it: "departs from platform 3",
 * "next stop Lübeck", "change, platform 7", "arrived".
 *
 * Dart works all of them out whenever it posts, because Dart cannot do it when
 * they are due: Android freezes the app soon after it leaves the screen. The
 * Live Update then stayed on "Abfahrt 18:04" for the whole ride, and its
 * countdown ran into negative numbers (#138). Posting a stored step needs only
 * a [Context], so an alarm and a manifest receiver do it without Dart.
 *
 * The alarm does not wake the phone. It is delivered as soon as the phone is
 * awake, and that is the only time anyone looks at the chip.
 */
object LiveUpdateSchedule {
    private const val TAG = "LiveUpdateSchedule"
    private const val PREFS = "live_update"
    private const val KEY_STEPS = "steps"
    private const val KEY_ENDS_AT = "ends_at"
    private const val KEY_DISMISSED = "dismissed_trip"
    private const val REQUEST_CODE = 78

    const val ACTION_STEP = "dev.chuk.betterbahn.LIVE_UPDATE_STEP"

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /**
     * Replaces the stored steps. [steps] is a JSON array of post arguments,
     * each with `from` (epoch millis), sorted by it. The Live Update goes away
     * at [endsAt].
     */
    fun store(
        context: Context,
        steps: String?,
        endsAt: Long,
        now: Long = System.currentTimeMillis(),
    ) {
        if (steps.isNullOrEmpty() || endsAt <= now) {
            clear(context)
            return
        }
        prefs(context).edit()
            .putString(KEY_STEPS, steps)
            .putLong(KEY_ENDS_AT, endsAt)
            .apply()
        arm(context, nextChange(parse(steps), endsAt, now))
    }

    fun clear(context: Context) {
        prefs(context).edit().remove(KEY_STEPS).remove(KEY_ENDS_AT).apply()
        alarms(context)?.cancel(stepIntent(context))
    }

    /** Shows the step that is due at [now], or takes the Live Update down. */
    fun advance(context: Context, now: Long = System.currentTimeMillis()) {
        val stored = prefs(context)
        val steps = parse(stored.getString(KEY_STEPS, null))
        val endsAt = stored.getLong(KEY_ENDS_AT, 0)
        if (steps.isEmpty()) return
        if (now >= endsAt) {
            clear(context)
            TripLiveUpdate.cancel(context)
            return
        }
        due(steps, now)?.let {
            TripLiveUpdate.post(context, LiveUpdateArgs.spec(context, it.toMap()))
        }
        arm(context, nextChange(steps, endsAt, now))
    }

    // --- swiped away ---------------------------------------------------------

    /**
     * The rider swiped the Live Update of [tripKey] away. That has to outlive
     * this process, or the next step or the next app start posts it again.
     */
    fun dismiss(context: Context, tripKey: String?) {
        clear(context)
        prefs(context).edit().putString(KEY_DISMISSED, tripKey.orEmpty()).apply()
    }

    fun isDismissed(context: Context, tripKey: String?): Boolean =
        !tripKey.isNullOrEmpty() &&
            prefs(context).getString(KEY_DISMISSED, null) == tripKey

    fun forgetDismissed(context: Context) {
        prefs(context).edit().remove(KEY_DISMISSED).apply()
    }

    // --- plain logic, tested without a device ---------------------------------

    fun parse(json: String?): List<JSONObject> = runCatching {
        val array = JSONArray(json ?: return emptyList())
        List(array.length()) { array.getJSONObject(it) }
    }.getOrElse {
        Log.w(TAG, "stored steps unreadable: $it")
        emptyList()
    }

    /** The last step that has begun by [now]. */
    fun due(steps: List<JSONObject>, now: Long): JSONObject? =
        steps.lastOrNull { it.getLong("from") <= now }

    fun nextChange(steps: List<JSONObject>, endsAt: Long, now: Long): Long =
        steps.firstOrNull { it.getLong("from") > now }?.getLong("from") ?: endsAt

    // --- alarm ----------------------------------------------------------------

    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)

    private fun stepIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, LiveUpdateReceiver::class.java).setAction(ACTION_STEP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun arm(context: Context, at: Long) {
        val alarms = alarms(context) ?: return
        val intent = stepIntent(context)
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()
        try {
            if (exact) {
                alarms.setExact(AlarmManager.RTC, at, intent)
            } else {
                alarms.setWindow(AlarmManager.RTC, at, 30_000L, intent)
            }
        } catch (e: SecurityException) {
            // The permission went between the check and the call.
            alarms.set(AlarmManager.RTC, at, intent)
        }
    }

    private fun JSONObject.toMap(): Map<String, Any?> =
        keys().asSequence().associateWith { plain(opt(it)) }

    private fun plain(value: Any?): Any? = when (value) {
        JSONObject.NULL -> null
        is JSONObject -> value.toMap()
        is JSONArray -> List(value.length()) { plain(value.opt(it)) }
        else -> value
    }
}

/** Alarm for the next step, and the swipe on the notification. */
class LiveUpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            LiveUpdateSchedule.ACTION_STEP -> LiveUpdateSchedule.advance(context)
            TripLiveUpdate.ACTION_DISMISSED -> {
                LiveUpdateSchedule.dismiss(
                    context,
                    intent.getStringExtra(LiveUpdatePlugin.EXTRA_TRIP_KEY),
                )
                LiveUpdatePlugin.notifyDismissed()
            }
        }
    }
}
