import 'package:flutter/widgets.dart';

/// Tracks how many routes are pushed ABOVE the initial (shell) route on the
/// root navigator. Used so the shell's PopScope stays inert while a full-screen
/// route (e.g. Report Details, Add Report) is on top — otherwise a
/// `canPop:false` PopScope on the shell hijacks the Android system-back that
/// was meant for the pushed route.
class AppRouteObserver extends NavigatorObserver with ChangeNotifier {
  int _pushedDepth = 0;

  /// True when at least one route sits above the initial shell route.
  bool get hasPushedRoutes => _pushedDepth > 0;

  void _set(int depth) {
    final next = depth < 0 ? 0 : depth;
    if (next == _pushedDepth) return;
    _pushedDepth = next;
    notifyListeners();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // The very first route (the shell) has a null previousRoute — don't count.
    if (previousRoute != null) _set(_pushedDepth + 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _set(_pushedDepth - 1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _set(_pushedDepth - 1);
  }
}
