import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Guard tests for the Build 2 UX copy + Home structure corrections. These
// screens (MapScreen, BusStopDetailsScreen) depend on live Firebase services
// and a GoogleMap platform view, which the repo has no mock infrastructure for,
// so they cannot be pumped in a unit test. Asserting on their source keeps the
// approved wording and layout from silently regressing.
String _src(String path) => File(path).readAsStringSync();

void main() {
  group('Bus Stop Details action labels', () {
    final src = _src('lib/screens/bus_stop_details_screen.dart');
    test('uses the clear, specific labels', () {
      expect(src, contains("Report an issue"));
      expect(src, contains("Add your experience"));
    });
    test('drops the old vague/ambiguous labels', () {
      expect(src, isNot(contains("Share how it felt")));
      expect(src, isNot(contains("Report a problem")));
    });
  });

  group('Experience Feed action labels', () {
    final src = _src('lib/screens/experience_feed_screen.dart');
    test('FAB reads "Add experience" and bus-stop shortcut is clearly labeled',
        () {
      expect(src, contains("Add experience"));
      expect(src, contains("Check a bus stop"));
    });
    test('drops the old vague labels', () {
      expect(src, isNot(contains("Share how it felt")));
      expect(src, isNot(contains("Bus stop check")));
    });
  });

  group('Profile experience link label', () {
    final src = _src('lib/screens/profile_screen.dart');
    test('uses "Share an experience"', () {
      expect(src, contains("Share an experience"));
      expect(src, isNot(contains("Share how it felt")));
    });
  });

  group('Home (MapScreen) structure', () {
    final src = _src('lib/screens/map_screen.dart');
    test('has NO report category / "All" filter machinery', () {
      expect(src, isNot(contains("HomeFilter")));
      expect(src, isNot(contains("_FilterChips")));
    });
    test('keeps two separate rails with the approved headers + subtitles', () {
      expect(src, contains("Nearby Reports"));
      expect(src, contains("Current conditions reported around you"));
      expect(src, contains("Nearby Experiences"));
      expect(src, contains("How people recently felt nearby"));
    });
    test('renders both rail cards from the shared public widget file', () {
      expect(src, contains("ReportRailCard"));
      expect(src, contains("ExperienceRailCard"));
      expect(src, contains("widgets/rail_cards.dart"));
    });
  });
}
