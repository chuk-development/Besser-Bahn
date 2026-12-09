package dev.chuk.betterbahn.tripwidget

import kotlin.math.max

/**
 * The snapshot the app writes, as plain data — no Android types, so the
 * countdown logic runs in a pure JVM test.
 *
 * Dart does the hard part (live times, platforms, transfers) and cuts every
 * trip into [Phase]s: "before departure", "on train 1", "changing trains",
 * "on train 2", … Each phase holds until an absolute time. The widget only has
 * to find the phase that holds now and count down to its [Phase.at]; that is
 * why it stays right between two snapshots without any Dart running.
 */
data class Snapshot(
    val trips: List<Trip>,
    val updatedClock: String?,
    /**
     * Widget words in the app language, sent by the app (#125). Android picks
     * `strings.xml` by the phone language, which can differ from the app's.
     * Empty for a snapshot from an older app: then the resources apply.
     */
    val words: Map<String, String> = emptyMap(),
)

data class Trip(
    val key: String,
    val title: String,
    /** "Fr. 12.12." — shown instead of a countdown when it is a day or more away. */
    val day: String?,
    val phases: List<Phase>,
)

data class Phase(
    /** Epoch ms: the phase holds while now is before this. */
    val until: Long,
    /** Epoch ms the countdown runs to (departure or arrival). */
    val at: Long,
    /** "Abfahrt", "Ankunft Hannover Hbf", "Umstieg · Abfahrt". */
    val label: String,
    /** "12:34", Berlin time, formatted by the app. */
    val clock: String?,
    val line: String?,
    val platform: String?,
    val platformChanged: Boolean,
    /** Live delay in minutes; null when no live data. */
    val delay: Int?,
    val cancelled: Boolean,
    /** "Umstieg Hannover Hbf · 12 Min" — the next change, or null. */
    val next: String?,
    /** The next change is at risk (too short or already missed). */
    val nextAtRisk: Boolean,
)

/** What the widget shows right now. */
data class Shown(val trip: Trip, val phase: Phase, val minutes: Long)

object TripWidgetModel {
    /** The first trip with a phase still ahead, and that phase. */
    fun pick(snapshot: Snapshot?, now: Long): Shown? {
        snapshot ?: return null
        for (trip in snapshot.trips) {
            val phase = trip.phases.firstOrNull { now < it.until } ?: continue
            return Shown(trip, phase, minutesUntil(phase.at, now))
        }
        return null
    }

    /** Whole minutes to [at], rounded up: 30 s left is "1 Min", not "0". */
    fun minutesUntil(at: Long, now: Long): Long {
        val ms = at - now
        if (ms <= 0) return 0
        return (ms + 59_999) / 60_000
    }

    /**
     * The big countdown text. Strings come in from resources so all German
     * text stays in one place (strings.xml).
     */
    fun countdown(minutes: Long, day: String?, words: Words): String = when {
        minutes <= 0 -> words.now
        minutes < 60 -> words.minutes.format(minutes)
        minutes < 24 * 60 -> {
            val m = minutes % 60
            if (m == 0L) words.hours.format(minutes / 60)
            else words.hoursMinutes.format(minutes / 60, m)
        }
        else -> day ?: words.hours.format(minutes / 60)
    }

    data class Words(
        val now: String,
        val minutes: String,
        val hours: String,
        val hoursMinutes: String,
    )

    /**
     * When to redraw next: at the next minute boundary while the countdown is
     * under two hours (that is when the minutes matter), else every 15 minutes,
     * and never later than the end of the current phase.
     */
    fun nextTick(shown: Shown?, now: Long): Long? {
        shown ?: return null
        val minute = 60_000L
        val step = if (shown.minutes <= 120) {
            // Re-draw just after the shown (rounded-up) value drops by one.
            val toAt = shown.phase.at - now
            val rem = if (toAt > 0) toAt % minute else minute
            (if (rem == 0L) minute else rem) + 500
        } else {
            15 * minute
        }
        val untilEnd = shown.phase.until - now
        return now + max(1_000L, minOf(step, untilEnd))
    }
}
