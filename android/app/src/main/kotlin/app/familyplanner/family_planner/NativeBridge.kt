package app.familyplanner.family_planner

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.provider.CalendarContract
import android.provider.Telephony
import java.util.TimeZone

/** Phone calendar and SMS access, called from Dart over a MethodChannel. */
object NativeBridge {

    fun timezone(): String = TimeZone.getDefault().id

    fun listCalendars(ctx: Context): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val proj = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
            CalendarContract.Calendars.VISIBLE,
        )
        ctx.contentResolver.query(CalendarContract.Calendars.CONTENT_URI, proj, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val access = c.getInt(3)
                out.add(
                    mapOf(
                        "id" to c.getLong(0).toString(),
                        "name" to (c.getString(1) ?: "Calendar"),
                        "account" to (c.getString(2) ?: ""),
                        "readOnly" to (access < CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR),
                    )
                )
            }
        }
        return out
    }

    /** Expanded instances, so repeating events show on every day they occur. */
    fun events(ctx: Context, calendarIds: List<String>, from: Long, to: Long): List<Map<String, Any?>> {
        if (calendarIds.isEmpty()) return emptyList()
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, from)
            ContentUris.appendId(it, to)
        }.build()
        val proj = arrayOf(
            CalendarContract.Instances.EVENT_ID,
            CalendarContract.Instances.CALENDAR_ID,
            CalendarContract.Instances.TITLE,
            CalendarContract.Instances.EVENT_LOCATION,
            CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END,
            CalendarContract.Instances.ALL_DAY,
            CalendarContract.Instances.DESCRIPTION,
            CalendarContract.Instances.STATUS,
        )
        val sel = "${CalendarContract.Instances.CALENDAR_ID} IN (${calendarIds.joinToString(",") { "?" }})"
        val out = mutableListOf<Map<String, Any?>>()
        ctx.contentResolver.query(uri, proj, sel, calendarIds.toTypedArray(), null)?.use { c ->
            while (c.moveToNext()) {
                if (!c.isNull(8) && c.getInt(8) == CalendarContract.Instances.STATUS_CANCELED) continue
                out.add(
                    mapOf(
                        "eventId" to c.getLong(0).toString(),
                        "calendarId" to c.getLong(1).toString(),
                        "title" to c.getString(2),
                        "location" to c.getString(3),
                        "begin" to c.getLong(4),
                        "end" to c.getLong(5),
                        "allDay" to (c.getInt(6) == 1),
                        "description" to c.getString(7),
                    )
                )
            }
        }
        return out
    }

    fun insertEvent(
        ctx: Context, calendarId: String, title: String, description: String?,
        location: String?, begin: Long, end: Long, allDay: Boolean,
    ): String? {
        val values = ContentValues().apply {
            put(CalendarContract.Events.CALENDAR_ID, calendarId.toLong())
            put(CalendarContract.Events.TITLE, title)
            put(CalendarContract.Events.DESCRIPTION, description)
            put(CalendarContract.Events.EVENT_LOCATION, location)
            put(CalendarContract.Events.DTSTART, begin)
            put(CalendarContract.Events.DTEND, end)
            put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
            put(CalendarContract.Events.EVENT_TIMEZONE, if (allDay) "UTC" else TimeZone.getDefault().id)
        }
        val uri = ctx.contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
        return uri?.lastPathSegment
    }

    fun smsInbox(ctx: Context, since: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val proj = arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE)
        ctx.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI, proj, "${Telephony.Sms.DATE} > ?",
            arrayOf(since.toString()), "${Telephony.Sms.DATE} DESC"
        )?.use { c ->
            while (c.moveToNext() && out.size < 5000) {
                out.add(mapOf("address" to c.getString(0), "body" to c.getString(1), "date" to c.getLong(2)))
            }
        }
        return out
    }
}
