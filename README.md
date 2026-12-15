# Family Planner

An Android app (installed as an APK) that keeps a family's calendars, plans,
grocery list and spending in one place.

## What it does

| Need | How the app handles it |
| --- | --- |
| Calendar integration | Reads the calendars on your phone (Google, Outlook, Samsung…) and shares the next 90 days with your family. Accepted appointments can be written back to a phone calendar. |
| See each other's commitments | Create a family and invite members by email or a 6-letter join code. Everyone in a family sees everyone's calendar automatically. |
| Appointments, reminders, to-dos with invites | Invite one or more family members. They can **accept**, **decline** or **propose a new time**; the owner can take a proposed time with one tap. Items can be marked private. |
| Shared grocery list | Live list for the whole family, grouped by aisle. Type "2 milk, eggs, bread" to add several at once. |
| Past due | Any open item whose time has passed shows **Past due** at the top of Today until someone completes or closes it. A phone notification nudges the next morning. |
| Expenses from messages | Reads bank/card/UPI SMS and notifications from banking apps on the phone, keeps only debits (OTPs, credits, refunds, failed payments and reminders are skipped) and categorises them. Parsing happens on the phone. |
| Month-end dashboard | Total vs last month, category pie chart, spend by person, top places, recurring charges, planner stats (past due, done, upcoming, groceries) and plain-language recommendations. |

## Stack

- Flutter (Android only), Material 3
- Supabase: email sign-in, Postgres with row level security, realtime
- Schema: `supabase/migrations/001_init.sql`

## Building

GitHub Actions builds a signed APK on every push to `main`
(`.github/workflows/build-apk.yml`). It needs:

- Optional repository variables `SUPABASE_URL` and `SUPABASE_ANON_KEY` (defaults point at the
  Family Planner Supabase project; the publishable key is safe to ship in an app)
- Secrets `ANDROID_KEYSTORE_B64` and `ANDROID_KEYSTORE_PASSWORD` (keep the same key so
  updates install over the old app)

Locally:

```sh
flutter pub get
flutter test
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<publishable key>
```

## Installing on a phone

1. Download the APK on the phone and open it. Android asks to allow installs from that
   app (Chrome, Files, …) once.
2. Sign up with email and password, then confirm from the email.
3. Family tab: create a family, then invite your spouse by email or send the join code.
4. Family tab: turn on **Share my phone calendar**.
5. Expenses tab → settings: turn on **Bank and card SMS** and/or **Banking app notifications**.

## Privacy notes

- Message text never leaves the phone unless it is a detected payment; then only that
  one payment message is stored with the expense so you can check it.
- Personal chat apps (WhatsApp, Telegram, Messenger, mail, SMS apps) are never read by the
  notification listener.
- Expenses are shared with the family by default; calendar events are visible to family
  members only.
