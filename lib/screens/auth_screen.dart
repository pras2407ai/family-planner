import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/repo.dart';
import '../widgets.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _signUp = false;
  bool _busy = false;

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pw = _password.text;
    if (email.isEmpty || pw.length < 6) {
      toast(
        context,
        'Enter your email and a password of at least 6 characters.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      if (_signUp) {
        final r = await db.auth.signUp(
          email: email,
          password: pw,
          data: {'display_name': _name.text.trim()},
        );
        if (r.session == null && mounted) {
          await showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Check your email'),
              content: Text(
                'We sent a confirmation link to $email. Open it, then come back '
                'and sign in. (If the link opens an error page, that is fine: your '
                'account is still confirmed.)',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
          setState(() => _signUp = false);
        }
      } else {
        await db.auth.signInWithPassword(email: email, password: pw);
      }
    } on AuthException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 48),
            Icon(
              Icons.family_restroom,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'Family Planner',
              style: t.headlineMedium,
              textAlign: TextAlign.center,
            ),
            Text(
              'One calendar, list and budget for the whole family',
              style: t.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            if (_signUp)
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Your name',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.words,
              ),
            if (_signUp) const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _busy
                      ? 'Please wait…'
                      : (_signUp ? 'Create account' : 'Sign in'),
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _signUp = !_signUp),
              child: Text(
                _signUp
                    ? 'I already have an account'
                    : 'New here? Create an account',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
