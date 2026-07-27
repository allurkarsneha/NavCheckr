import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/models/experience.dart';
import 'package:navcheckr_app/models/report.dart' show TimeOfDay4;
import 'package:navcheckr_app/services/comfort_scorer.dart';

final _now = DateTime(2026, 7, 23, 12);

Experience _e(Feeling feeling, {int daysAgo = 1}) => Experience(
      id: 'e',
      authorId: 'u',
      isAnonymous: false,
      latitude: 0,
      longitude: 0,
      experienceType: ExperienceType.busStop,
      feeling: feeling,
      timeOfDay: TimeOfDay4.night,
      createdAt: _now.subtract(Duration(days: daysAgo)),
    );

void main() {
  test('not enough data below the minimum count', () {
    final s = computeComfort([_e(Feeling.comfortable)], now: _now);
    expect(s.label, ComfortLabel.notEnough);
    expect(s.count, 1);
  });

  test('no data', () {
    final s = computeComfort([], now: _now);
    expect(s.label, ComfortLabel.notEnough);
    expect(s.explanation, contains('No experiences'));
  });

  test('mostly comfortable', () {
    final s = computeComfort(
      List.generate(4, (_) => _e(Feeling.veryComfortable)),
      now: _now,
    );
    expect(s.label, ComfortLabel.comfortable);
    expect(s.count, 4);
    expect(s.explanation, contains('Mostly comfortable'));
  });

  test('mixed experiences', () {
    final s = computeComfort([
      _e(Feeling.comfortable),
      _e(Feeling.uncomfortable),
      _e(Feeling.neutral),
    ], now: _now);
    expect(s.label, ComfortLabel.mixed);
  });

  test('mostly uncomfortable', () {
    final s = computeComfort(
      List.generate(4, (_) => _e(Feeling.veryUncomfortable)),
      now: _now,
    );
    expect(s.label, ComfortLabel.uncomfortable);
  });

  test('recency weighting: recent negatives outweigh old positives', () {
    final experiences = [
      // Old comfortable (low weight)
      _e(Feeling.veryComfortable, daysAgo: 120),
      _e(Feeling.veryComfortable, daysAgo: 120),
      _e(Feeling.veryComfortable, daysAgo: 120),
      // Recent very uncomfortable (high weight)
      _e(Feeling.veryUncomfortable, daysAgo: 1),
      _e(Feeling.veryUncomfortable, daysAgo: 1),
      _e(Feeling.veryUncomfortable, daysAgo: 1),
    ];
    final s = computeComfort(experiences, now: _now);
    // Unweighted average would be 0 (mixed); recency tips it uncomfortable.
    expect(s.label, ComfortLabel.uncomfortable);
    expect(s.count, 6);
  });

  test('hidden experiences are ignored', () {
    final hidden = Experience(
      id: 'h',
      authorId: 'u',
      isAnonymous: false,
      latitude: 0,
      longitude: 0,
      experienceType: ExperienceType.busStop,
      feeling: Feeling.veryUncomfortable,
      timeOfDay: TimeOfDay4.night,
      status: ExperienceStatus.hidden,
      createdAt: _now,
    );
    final s = computeComfort([
      _e(Feeling.veryComfortable),
      _e(Feeling.veryComfortable),
      _e(Feeling.veryComfortable),
      hidden,
    ], now: _now);
    expect(s.count, 3); // hidden not counted
    expect(s.label, ComfortLabel.comfortable);
  });
}
