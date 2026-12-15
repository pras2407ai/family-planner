package app.familyplanner.family_planner

import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "family_planner/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEnabled" -> {
                        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
                        val me = ComponentName(this, BankNotificationListener::class.java).flattenToString()
                        result.success(flat.split(":").any { it == me })
                    }
                    "openSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    "drain" -> result.success(BankNotificationListener.drain(this))
                    else -> result.notImplemented()
                }
            }
    }
}
