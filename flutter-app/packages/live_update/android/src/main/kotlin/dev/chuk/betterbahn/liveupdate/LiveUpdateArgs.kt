package dev.chuk.betterbahn.liveupdate

import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * Reads the arguments of a `post` call. They arrive from Dart over the channel,
 * or from the stored steps ([LiveUpdateSchedule]) when Dart is not running.
 */
@Suppress("UNCHECKED_CAST")
object LiveUpdateArgs {
    fun spec(ctx: Context, args: Map<String, Any?>): TripLiveUpdate.Spec {
        val segments = ((args["segments"] as? List<Map<String, Any?>>) ?: emptyList())
            .map {
                TripLiveUpdate.Segment(
                    minutes = (it["minutes"] as? Number)?.toInt() ?: 1,
                    color = (it["color"] as? Number)?.toInt() ?: 0xFF9AA0A6.toInt(),
                )
            }
        val metrics = ((args["metrics"] as? List<Map<String, Any?>>) ?: emptyList())
            .mapNotNull { metric(it) }

        // Tapping the chip opens the app, which lands on the trip — the same
        // place the ordinary trip notifications go.
        val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        val tripKey = (args["tripKey"] as? String)
        val contentIntent = launch?.let {
            if (!tripKey.isNullOrEmpty()) it.putExtra(LiveUpdatePlugin.EXTRA_TRIP_KEY, tripKey)
            PendingIntent.getActivity(
                ctx,
                0,
                it.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val deleteIntent = PendingIntent.getBroadcast(
            ctx,
            0,
            Intent(ctx, LiveUpdateReceiver::class.java)
                .setAction(TripLiveUpdate.ACTION_DISMISSED)
                .putExtra(LiveUpdatePlugin.EXTRA_TRIP_KEY, tripKey),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        // By resource id, never by name: the release build drops resources no
        // code refers to, and Dart code does not count. The train icons were
        // gone from the 2.10.0 APK and the chat bubble stood in for them (#139).
        val iconRes = when (args["smallIcon"] as? String) {
            "ic_stat_train_alert" -> R.drawable.ic_stat_train_alert
            else -> R.drawable.ic_stat_train
        }

        return TripLiveUpdate.Spec(
            title = (args["title"] as? String) ?: "",
            text = (args["text"] as? String) ?: "",
            chipText = (args["chipText"] as? String),
            subText = (args["subText"] as? String),
            nowbarPrimary = (args["nowbarPrimary"] as? String),
            nowbarSecondary = (args["nowbarSecondary"] as? String),
            chipExpandedText = (args["chipExpandedText"] as? String),
            segments = segments,
            transferPoints = (args["points"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }
                ?: emptyList(),
            transferColor =
                (args["transferColor"] as? Number)?.toInt() ?: 0xFFF29D38.toInt(),
            progressMinutes = (args["progress"] as? Number)?.toInt() ?: 0,
            etaEpochMillis = (args["etaEpochMillis"] as? Number)?.toLong(),
            smallIconRes = iconRes,
            contentIntent = contentIntent,
            deleteIntent = deleteIntent,
            metrics = metrics,
            criticalMetric = (args["criticalMetric"] as? Number)?.toInt() ?: -1,
            titleSemantic = (args["titleSemantic"] as? Number)?.toInt()
                ?: SemanticStyle.UNSPECIFIED,
            channelName = (args["channelName"] as? String),
            channelDescription = (args["channelDescription"] as? String),
            timeoutAtMillis = (args["endsAt"] as? Number)?.toLong(),
            style = when ((args["style"] as? String)) {
                "progress" -> TripLiveUpdate.StyleMode.PROGRESS
                "metric" -> TripLiveUpdate.StyleMode.METRIC
                else -> TripLiveUpdate.StyleMode.AUTO
            },
        )
    }

    private fun metric(map: Map<String, Any?>): TripLiveUpdate.Metric? {
        val label = map["label"] as? String ?: return null
        val kind = when (map["kind"] as? String) {
            "count" -> TripLiveUpdate.MetricKind.COUNT
            "clock" -> TripLiveUpdate.MetricKind.CLOCK
            "text" -> TripLiveUpdate.MetricKind.TEXT
            else -> return null
        }
        return TripLiveUpdate.Metric(
            label = label,
            kind = kind,
            number = (map["number"] as? Number)?.toInt() ?: 0,
            text = map["text"] as? String,
            unit = map["unit"] as? String,
            semanticStyle = (map["semantic"] as? Number)?.toInt() ?: SemanticStyle.UNSPECIFIED,
        )
    }
}
