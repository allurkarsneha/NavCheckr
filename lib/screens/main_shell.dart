import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_route_observer.dart';
import '../state/map_focus.dart';
import '../theme/app_colors.dart';
import 'activity_screen.dart';
import 'add_report_screen.dart';
import 'map_screen.dart';
import 'profile_screen.dart';
import 'routes_screen.dart';

const int kMapTabIndex = 0;

/// Whether the shell route itself may be popped (i.e. the OS back should be
/// allowed to proceed). While a route is pushed above the shell we must allow
/// the pop so the pushed route (e.g. Report Details) handles back itself; the
/// shell only "blocks" to convert back into a tab switch on a non-Map tab.
bool shellCanPop({required bool hasPushedRoutes, required int index}) =>
    hasPushedRoutes || index == kMapTabIndex;

/// Whether a blocked shell back should switch to the Map tab (instead of
/// exiting). Only when nothing is pushed above the shell and we're not on Map.
bool shellShouldReturnToMap({
  required bool didPop,
  required bool hasPushedRoutes,
  required int index,
}) =>
    !didPop && !hasPushedRoutes && index != kMapTabIndex;

/// Bottom-navigation shell. Five destinations: Map, Routes, Add Report
/// (center action that opens the form), Activity, Profile.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  MapFocusController? _focus;

  // Add Report (index 2) is an action, not a page, so tabs map around it.
  static const _pages = <Widget>[
    MapScreen(),
    RoutesScreen(),
    SizedBox.shrink(), // placeholder slot for the center "Add Report" action
    ActivityScreen(),
    ProfileScreen(),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Switch to the Map tab whenever another screen requests a map focus.
    final focus = context.read<MapFocusController>();
    if (!identical(focus, _focus)) {
      _focus?.removeListener(_onFocusRequested);
      _focus = focus..addListener(_onFocusRequested);
    }
  }

  void _onFocusRequested() {
    if (mounted && _index != 0) setState(() => _index = 0);
  }

  @override
  void dispose() {
    _focus?.removeListener(_onFocusRequested);
    super.dispose();
  }

  void _onTap(int i) {
    if (i == 2) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const AddReportScreen()),
      );
      return;
    }
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    // While a route is pushed above the shell (Report Details, Add Report, …)
    // the shell PopScope must stay INERT so the pushed route handles back and
    // returns to the originating tab. Only when nothing is pushed does the
    // shell convert back into: non-Map tab → Map tab, Map tab → exit.
    final hasPushedRoutes = context.watch<AppRouteObserver>().hasPushedRoutes;

    return PopScope(
      canPop: shellCanPop(hasPushedRoutes: hasPushedRoutes, index: _index),
      onPopInvokedWithResult: (didPop, result) {
        if (shellShouldReturnToMap(
          didPop: didPop,
          hasPushedRoutes: hasPushedRoutes,
          index: _index,
        )) {
          setState(() => _index = kMapTabIndex);
        }
      },
      child: _buildScaffold(),
    );
  }

  Widget _buildScaffold() {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: _pages,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: _onTap,
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.burgundy,
        unselectedItemColor: AppColors.textSecondary,
        showUnselectedLabels: true,
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.map_outlined),
            activeIcon: Icon(Icons.map),
            label: 'Map',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.alt_route_outlined),
            activeIcon: Icon(Icons.alt_route),
            label: 'Routes',
          ),
          BottomNavigationBarItem(
            icon: Container(
              height: 40,
              width: 40,
              decoration: const BoxDecoration(
                gradient: AppColors.ctaGradient,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.add, color: Colors.white),
            ),
            label: 'Report',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.notifications_none),
            activeIcon: Icon(Icons.notifications),
            label: 'Activity',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
