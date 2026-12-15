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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "family_planner/native")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "timezone" -> result.success(NativeBridge.timezone())
                        "listCalendars" -> result.success(NativeBridge.listCalendars(this))
                        "events" -> result.success(
                            NativeBridge.events(
                                this,
                                call.argument<List<String>>("calendarIds") ?: emptyList(),
                                (call.argument<Number>("from") ?: 0).toLong(),
                                (call.argument<Number>("to") ?: 0).toLong(),
                            )
                        )
                        "insertEvent" -> result.success(
                            NativeBridge.insertEvent(
                                this,
                                call.argument<String>("calendarId")!!,
                                call.argument<String>("title") ?: "",
                                call.argument<String>("description"),
                                call.argument<String>("location"),
                                (call.argument<Number>("begin") ?: 0).toLong(),
                                (call.argument<Number>("end") ?: 0).toLong(),
                                call.argument<Boolean>("allDay") ?: false,
                            )
                        )
                        "smsInbox" -> result.success(
                            NativeBridge.smsInbox(this, (call.argument<Number>("since") ?: 0).toLong())
                        )
                        else -> result.notImplemented()
                    }
                } catch (e: SecurityException) {
                    result.error("permission", e.message, null)
                } catch (e: Exception) {
                    result.error("failed", e.message, null)
                }
            }
    }
}
