import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';

import '../models.dart';
import '../services/calendar_sync.dart';
import '../services/native.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'links_screen.dart';

String _encodeQuery(Map<String, String> p) =>
    p.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');

String inviteMessage(Family fam) =>
    'Join our family "${fam.name}" in Family Planner so we can share calendars, '
    'to-dos, the grocery list and expenses.\n\n'
    'Android: download and open the app from ${Config.androidDownloadUrl} '
    '(tap the .apk file).\n'
    'iPhone: open ${Config.webAppUrl} in Safari, then Share > Add to Home Screen.\n\n'
    'Sign up with this email address, then go to the Family tab. Accept the invite there, '
    'or tap Join with code and enter ${fam.inviteCode}.';

class FamilyScreen extends StatefulWidget {
  const FamilyScreen({super.key});
  @override
  State<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends State<FamilyScreen> {
  List<FamilyInvite> _sent = [];
  bool _calEnabled = false;
  Set<String> _calIds = {};
  String? _writeCal;
  List<PhoneCalendar> _cals = [];

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    final sent = await Repo.sentInvites().catchError((_) => <FamilyInvite>[]);
    final enabled = !kIsWeb && await CalendarSync.isEnabled();
    final ids = await CalendarSync.selectedIds();
    final w = await CalendarSync.writeCalendarId();
    final cals = enabled ? await CalendarSync.calendars() : <PhoneCalendar>[];
    if (mounted) {
      setState(() {
        _sent = sent;
        _calEnabled = enabled;
        _calIds = ids;
        _writeCal = w;
        _cals = cals;
      });
    }
  }

  Future<String?> _ask(
    String title,
    String label, {
    String initial = '',
    TextInputType? type,
  }) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: type,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, c.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _do(Future<void> Function() f, [String? ok]) async {
    try {
      await f();
      if (mounted && ok != null) toast(context, ok);
      await _loadLocal();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _toggleCalendarSharing(bool v) async {
    if (v) {
      final cals = await CalendarSync.calendars();
      if (cals.isEmpty) {
        if (mounted)
          toast(
            context,
            'Calendar permission is needed to share your calendar.',
          );
        return;
      }
      final ids = _calIds.isEmpty ? cals.map((c) => c.id).toSet() : _calIds;
      await CalendarSync.setSelection(ids, true);
      final n = await CalendarSync.sync();
      if (mounted) toast(context, 'Shared $n events with your family.');
    } else {
      await CalendarSync.setSelection(_calIds, false);
    }
    await _loadLocal();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final fam = app.family;
        return Scaffold(
          appBar: AppBar(title: const Text('Family & settings')),
          body: RefreshIndicator(
            onRefresh: () async {
              await app.refresh();
              await _loadLocal();
            },
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                ListTile(
                  leading: app.uid == null
                      ? null
                      : PersonAvatar(app.uid!, radius: 20),
                  title: Text(app.me?.displayName ?? ''),
                  subtitle: Text(app.me?.email ?? ''),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () async {
                    final n = await _ask(
                      'Your name',
                      'Name',
                      initial: app.me?.displayName ?? '',
                    );
                    if (n != null && n.isNotEmpty)
                      await _do(() => Repo.updateName(n));
                  },
                ),
                if (app.myInvites.isNotEmpty) ...[
                  const SectionHeader('Invitations for you'),
                  ...app.myInvites.map(
                    (i) => Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        title: Text('Join "${i.familyName ?? 'a family'}"'),
                        subtitle: const Text(
                          'You will see each other\'s calendars, lists and shared expenses.',
                        ),
                        trailing: Wrap(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () =>
                                  _do(() => Repo.respondInvite(i.id, false)),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.check,
                                color: Colors.green,
                              ),
                              onPressed: () => _do(
                                () => Repo.respondInvite(i.id, true),
                                'Welcome to the family',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SectionHeader('Family'),
                if (fam == null) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'Create a family and invite your spouse and others, or join with a '
                      'code someone sent you. Everyone in a family sees each other\'s calendars, '
                      'the grocery list and shared expenses.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              final n = await _ask(
                                'Name your family',
                                'e.g. The Sharmas',
                              );
                              if (n != null && n.isNotEmpty)
                                await _do(() => Repo.createFamily(n));
                            },
                            child: const Text('Create family'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final c = await _ask(
                                'Join a family',
                                '6-letter code',
                              );
                              if (c != null && c.isNotEmpty)
                                await _do(() => Repo.joinByCode(c), 'Joined');
                            },
                            child: const Text('Join with code'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  ListTile(
                    title: Text(
                      fam.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    subtitle: Text('Join code: ${fam.inviteCode}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.copy),
                      tooltip: 'Copy join message',
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: inviteMessage(fam)),
                        );
                        toast(
                          context,
                          'Copied. Paste it in WhatsApp or a text.',
                        );
                      },
                    ),
                  ),
                  ...app.members.values.map(
                    (p) => ListTile(
                      leading: PersonAvatar(p.id),
                      title: Text(
                        p.id == app.uid
                            ? '${p.displayName} (you)'
                            : p.displayName,
                      ),
                      subtitle: Text(p.email),
                    ),
                  ),
                  ..._sent.map(
                    (i) => ListTile(
                      leading: const Icon(Icons.mail_outline),
                      title: Text(i.email),
                      subtitle: const Text('Invited, not joined yet'),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => _do(() => Repo.cancelInvite(i.id)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.person_add_alt),
                      label: const Text('Invite by email'),
                      onPressed: () async {
                        final e = await _ask(
                          'Invite a family member',
                          'Their email (the one they sign up with)',
                          type: TextInputType.emailAddress,
                        );
                        if (e != null && e.contains('@')) {
                          await _do(() => Repo.inviteByEmail(e));
                          // The app has no mail server: hand the invite to the
                          // person's own email app, ready to send.
                          final mail = Uri(
                            scheme: 'mailto',
                            path: e.trim(),
                            query: _encodeQuery({
                              'subject': 'Join our family planner',
                              'body': inviteMessage(fam),
                            }),
                          );
                          final opened = await launchUrl(mail);
                          if (!opened && context.mounted) {
                            Clipboard.setData(
                              ClipboardData(text: inviteMessage(fam)),
                            );
                            toast(
                              context,
                              'No email app found. The invite message is copied; paste it in a chat.',
                            );
                          }
                        }
                      },
                    ),
                  ),
                ],
                const SectionHeader('Calendar'),
                ListTile(
                  leading: const Icon(Icons.link),
                  title: const Text('Calendar links'),
                  subtitle: const Text(
                    'See the family calendar in your phone\'s Calendar app, '
                    'or share a calendar by link',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CalendarLinksScreen(),
                    ),
                  ),
                ),
                if (!kIsWeb)
                  SwitchListTile(
                    title: const Text(
                      'Share my phone calendar with the family',
                    ),
                    subtitle: const Text(
                      'Google, Outlook and other calendars on this phone. '
                      'Synced each time you open the app.',
                    ),
                    value: _calEnabled,
                    onChanged: (v) => _toggleCalendarSharing(v),
                  ),
                if (_calEnabled && !kIsWeb)
                  ..._cals.map(
                    (c) => CheckboxListTile(
                      dense: true,
                      title: Text(c.name),
                      subtitle: Text(c.account),
                      value: _calIds.contains(c.id),
                      onChanged: (v) async {
                        final ids = {..._calIds};
                        v == true ? ids.add(c.id) : ids.remove(c.id);
                        await CalendarSync.setSelection(ids, true);
                        await CalendarSync.sync();
                        await _loadLocal();
                      },
                    ),
                  ),
                if (_calEnabled && !kIsWeb)
                  ListTile(
                    title: const Text('Add accepted appointments to'),
                    trailing: DropdownButton<String?>(
                      value: _cals.any((c) => c.id == _writeCal)
                          ? _writeCal
                          : null,
                      hint: const Text('Don\'t add'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Don\'t add'),
                        ),
                        ..._cals
                            .where((c) => !c.readOnly)
                            .map(
                              (c) => DropdownMenuItem<String?>(
                                value: c.id,
                                child: Text(c.name),
                              ),
                            ),
                      ],
                      onChanged: (v) async {
                        await CalendarSync.setWriteCalendarId(v);
                        await _loadLocal();
                      },
                    ),
                  ),
                const SectionHeader('Account'),
                if (fam != null)
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('Leave family'),
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                          title: const Text('Leave this family?'),
                          content: const Text(
                            'You will stop seeing their calendars and lists.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(d, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: const Text('Leave'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) await _do(Repo.leaveFamily);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.power_settings_new),
                  title: const Text('Sign out'),
                  onTap: () => db.auth.signOut(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
