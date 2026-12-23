package dev.chuk.betterbahn.liveupdate

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** The Live Update moves on by itself while Dart is frozen (#138). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class LiveUpdateScheduleTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()
    private val now = 1_700_000_000_000L
    private val minute = 60_000L

    private fun step(from: Long, title: String) =
        """{"from":$from,"title":"$title","text":"t","chipText":null,"tripKey":"k",
            "segments":[{"minutes":5,"color":4279994196}],"points":[5],"progress":1}"""

    private val steps = "[${step(now + 4 * minute, "ride")},${step(now + 9 * minute, "change")}]"
    private val end = now + 20 * minute

    private fun alarm(): Long? = shadowOf(context.getSystemService(AlarmManager::class.java))
        .scheduledAlarms.minByOrNull { it.triggerAtMs }?.triggerAtMs

    private fun shown(): String? = context.getSystemService(NotificationManager::class.java)
        .activeNotifications.firstOrNull { it.id == TripLiveUpdate.NOTIFICATION_ID }
        ?.notification?.extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()

    @Test
    fun `an alarm is set for the next step only`() {
        LiveUpdateSchedule.store(context, steps, end, now)
        assertEquals(now + 4 * minute, alarm())
    }

    @Test
    fun `each alarm shows its step and sets the next one`() {
        LiveUpdateSchedule.store(context, steps, end, now)
        LiveUpdateSchedule.advance(context, now + 4 * minute)
        assertEquals("ride", shown())
        assertEquals(now + 9 * minute, alarm())
        LiveUpdateSchedule.advance(context, now + 9 * minute)
        assertEquals("change", shown())
        assertEquals(end, alarm())
    }

    @Test
    fun `a phone that slept shows the step of now, not the ones it missed`() {
        LiveUpdateSchedule.store(context, steps, end, now)
        LiveUpdateSchedule.advance(context, now + 12 * minute)
        assertEquals("change", shown())
    }

    @Test
    fun `at the end of the trip it goes away`() {
        LiveUpdateSchedule.store(context, steps, end, now)
        LiveUpdateSchedule.advance(context, now + 9 * minute)
        LiveUpdateSchedule.advance(context, end)
        assertNull(shown())
        assertNull(alarm())
    }

    @Test
    fun `a swiped trip stays away, another trip does not`() {
        LiveUpdateSchedule.store(context, steps, end, now)
        LiveUpdateReceiver().onReceive(
            context,
            Intent(TripLiveUpdate.ACTION_DISMISSED).putExtra(LiveUpdatePlugin.EXTRA_TRIP_KEY, "k"),
        )
        assertNull(alarm())
        LiveUpdateSchedule.advance(context, now + 9 * minute)
        assertNull(shown())
        assertTrue(LiveUpdateSchedule.isDismissed(context, "k"))
        assertFalse(LiveUpdateSchedule.isDismissed(context, "other"))
        LiveUpdateSchedule.forgetDismissed(context)
        assertFalse(LiveUpdateSchedule.isDismissed(context, "k"))
    }

    @Test
    fun `the icon is the train, never the chat bubble`() {
        val spec = LiveUpdateArgs.spec(context, mapOf("smallIcon" to "ic_stat_train_alert"))
        assertEquals(R.drawable.ic_stat_train_alert, spec.smallIconRes)
        assertEquals(R.drawable.ic_stat_train, LiveUpdateArgs.spec(context, emptyMap()).smallIconRes)
    }

    @Test
    fun `broken stored steps are no crash`() {
        LiveUpdateSchedule.store(context, "not json", end, now)
        LiveUpdateSchedule.advance(context, now + minute)
        assertNull(shown())
    }
}
