package uk.co.londoni.clean.londoni_clean_apps

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentResolver
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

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
}
