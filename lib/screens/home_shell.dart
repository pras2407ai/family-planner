import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/calendar_sync.dart';
import '../services/message_scanner.dart';
import '../services/repo.dart';
import 'calendar_screen.dart';
import 'expenses_screen.dart';
import 'family_screen.dart';
import 'grocery_screen.dart';
import 'today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  DateTime _lastBackground = DateTime(2000);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backgroundWork();
    SharedPreferences.getInstance().then((p) {
      final t = p.getInt('tab') ?? 0;
      if (mounted && t != _tab && t >= 0 && t < 5) setState(() => _tab = t);
    });
  }

  void _setTab(int i) {
    setState(() => _tab = i);
    SharedPreferences.getInstance().then((p) => p.setInt('tab', i));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      app.refresh();
      _backgroundWork();
    }
  }

  /// Share the phone calendar and pick up new expense messages, at most
  /// every 10 minutes.
  void _backgroundWork() {
    if (kIsWeb) return;
    final now = DateTime.now();
    if (now.difference(_lastBackground).inMinutes < 10) return;
    _lastBackground = now;
    unawaited(CalendarSync.sync().catchError((_) => 0));
    unawaited(MessageScanner.scanAll().catchError((_) => ScanResult(0, 0)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        // Not const: every tab rebuilds when the family loads or changes.
        // ignore: prefer_const_constructors
        final pages = <Widget>[
          // ignore: prefer_const_constructors
          TodayScreen(),
          // ignore: prefer_const_constructors
          CalendarScreen(),
          // ignore: prefer_const_constructors
          GroceryScreen(),
          // ignore: prefer_const_constructors
          ExpensesScreen(),
          // ignore: prefer_const_constructors
          FamilyScreen(),
        ];
        return Scaffold(
          body: IndexedStack(index: _tab, children: pages),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _setTab,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.today_outlined),
                label: 'Today',
              ),
              const NavigationDestination(
                icon: Icon(Icons.calendar_month_outlined),
                label: 'Calendar',
              ),
              const NavigationDestination(
                icon: Icon(Icons.shopping_cart_outlined),
                label: 'Groceries',
              ),
              const NavigationDestination(
                icon: Icon(Icons.savings_outlined),
                label: 'Expenses',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible:
                      app.family == null || app.myInvites.isNotEmpty,
                  child: const Icon(Icons.group_outlined),
                ),
                label: 'Family',
              ),
            ],
          ),
        );
      },
    );
  }
}
