package io.github.jpickett76.weather

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannels()
    }

    // The server sends severe and extreme alerts to "urgent_alerts" (they pop up over whatever is on screen) and everything else to
    // "alerts". Android lets people turn each one up, down or off in the app's notification settings.
    private fun createAlertChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        getSystemService(NotificationManager::class.java).createNotificationChannels(
            listOf(
                NotificationChannel("urgent_alerts", "Severe weather", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Severe and extreme alerts for your places, such as tornado and severe thunderstorm warnings"
                },
                NotificationChannel("alerts", "Watches and advisories", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Other weather alerts for your places, such as watches and advisories"
                },
            ),
        )
    }
}
