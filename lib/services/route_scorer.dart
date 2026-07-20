import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../models/report.dart';
import '../theme/app_colors.dart';

/// Result of scoring a route: 0–100 plus a label, color, and plain-English
/// explanation. Deliberately rule-based and explainable — no AI/LLM.
class RouteScore {
  final int score;
  final String label; // Safer / Moderate / Use caution
  final String explanation;
  final Color color;

  const RouteScore({
    required this.score,
    required this.label,
    required this.explanation,
    required this.color,
  });
}

/// Categories that feel worse at night and get extra weight.
const _nightSensitive = {
  ReportCategory.poorLighting,
  ReportCategory.isolatedBusStop,
  ReportCategory.unsafeWaitingArea,
};

const double _positiveBonusEach = 4;
const double _positiveBonusCap = 15;

/// Scores a walking [route] using active [reports] near it.
///
/// - Start at 100.
/// - Penalize nearby negative reports by severity (low 5 / med 10 / high 20).
/// - Weight by recency (<7d 1.0, <14d 0.6, <30d 0.3, older ignored).
/// - Night-sensitive categories ×1.5 when [isNight].
/// - Positive reports add a small, capped bonus.
/// - Clamp 0–100.
RouteScore scoreRoute({
  required List<LatLng> route,
  required List<Report> reports,
  required DateTime now,
  required bool isNight,
  double bufferMeters = 200,
}) {
  double score = 100;
  double bonus = 0;
  int negativeCount = 0;
  int highCount = 0;
  bool lightingIssue = false;
  bool busStopIssue = false;

  for (final r in reports) {
    if (r.latitude == null || r.longitude == null) continue;
    if (r.status != ReportStatus.active) continue;
    final point = LatLng(r.latitude!, r.longitude!);
    if (!_nearRoute(point, route, bufferMeters)) continue;

    final ageDays = now.difference(r.createdAt ?? now).inDays;
    final recency = ageDays < 7
        ? 1.0
        : ageDays < 14
            ? 0.6
            : ageDays < 30
                ? 0.3
                : 0.0;
    if (recency == 0) continue;

    if (r.category.isPositive) {
      bonus += _positiveBonusEach;
      continue;
    }

    final base = switch (r.severity) {
      Severity.low => 5.0,
      Severity.medium => 10.0,
      Severity.high => 20.0,
    };
    var multiplier = recency;
    if (isNight && _nightSensitive.contains(r.category)) multiplier *= 1.5;

    score -= base * multiplier;
    negativeCount++;
    if (r.severity == Severity.high) highCount++;
    if (r.category == ReportCategory.poorLighting) lightingIssue = true;
    if (r.category == ReportCategory.isolatedBusStop ||
        r.category == ReportCategory.unsafeWaitingArea) {
      busStopIssue = true;
    }
  }

  bonus = math.min(bonus, _positiveBonusCap);
  final finalScore = (score + bonus).clamp(0, 100).round();

  final label = finalScore >= 71
      ? 'Safer'
      : finalScore >= 41
          ? 'Moderate'
          : 'Use caution';
  final color = finalScore >= 71
      ? AppColors.safe
      : finalScore >= 41
          ? AppColors.caution
          : AppColors.unsafe;

  return RouteScore(
    score: finalScore,
    label: label,
    color: color,
    explanation: _explain(
      negativeCount: negativeCount,
      highCount: highCount,
      lightingIssue: lightingIssue,
      busStopIssue: busStopIssue,
      hasPositive: bonus > 0,
      isNight: isNight,
    ),
  );
}

String _explain({
  required int negativeCount,
  required int highCount,
  required bool lightingIssue,
  required bool busStopIssue,
  required bool hasPositive,
  required bool isNight,
}) {
  if (negativeCount == 0) {
    return hasPositive
        ? 'This route has positive safety signals and few recent reports nearby.'
        : 'This route has few recent safety reports nearby.';
  }

  final buf = StringBuffer('This route has $negativeCount recent ');
  buf.write(negativeCount == 1 ? 'report' : 'reports');
  buf.write(' nearby');

  final extras = <String>[];
  if (highCount > 0) extras.add('$highCount high-severity');
  if (busStopIssue) extras.add('near a bus stop or waiting area');
  if (lightingIssue) {
    extras.add(isNight ? 'lighting concerns at night' : 'lighting concerns');
  }
  if (extras.isNotEmpty) buf.write(', including ${extras.join(', ')}');
  buf.write('.');
  return buf.toString();
}

bool _nearRoute(LatLng point, List<LatLng> route, double bufferMeters) {
  for (final vertex in route) {
    if (_haversineMeters(point, vertex) <= bufferMeters) return true;
  }
  return false;
}

double _haversineMeters(LatLng a, LatLng b) {
  const earthRadius = 6371000.0; // meters
  final dLat = _toRad(b.latitude - a.latitude);
  final dLng = _toRad(b.longitude - a.longitude);
  final lat1 = _toRad(a.latitude);
  final lat2 = _toRad(b.latitude);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * earthRadius * math.asin(math.min(1, math.sqrt(h)));
}

double _toRad(double deg) => deg * math.pi / 180;
