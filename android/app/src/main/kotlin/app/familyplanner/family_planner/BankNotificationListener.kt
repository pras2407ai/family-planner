package app.familyplanner.family_planner

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/**
 * Keeps only notifications that look like a payment (an amount with a
 * currency plus a spending word). Chats and everything else are ignored and
 * never stored. The app reads and clears the queue when it opens.
 */
class BankNotificationListener : NotificationListenerService() {

    companion object {
        private const val PREFS = "fp_notification_queue"
        private const val KEY = "queue"
        private const val MAX = 500

        private val skipPackages = setOf(
            "com.whatsapp", "com.whatsapp.w4b", "org.telegram.messenger", "com.facebook.orca",
            "com.instagram.android", "com.google.android.gm", "com.microsoft.office.outlook",
            "com.google.android.apps.messaging", "com.samsung.android.messaging",
            "com.android.mms", "app.familyplanner.family_planner"
        )
        private val money = Regex(
            "(rs\\.?|inr|₹|eur|€|usd|\\$|gbp|£)\\s?\\d|\\d\\s?(rs\\.?|inr|₹|eur|€|usd|gbp|£)",
            RegexOption.IGNORE_CASE
        )
        private val spend = Regex(
            "debited|spent|paid|payment|purchase|withdrawn|sent|charged|transaction|txn|" +
                "betaald|betaling|afgeschreven|afschrijving|pinbetaling",
            RegexOption.IGNORE_CASE
        )

        @Synchronized
        fun drain(context: Context): List<String> {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val arr = JSONArray(prefs.getString(KEY, "[]"))
            val out = (0 until arr.length()).map { arr.getString(it) }
            prefs.edit().putString(KEY, "[]").apply()
            return out
        }

        @Synchronized
        fun push(context: Context, item: JSONObject) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val arr = JSONArray(prefs.getString(KEY, "[]"))
            arr.put(item.toString())
            val trimmed = JSONArray()
            val start = if (arr.length() > MAX) arr.length() - MAX else 0
            for (i in start until arr.length()) trimmed.put(arr.getString(i))
            prefs.edit().putString(KEY, trimmed.toString()).apply()
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            if (sbn.packageName in skipPackages) return
            val extras = sbn.notification.extras
            val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
            val all = "$title $text"
            if (!money.containsMatchIn(all) || !spend.containsMatchIn(all)) return
            push(applicationContext, JSONObject().apply {
                put("app", sbn.packageName)
                put("title", title)
                put("text", text)
                put("time", sbn.postTime)
            })
        } catch (_: Exception) {
        }
    }
}
