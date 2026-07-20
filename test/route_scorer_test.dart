import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:navcheckr_app/models/report.dart';
import 'package:navcheckr_app/services/route_scorer.dart';

// A short route around a fixed point.
const _onRoute = [
  LatLng(37.0000, -122.0000),
  LatLng(37.0010, -122.0000),
];

Report _report({
  required ReportCategory category,
  required Severity severity,
  required double lat,
  required double lng,
  required DateTime createdAt,
  ReportStatus status = ReportStatus.active,
}) {
  return Report(
    id: 'r',
    uid: 'u',
    title: 't',
    category: category,
    severity: severity,
    description: '',
    timeOfDay: TimeOfDay4.night,
    latitude: lat,
    longitude: lng,
    createdAt: createdAt,
    status: status,
  );
}

void main() {
  final now = DateTime(2026, 7, 17, 12); // daytime

  test('empty reports → perfect Safer score', () {
    final s = scoreRoute(route: _onRoute, reports: [], now: now, isNight: false);
    expect(s.score, 100);
    expect(s.label, 'Safer');
    expect(s.explanation, contains('few recent'));
  });

  test('one recent high-severity report on route subtracts 20', () {
    final s = scoreRoute(
      route: _onRoute,
      reports: [
        _report(
          category: ReportCategory.dangerousCrossing,
          severity: Severity.high,
          lat: 37.0000,
          lng: -122.0000,
          createdAt: now,
        ),
      ],
      now: now,
      isNight: false,
    );
    expect(s.score, 80);
    expect(s.label, 'Safer');
    expect(s.explanation, contains('high-severity'));
  });

  test('night multiplier boosts night-sensitive categories', () {
    final s = scoreRoute(
      route: _onRoute,
      reports: [
        _report(
          category: ReportCategory.poorLighting,
          severity: Severity.high,
          lat: 37.0000,
          lng: -122.0000,
          createdAt: now,
        ),
      ],
      now: now,
      isNight: true,
    );
    // 20 * 1.5 = 30 penalty -> 70 (Moderate).
    expect(s.score, 70);
    expect(s.label, 'Moderate');
    expect(s.explanation, contains('at night'));
  });

  test('reports far from the route are ignored', () {
    final s = scoreRoute(
      route: _onRoute,
      reports: [
        _report(
          category: ReportCategory.dangerousCrossing,
          severity: Severity.high,
          lat: 40.0, // far away
          lng: -120.0,
          createdAt: now,
        ),
      ],
      now: now,
      isNight: false,
    );
    expect(s.score, 100);
  });

  test('positive reports add a small bonus', () {
    final s = scoreRoute(
      route: _onRoute,
      reports: [
        _report(
          category: ReportCategory.brokenPavement,
          severity: Severity.low,
          lat: 37.0000,
          lng: -122.0000,
          createdAt: now,
        ),
        _report(
          category: ReportCategory.wellLit,
          severity: Severity.low,
          lat: 37.0000,
          lng: -122.0000,
          createdAt: now,
        ),
      ],
      now: now,
      isNight: false,
    );
    // 100 - 5 (low) + 4 (positive bonus) = 99.
    expect(s.score, 99);
  });

  test('reports older than 30 days are ignored', () {
    final s = scoreRoute(
      route: _onRoute,
      reports: [
        _report(
          category: ReportCategory.dangerousCrossing,
          severity: Severity.high,
          lat: 37.0000,
          lng: -122.0000,
          createdAt: now.subtract(const Duration(days: 40)),
        ),
      ],
      now: now,
      isNight: false,
    );
    expect(s.score, 100);
  });
}
