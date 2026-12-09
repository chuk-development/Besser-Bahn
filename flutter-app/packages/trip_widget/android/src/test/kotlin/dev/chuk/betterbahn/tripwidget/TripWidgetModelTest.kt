package dev.chuk.betterbahn.tripwidget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TripWidgetModelTest {
    private val min = 60_000L
    private val words = TripWidgetModel.Words("jetzt", "%d Min", "%d Std", "%1\$d Std %2\$d Min")

    private fun phase(until: Long, label: String) = Phase(
        until = until, at = until, label = label, clock = null, line = null,
        platform = null, platformChanged = false, delay = null, cancelled = false,
        next = null, nextAtRisk = false,
    )

    private val trip1 = Trip("a", "A → B", null, listOf(phase(10 * min, "Abfahrt"), phase(40 * min, "Ankunft B")))
    private val trip2 = Trip("b", "C → D", "Fr. 12.12.", listOf(phase(3000 * min, "Abfahrt")))
    private val snap = Snapshot(listOf(trip1, trip2), "09:00")

    @Test
    fun picksThePhaseThatHoldsNow() {
        assertEquals("Abfahrt", TripWidgetModel.pick(snap, 0)!!.phase.label)
        assertEquals(10L, TripWidgetModel.pick(snap, 0)!!.minutes)
        assertEquals("Ankunft B", TripWidgetModel.pick(snap, 10 * min)!!.phase.label)
    }

    @Test
    fun rollsOverToTheNextTripAndThenToEmpty() {
        assertEquals("b", TripWidgetModel.pick(snap, 40 * min)!!.trip.key)
        assertNull(TripWidgetModel.pick(snap, 3000 * min))
        assertNull(TripWidgetModel.pick(null, 0))
    }

    @Test
    fun minutesRoundUp() {
        assertEquals(1L, TripWidgetModel.minutesUntil(30_000, 0))
        assertEquals(0L, TripWidgetModel.minutesUntil(0, 5))
        assertEquals(2L, TripWidgetModel.minutesUntil(2 * min, 0))
    }

    @Test
    fun countdownText() {
        assertEquals("jetzt", TripWidgetModel.countdown(0, null, words))
        assertEquals("12 Min", TripWidgetModel.countdown(12, null, words))
        assertEquals("2 Std", TripWidgetModel.countdown(120, null, words))
        assertEquals("1 Std 5 Min", TripWidgetModel.countdown(65, null, words))
        assertEquals("Fr. 12.12.", TripWidgetModel.countdown(2000, "Fr. 12.12.", words))
    }

    @Test
    fun ticksJustAfterTheMinuteChanges() {
        // 9.5 min left → shows 10; next change at 9 min left, i.e. in 30 s.
        val now = 30_000L
        val shown = TripWidgetModel.pick(snap, now)!!
        assertEquals(now + 30_500, TripWidgetModel.nextTick(shown, now))
        // Far away: every 15 min.
        val far = TripWidgetModel.pick(snap, 41 * min)!!
        assertEquals(41 * min + 15 * min, TripWidgetModel.nextTick(far, 41 * min))
        assertNull(TripWidgetModel.nextTick(null, 0))
    }
}
