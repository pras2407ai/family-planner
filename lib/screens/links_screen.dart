import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/repo.dart';
import '../widgets.dart';

void _copy(BuildContext context, String text, String what) {
  Clipboard.setData(ClipboardData(text: text));
  toast(context, '$what copied');
}

/// Calendar both ways for iPhone (and anyone): subscribe to the family calendar
/// in the phone's Calendar app, and share your own calendar in by link.
class CalendarLinksScreen extends StatefulWidget {
  const CalendarLinksScreen({super.key});
  @override
  State<CalendarLinksScreen> createState() => _CalendarLinksScreenState();
}

class _CalendarLinksScreenState extends State<CalendarLinksScreen> {
  MyLinks? _links;
  List<Map<String, dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await Repo.myLinks();
      final s = await Repo.subscriptions();
      if (mounted) {
        setState(() {
          _links = l;
          _subs = s;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _add() async {
    final name = TextEditingController(text: 'My calendar');
    final url = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Share a calendar by link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: url,
              decoration: const InputDecoration(
                labelText: 'Calendar link (webcal:// or https://…ics)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (ok != true || url.text.trim().isEmpty) return;
    try {
      await Repo.addSubscription(
        name.text.trim().isEmpty ? 'Calendar' : name.text.trim(),
        url.text,
      );
      if (mounted)
        toast(context, 'Added. Your family will see these events shortly.');
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _links;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Calendar links')),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '1. See the family calendar in your phone\'s Calendar app',
                  style: t.titleMedium,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Shows everyone\'s planner items and shared calendars, updated about every '
                  '30 minutes. On iPhone tap Subscribe, then Add. To get alerts, turn off '
                  '"Remove Alerts" for this calendar in Settings > Calendar > Accounts > Subscribed Calendars.',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Icons.event_available),
                      label: const Text('Subscribe'),
                      onPressed: () => launchUrl(Uri.parse(l.feedWebcal)),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy link'),
                      onPressed: () =>
                          _copy(context, l.feedHttps, 'Calendar link'),
                    ),
                  ],
                ),
                const Divider(height: 40),
                Text(
                  '2. Share your calendar with the family',
                  style: t.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  kIsWeb
                      ? 'A web app can\'t read your phone calendar, so share it by link instead:'
                      : 'The Android app already shares this phone\'s calendars (Family tab). '
                            'You can also add a calendar by link:',
                ),
                const SizedBox(height: 6),
                const Text(
                  '• iCloud: Calendar app > Calendars > (i) next to a calendar > turn on '
                  'Public Calendar > Share Link > Copy.\n'
                  '• Google: calendar.google.com on a computer > Settings > your calendar > '
                  '"Secret address in iCal format".\n'
                  '• Outlook: Settings > Calendar > Shared calendars > Publish > ICS link.',
                ),
                const SizedBox(height: 4),
                Text(
                  'Anyone with that link can read that calendar, so only paste it here.',
                  style: t.bodySmall,
                ),
                const SizedBox(height: 8),
                ..._subs.map(
                  (s) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link),
                    title: Text(s['name'] as String),
                    subtitle: Text(
                      s['last_error'] != null
                          ? 'Problem: ${s['last_error']}'
                          : (s['last_synced_at'] == null
                                ? 'Waiting for first sync'
                                : 'Last synced ${fmtDayTime(DateTime.parse(s['last_synced_at'] as String).toLocal())}'),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await Repo.removeSubscription(s['id'] as String);
                        await _load();
                      },
                    ),
                  ),
                ),
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.add_link),
                      label: const Text('Add calendar link'),
                      onPressed: _add,
                    ),
                    const SizedBox(width: 8),
                    if (_subs.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          await Repo.importSubscriptions();
                          await _load();
                        },
                        child: const Text('Sync now'),
                      ),
                  ],
                ),
                const Divider(height: 40),
                TextButton(
                  onPressed: () async {
                    final n = await Repo.resetLinks();
                    setState(() => _links = n);
                    if (context.mounted) {
                      toast(
                        context,
                        'New private links made. Old ones stop working; set them up again.',
                      );
                    }
                  },
                  child: const Text('Reset my private links'),
                ),
              ],
            ),
    );
  }
}

/// Step-by-step iPhone Shortcuts automation that forwards bank texts.
class IphoneShortcutScreen extends StatefulWidget {
  const IphoneShortcutScreen({super.key});
  @override
  State<IphoneShortcutScreen> createState() => _IphoneShortcutScreenState();
}

class _IphoneShortcutScreenState extends State<IphoneShortcutScreen> {
  MyLinks? _links;

  @override
  void initState() {
    super.initState();
    Repo.myLinks()
        .then((l) {
          if (mounted) setState(() => _links = l);
        })
        .catchError((Object e) {
          if (mounted) showError(context, e);
        });
  }

  @override
  Widget build(BuildContext context) {
    final l = _links;
    final t = Theme.of(context).textTheme;
    Widget step(int n, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 12,
            child: Text('$n', style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Track bank texts on iPhone')),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'iPhones don\'t let apps read texts, but the built-in Shortcuts app can '
                  'forward bank texts here automatically. Set it up once (about 5 minutes):',
                ),
                const SizedBox(height: 12),
                Text('Your private link', style: t.titleSmall),
                SelectableText(l.ingestUrl, style: t.bodySmall),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy link'),
                    onPressed: () => _copy(context, l.ingestUrl, 'Link'),
                  ),
                ),
                const SizedBox(height: 12),
                step(
                  1,
                  'Open Shortcuts > Automation > New Automation (or +) > Message.',
                ),
                step(
                  2,
                  'Message Contains: type a word your bank uses, e.g. "debited" or "spent". '
                  'Sender: optionally pick your bank. Choose "Run Immediately", then Next.',
                ),
                step(
                  3,
                  'New Blank Automation > add action "Get Contents of URL". Paste your private '
                  'link as the URL.',
                ),
                step(
                  4,
                  'Tap the arrow on that action: Method = POST, Request Body = JSON. Add a field '
                  'named text, tap its value and choose the Shortcut Input > Message (Content).',
                ),
                step(
                  5,
                  'Done. Make one automation per word if your bank uses several, '
                  '"paid", "betaald", "spent", "debited"…',
                ),
                const SizedBox(height: 12),
                const Text(
                  'Only texts that look like a payment are saved. Anything else is ignored. '
                  'Keep the link private; if it leaks, reset it from Family > Calendar links.',
                ),
              ],
            ),
    );
  }
}
