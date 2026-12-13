package com.inotro.erp

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.text.Html
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Checks `notices.master` for notices active today and raises a heads-up
 * (popup + sound) notification for any not seen before.
 *
 * Runs as plain native Kotlin, not Dart — WorkManager's background isolate
 * (via the `workmanager` Flutter plugin) never registers the app's other
 * plugins, so calls like SharedPreferences or flutter_local_notifications
 * silently fail there. This worker talks to Odoo directly over HTTP and
 * shows the notification with only AndroidX/core APIs, sidestepping that
 * gap entirely. It's used both for the 15-minute periodic tick and for the
 * immediate "check now" triggered from Dart on app open, so both paths
 * share one seen-notice record and never double-notify.
 */
class NoticeCheckWorker(
    appContext: Context,
    params: WorkerParameters,
) : Worker(appContext, params) {

    companion object {
        const val WORK_NAME = "notice_check_worker"
        const val IMMEDIATE_WORK_NAME = "notice_check_immediate"
        const val PREFS_NAME = "notice_worker_prefs"
        const val KEY_SESSION_ID = "session_id"
        const val KEY_SEEN_IDS = "seen_notice_ids"
        const val CHANNEL_ID = "notices_channel"
        const val CHANNEL_NAME = "Notices"
        private const val BASE_URL = "https://erp.rvgef.org"
        private const val MAX_SEEN_IDS = 300
    }

    override fun doWork(): Result {
        try {
            val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val sessionId = prefs.getString(KEY_SESSION_ID, null) ?: return Result.success()

            val notices = fetchActiveNotices(sessionId) ?: return Result.success()
            if (notices.length() == 0) return Result.success()

            val seenIds =
                (prefs.getStringSet(KEY_SEEN_IDS, emptySet()) ?: emptySet()).toMutableSet()
            var shownAny = false

            for (i in 0 until notices.length()) {
                val notice = notices.getJSONObject(i)
                val idStr = notice.getInt("id").toString()
                if (seenIds.contains(idStr)) continue

                showNotification(notice)
                seenIds.add(idStr)
                shownAny = true
            }

            if (shownAny) {
                val trimmed =
                    if (seenIds.size > MAX_SEEN_IDS) {
                        seenIds.toList().takeLast(MAX_SEEN_IDS).toSet()
                    } else {
                        seenIds
                    }
                prefs.edit().putStringSet(KEY_SEEN_IDS, trimmed).apply()
            }

            return Result.success()
        } catch (e: Exception) {
            // Headless background task — nothing to report to; just retry on
            // the next periodic tick.
            return Result.success()
        }
    }

    /** Active notices: already started, and either open-ended or not yet past their end date. */
    private fun fetchActiveNotices(sessionId: String): JSONArray? {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

        val domain =
            JSONArray()
                .put(JSONArray().put("event_date").put("<=").put(today))
                .put("|")
                .put(JSONArray().put("end_date").put("=").put(false))
                .put(JSONArray().put("end_date").put(">=").put(today))

        val kwargs =
            JSONObject()
                .put("domain", domain)
                .put(
                    "fields",
                    JSONArray().put("id").put("name").put("event_date").put("x_description"),
                )
                .put("order", "id desc")
                .put("limit", 20)

        val params =
            JSONObject()
                .put("model", "notices.master")
                .put("method", "search_read")
                .put("args", JSONArray())
                .put("kwargs", kwargs)

        val body =
            JSONObject()
                .put("jsonrpc", "2.0")
                .put("method", "call")
                .put("params", params)
                .put("id", System.currentTimeMillis().toString())

        val connection = URL("$BASE_URL/web/dataset/call_kw").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.connectTimeout = 15000
            connection.readTimeout = 15000
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Cookie", "session_id=$sessionId")
            connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }

            val stream =
                if (connection.responseCode in 200..299) connection.inputStream else connection.errorStream
            val responseText = stream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val responseJson = JSONObject(responseText)

            if (responseJson.has("error")) return null
            return responseJson.optJSONArray("result")
        } finally {
            connection.disconnect()
        }
    }

    private fun showNotification(notice: JSONObject) {
        val id = notice.getInt("id")
        val title = notice.optString("name", "New Notice")
        val rawDescription = notice.opt("x_description")
        val body =
            if (rawDescription is String && rawDescription.isNotBlank()) {
                Html.fromHtml(rawDescription, Html.FROM_HTML_MODE_LEGACY).toString().trim()
            } else {
                "Tap to view details"
            }

        val manager =
            applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel =
                NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_HIGH)
                    .apply { description = "Alerts for new notices posted for you" }
            manager.createNotificationChannel(channel)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ActivityCompat.checkSelfPermission(
                applicationContext,
                android.Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val notification =
            NotificationCompat.Builder(applicationContext, CHANNEL_ID)
                .setSmallIcon(applicationContext.applicationInfo.icon)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .build()

        NotificationManagerCompat.from(applicationContext).notify(id, notification)
    }
}
