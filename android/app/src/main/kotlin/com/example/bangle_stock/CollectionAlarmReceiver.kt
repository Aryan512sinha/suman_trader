package com.example.bangle_stock

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import java.time.Instant
import java.time.ZoneOffset
import org.json.JSONArray
import org.json.JSONObject

class CollectionAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            schedule(context, stored(context))
            return
        }
        val key = intent.data?.lastPathSegment ?: return
        val alerts = stored(context)
        val alert = (0 until alerts.length()).asSequence().map(alerts::getJSONObject)
            .firstOrNull { it.getString("key") == key } ?: return
        if (alert.getLong("at") > System.currentTimeMillis()) return
        val body = alert.getString("body")
        if (alert.has("anchor")) {
            val offset = ZoneOffset.ofHoursMinutes(5, 30)
            val anchor = Instant.ofEpochMilli(alert.getLong("anchor")).atOffset(offset)
            var index = alert.getLong("index")
            var next: Long
            do {
                index++
                val date = when (alert.getString("frequency")) {
                    "monthly" -> anchor.plusMonths(index)
                    "yearly" -> anchor.plusYears(index)
                    else -> anchor.plusWeeks(index)
                }
                next = date.toInstant().toEpochMilli()
            } while (next <= System.currentTimeMillis())
            alert.put("at", next).put("index", index)
                .put("body", alert.optString("repeatBody", body))
            preferences(context).edit().putString("alerts", alerts.toString()).apply()
            scheduleAlarm(context, alert)
        }
        val notifications = context.getSystemService(NotificationManager::class.java)
        if (!notifications.areNotificationsEnabled()) return
        notifications.createNotificationChannel(
            NotificationChannel("wholesaler_reminders", "Wholesaler reminders", NotificationManager.IMPORTANCE_HIGH)
                .apply { enableVibration(true) }
        )
        val open = Intent(context, MainActivity::class.java)
            .setData(Uri.Builder().scheme("suman-traders").authority("wholesaler").appendPath(key).build())
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("wholesaler", alert.getInt("wholesaler"))
        val tap = PendingIntent.getActivity(context, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        notifications.notify(key, 1, Notification.Builder(context, "wholesaler_reminders")
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(alert.getString("title"))
            .setContentText(body)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build())
    }

    companion object {
        private fun preferences(context: Context) =
            context.getSharedPreferences("wholesaler_alarms", Context.MODE_PRIVATE)

        private fun stored(context: Context) =
            JSONArray(preferences(context).getString("alerts", "[]"))

        private fun alarmIntent(context: Context, key: String): PendingIntent {
            val intent = Intent(context, CollectionAlarmReceiver::class.java)
                .setData(Uri.Builder().scheme("suman-traders").authority("reminder").appendPath(key).build())
            return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        }

        fun replace(context: Context, items: List<*>) {
            val old = stored(context)
            val alerts = JSONArray()
            for (item in items) alerts.put(JSONObject(item as Map<*, *>))
            val alarms = context.getSystemService(AlarmManager::class.java)
            val notifications = context.getSystemService(NotificationManager::class.java)
            val keys = (0 until alerts.length()).map { alerts.getJSONObject(it).getString("key") }.toSet()
            for (i in 0 until old.length()) {
                val key = old.getJSONObject(i).getString("key")
                alarms.cancel(alarmIntent(context, key))
                if (key !in keys) notifications.cancel(key, 1)
            }
            preferences(context).edit().putString("alerts", alerts.toString()).apply()
            schedule(context, alerts)
        }

        private fun schedule(context: Context, alerts: JSONArray) {
            for (i in 0 until alerts.length()) {
                val alert = alerts.getJSONObject(i)
                val at = alert.getLong("at")
                if (at > System.currentTimeMillis()) {
                    scheduleAlarm(context, alert)
                }
            }
        }

        private fun scheduleAlarm(context: Context, alert: JSONObject) {
            context.getSystemService(AlarmManager::class.java)
                .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, alert.getLong("at"),
                    alarmIntent(context, alert.getString("key")))
        }
    }
}
