import 'package:flutter/material.dart';

import '../models/experience.dart';
import '../theme/app_colors.dart';

enum ComfortLabel {
  comfortable('Comfortable', AppColors.safe),
  mixed('Mixed', AppColors.caution),
  uncomfortable('Uncomfortable', AppColors.unsafe),
  notEnough('Not enough data', AppColors.textSecondary);

  const ComfortLabel(this.label, this.color);
  final String label;
  final Color color;
}

/// A transparent, rule-based community-comfort summary. NOT AI, NOT an
/// objective safety claim — it reflects recent reported experiences only.
class ComfortSummary {
  final ComfortLabel label;
  final int count; // experiences considered
  final String explanation;

  const ComfortSummary({
    required this.label,
    required this.count,
    required this.explanation,
  });
}

/// Recency weight: recent experiences count more.
double _recencyWeight(DateTime? createdAt, DateTime now) {
  if (createdAt == null) return 1;
  final days = now.difference(createdAt).inDays;
  if (days < 7) return 3;
  if (days < 30) return 2;
  if (days < 90) return 1;
  return 0.5;
}

/// Computes a community-comfort summary from experiences at/near a place.
///
/// - Feelings map to scores (very comfortable +2 … very uncomfortable -2).
/// - Recent entries are weighted more heavily.
/// - Requires [minCount] experiences before showing a strong label.
ComfortSummary computeComfort(
  List<Experience> experiences, {
  required DateTime now,
  int minCount = 3,
}) {
  final active =
      experiences.where((e) => e.status == ExperienceStatus.active).toList();
  final count = active.length;

  if (count < minCount) {
    return ComfortSummary(
      label: ComfortLabel.notEnough,
      count: count,
      explanation: count == 0
          ? 'No experiences shared here yet.'
          : 'Not enough experiences yet ($count so far).',
    );
  }

  var weightedSum = 0.0;
  var weightTotal = 0.0;
  for (final e in active) {
    final w = _recencyWeight(e.createdAt, now);
    weightedSum += e.feeling.score * w;
    weightTotal += w;
  }
  final avg = weightTotal == 0 ? 0.0 : weightedSum / weightTotal;

  final ComfortLabel label;
  final String phrase;
  if (avg >= 1.0) {
    label = ComfortLabel.comfortable;
    phrase = 'Mostly comfortable';
  } else if (avg <= -1.0) {
    label = ComfortLabel.uncomfortable;
    phrase = 'Often reported uncomfortable';
  } else {
    label = ComfortLabel.mixed;
    phrase = 'Mixed community comfort';
  }

  return ComfortSummary(
    label: label,
    count: count,
    explanation: '$phrase based on $count recent '
        '${count == 1 ? 'experience' : 'experiences'}.',
  );
}
