package com.harry.saldo

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/** Handles morning/evening local expense check-in alarms and boot rescheduling. */
class ReminderReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        when (action) {
            Intent.ACTION_BOOT_COMPLETED -> {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                if (prefs.getBoolean(KEY_ENABLED, true)) {
                    val mHour = prefs.getInt(KEY_MORNING_HOUR, DEFAULT_MORNING_HOUR)
                    val mMinute = prefs.getInt(KEY_MORNING_MINUTE, DEFAULT_MORNING_MINUTE)
                    val eHour = prefs.getInt(KEY_EVENING_HOUR, DEFAULT_EVENING_HOUR)
                    val eMinute = prefs.getInt(KEY_EVENING_MINUTE, DEFAULT_EVENING_MINUTE)
                    scheduleDailyReminders(context, mHour, mMinute, eHour, eMinute)
                }
            }
            ACTION_MORNING -> {
                val copy = pickCopy(MORNING_MESSAGES)
                showNotification(context, NOTIFICATION_ID_MORNING, copy.first, copy.second)
            }
            ACTION_EVENING -> {
                val copy = pickCopy(EVENING_MESSAGES)
                showNotification(context, NOTIFICATION_ID_EVENING, copy.first, copy.second)
            }
        }
    }

    companion object {
        const val PREFS_NAME = "saldo_prefs"
        const val KEY_ENABLED = "reminders_enabled"
        const val KEY_MORNING_HOUR = "reminders_morning_hour"
        const val KEY_MORNING_MINUTE = "reminders_morning_minute"
        const val KEY_EVENING_HOUR = "reminders_evening_hour"
        const val KEY_EVENING_MINUTE = "reminders_evening_minute"

        const val DEFAULT_MORNING_HOUR = 9
        const val DEFAULT_MORNING_MINUTE = 0
        const val DEFAULT_EVENING_HOUR = 21
        const val DEFAULT_EVENING_MINUTE = 0

        const val CHANNEL_ID = "saldo_reminders"
        const val ACTION_MORNING = "com.harry.saldo.MORNING_REMINDER"
        const val ACTION_EVENING = "com.harry.saldo.EVENING_REMINDER"

        private const val REQ_MORNING = 4101
        private const val REQ_EVENING = 4102
        private const val NOTIFICATION_ID_MORNING = 5101
        private const val NOTIFICATION_ID_EVENING = 5102

        private val MORNING_MESSAGES = listOf(
            "Morning coffee check-in" to
                "Starting fresh today? Log your morning spend in 5 seconds before the day gets busy.",
            "Good morning from Saldo" to
                "Before the rush starts, peek at today's pace so small spends stay effortless.",
            "Fresh slate for today" to
                "Grabbing coffee, chai, or fuel? Drop it in quick while it's still fresh in mind.",
            "Quick morning pulse" to
                "Yesterday is tucked away—today's ledger is open whenever you make your first move.",
            "Ease into the day" to
                "A 10-second log in the morning saves 10 minutes of guessing tonight.",
            "New day, clean numbers" to
                "Keep tabs on what leaves your wallet today—one tap from your balance card.",
            "Morning check-in" to
                "Glance at your budget headroom, then set a calm pace for today."
        )

        private val EVENING_MESSAGES = listOf(
            "How did today go?" to
                "Take 15 seconds before bed to log dinner, rides, or any shared split from today.",
            "Evening wrap-up" to
                "Did a friend cover lunch or split a bill today? Note it now while it's fresh.",
            "Quick end-of-day check" to
                "A quick evening entry keeps your monthly budget honest and tomorrow stress-free.",
            "Closing out today's ledger" to
                "Everything accounted for? Tap once to log any cash or card spend from today.",
            "Before you call it a night" to
                "Tiny snacks and quick rides add up fast—lock in today's spends in seconds.",
            "Winding down?" to
                "Give today's total a quick glance so tomorrow morning starts crystal clear.",
            "Day's almost done" to
                "Missed anything since afternoon? Drop it in now and sleep on clean numbers."
        )

        fun scheduleDailyReminders(
            context: Context,
            morningHour: Int = DEFAULT_MORNING_HOUR,
            morningMinute: Int = DEFAULT_MORNING_MINUTE,
            eveningHour: Int = DEFAULT_EVENING_HOUR,
            eveningMinute: Int = DEFAULT_EVENING_MINUTE
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putBoolean(KEY_ENABLED, true)
                .putInt(KEY_MORNING_HOUR, morningHour)
                .putInt(KEY_MORNING_MINUTE, morningMinute)
                .putInt(KEY_EVENING_HOUR, eveningHour)
                .putInt(KEY_EVENING_MINUTE, eveningMinute)
                .apply()

            scheduleWindow(context, ACTION_MORNING, REQ_MORNING, morningHour, morningMinute)
            scheduleWindow(context, ACTION_EVENING, REQ_EVENING, eveningHour, eveningMinute)
        }

        fun cancelDailyReminders(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_ENABLED, false).apply()

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            alarmManager.cancel(buildAlarmIntent(context, ACTION_MORNING, REQ_MORNING))
            alarmManager.cancel(buildAlarmIntent(context, ACTION_EVENING, REQ_EVENING))
        }

        fun showSampleReminder(context: Context, isEvening: Boolean) {
            val copy = if (isEvening) pickCopy(EVENING_MESSAGES) else pickCopy(MORNING_MESSAGES)
            val id = if (isEvening) NOTIFICATION_ID_EVENING else NOTIFICATION_ID_MORNING
            showNotification(context, id, copy.first, copy.second)
        }

        private fun scheduleWindow(
            context: Context,
            action: String,
            requestCode: Int,
            hour: Int,
            minute: Int
        ) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val calendar = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                if (timeInMillis <= System.currentTimeMillis()) {
                    add(Calendar.DAY_OF_YEAR, 1)
                }
            }
            alarmManager.setInexactRepeating(
                AlarmManager.RTC_WAKEUP,
                calendar.timeInMillis,
                AlarmManager.INTERVAL_DAY,
                buildAlarmIntent(context, action, requestCode)
            )
        }

        private fun buildAlarmIntent(context: Context, action: String, requestCode: Int): PendingIntent {
            val intent = Intent(context, ReminderReceiver::class.java).apply {
                this.action = action
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            return PendingIntent.getBroadcast(context, requestCode, intent, flags)
        }

        private fun pickCopy(pool: List<Pair<String, String>>): Pair<String, String> {
            val day = Calendar.getInstance().get(Calendar.DAY_OF_YEAR)
            return pool[day % pool.size]
        }

        private fun showNotification(context: Context, id: Int, title: String, body: String) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Daily Expense Check-ins",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "Warm morning and evening nudges to log daily expenses and splits."
                }
                manager.createNotificationChannel(channel)
            }

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val tapIntent = PendingIntent.getActivity(
                context,
                id,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val smallIcon = context.applicationInfo.icon.takeIf { it != 0 }
                ?: android.R.drawable.ic_dialog_info

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            val notification = builder
                .setSmallIcon(smallIcon)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setContentIntent(tapIntent)
                .setAutoCancel(true)
                .build()

            manager.notify(id, notification)
        }
    }
}
