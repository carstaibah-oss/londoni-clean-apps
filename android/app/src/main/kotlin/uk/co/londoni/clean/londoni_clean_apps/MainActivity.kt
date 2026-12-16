package uk.co.londoni.clean.londoni_clean_apps

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentResolver
import android.content.Intent
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // High-importance channel with the app's own chime: shows on top, plays even when locked.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel("lc_jobs") == null) {
                val sound = Uri.parse(ContentResolver.SCHEME_ANDROID_RESOURCE + "://" + packageName + "/raw/lc_chime")
                val ch = NotificationChannel("lc_jobs", "Jobs and updates", NotificationManager.IMPORTANCE_HIGH)
                ch.description = "New jobs, bookings and status updates"
                ch.enableVibration(true)
                ch.vibrationPattern = longArrayOf(0, 300, 150, 300)
                ch.setSound(sound, AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                nm.createNotificationChannel(ch)
            }
        }
    }

    // Firebase shows nothing in the notification bar while the app is open, so the
    // Flutter side asks for the same notification (sound + banner) through this channel.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lc/notify")
        channel!!.setMethodCallHandler { call, result ->
            if (call.method == "show") {
                try {
                    showNotice(call.argument<String>("title") ?: "", call.argument<String>("body") ?: "", call.argument<String>("job") ?: "")
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            } else result.notImplemented()
        }
    }

    private var channel: MethodChannel? = null

    // Tapping our own notification (shown while the app was open) opens its job.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val job = intent.getStringExtra("lc_job")
        if (!job.isNullOrEmpty()) channel?.invokeMethod("open", job)
    }

    private fun showNotice(title: String, body: String, job: String) {
        val nm = getSystemService(NotificationManager::class.java)
        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra("lc_job", job)
        val reqCode = job.toIntOrNull() ?: 0
        val pi = PendingIntent.getActivity(this, reqCode, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b: Notification.Builder
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            b = Notification.Builder(this, "lc_jobs")
        } else {
            @Suppress("DEPRECATION")
            b = Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        }
        b.setSmallIcon(R.drawable.ic_stat_lc)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pi)
        nm.notify((System.currentTimeMillis() % 100000).toInt(), b.build())
    }
}
