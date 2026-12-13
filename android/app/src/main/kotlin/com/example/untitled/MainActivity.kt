package com.inotro.erp

import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private val channelName = "com.inotro.erp/notice_worker"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                android.Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                1001,
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        schedulePeriodicNoticeCheck()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler {
            call,
            result ->
            val prefs =
                applicationContext.getSharedPreferences(
                    NoticeCheckWorker.PREFS_NAME,
                    MODE_PRIVATE,
                )
            when (call.method) {
                "saveSession" -> {
                    val sessionId = call.argument<String>("sessionId")
                    prefs.edit().putString(NoticeCheckWorker.KEY_SESSION_ID, sessionId).apply()
                    result.success(null)
                }
                "clearSession" -> {
                    prefs.edit().remove(NoticeCheckWorker.KEY_SESSION_ID).apply()
                    result.success(null)
                }
                "checkNow" -> {
                    val request = OneTimeWorkRequestBuilder<NoticeCheckWorker>().build()
                    WorkManager.getInstance(applicationContext).enqueueUniqueWork(
                        NoticeCheckWorker.IMMEDIATE_WORK_NAME,
                        ExistingWorkPolicy.REPLACE,
                        request,
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun schedulePeriodicNoticeCheck() {
        val request =
            PeriodicWorkRequestBuilder<NoticeCheckWorker>(15, TimeUnit.MINUTES)
                .setConstraints(
                    Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
                )
                .build()

        WorkManager.getInstance(applicationContext).enqueueUniquePeriodicWork(
            NoticeCheckWorker.WORK_NAME,
            ExistingPeriodicWorkPolicy.KEEP,
            request,
        )
    }
}
