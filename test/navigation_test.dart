import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/screens/main_shell.dart';
import 'package:navcheckr_app/state/app_route_observer.dart';

Route<void> _route() =>
    PageRouteBuilder<void>(pageBuilder: (_, _, _) => const SizedBox());

void main() {
  group('shell back-navigation logic', () {
    // The core of the fix: while Report Details (a pushed route) is open, the
    // shell must ALLOW the pop so Details closes and returns to its own tab —
    // and must NOT reset the tab to Map.
    test('Details open on a non-Map tab: shell allows pop, no tab reset', () {
      expect(shellCanPop(hasPushedRoutes: true, index: 3), isTrue);
      expect(
        shellShouldReturnToMap(didPop: true, hasPushedRoutes: true, index: 3),
        isFalse,
      );
    });

    test('non-Map tab, nothing pushed: back switches to Map (not exit)', () {
      expect(shellCanPop(hasPushedRoutes: false, index: 3), isFalse);
      expect(
        shellShouldReturnToMap(didPop: false, hasPushedRoutes: false, index: 3),
        isTrue,
      );
    });

    test('Map tab, nothing pushed: back exits the app', () {
      expect(shellCanPop(hasPushedRoutes: false, index: kMapTabIndex), isTrue);
      expect(
        shellShouldReturnToMap(
          didPop: false,
          hasPushedRoutes: false,
          index: kMapTabIndex,
        ),
        isFalse,
      );
    });

    test('Details open on Map tab: allows pop, no tab reset', () {
      expect(shellCanPop(hasPushedRoutes: true, index: kMapTabIndex), isTrue);
      expect(
        shellShouldReturnToMap(
          didPop: true,
          hasPushedRoutes: true,
          index: kMapTabIndex,
        ),
        isFalse,
      );
    });
  });

  group('AppRouteObserver depth tracking', () {
    test('initial route does not count as a pushed route', () {
      final obs = AppRouteObserver();
      obs.didPush(_route(), null); // first (shell) route
      expect(obs.hasPushedRoutes, isFalse);
    });

    test('pushing above the shell marks hasPushedRoutes and notifies', () {
      final obs = AppRouteObserver();
      var notifications = 0;
      obs.addListener(() => notifications++);

      final shell = _route();
      obs.didPush(shell, null);
      final details = _route();
      obs.didPush(details, shell); // Report Details

      expect(obs.hasPushedRoutes, isTrue);
      expect(notifications, 1);

      obs.didPop(details, shell); // back
      expect(obs.hasPushedRoutes, isFalse);
      expect(notifications, 2);
    });

    test('depth never goes negative', () {
      final obs = AppRouteObserver();
      obs.didPop(_route(), _route());
      expect(obs.hasPushedRoutes, isFalse);
    });
  });
}
