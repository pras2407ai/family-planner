import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';
import 'services/reminders.dart';
import 'services/repo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Config.isConfigured) {
    await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseKey);
  }
  if (!kIsWeb) unawaited(Reminders.init().catchError((_) {}));
  runApp(const FamilyPlannerApp());
}

class FamilyPlannerApp extends StatelessWidget {
  const FamilyPlannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3F6CDF), brightness: b),
          useMaterial3: true,
          cardTheme: const CardThemeData(elevation: 0.5),
        );
    return MaterialApp(
      title: 'Family Planner',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: Config.isConfigured ? const AuthGate() : const _NotConfigured(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final StreamSubscription<AuthState> _sub;

  @override
  void initState() {
    super.initState();
    _sub = db.auth.onAuthStateChange.listen((s) {
      if (s.session != null) {
        app.refresh();
      } else {
        app.clear();
      }
      if (mounted) setState(() {});
    });
    if (db.auth.currentSession != null) app.refresh();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      db.auth.currentSession == null ? const AuthScreen() : const HomeShell();
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This build has no server settings.\nRebuild with SUPABASE_URL and '
              'SUPABASE_ANON_KEY set (see README).',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
}
