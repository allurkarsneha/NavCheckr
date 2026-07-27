import 'package:flutter/material.dart';

import '../models/experience.dart';
import '../models/report.dart';
import '../theme/app_colors.dart';
import '../utils/time_ago.dart';

/// Fixed width for both Home rail cards so a horizontal ListView is bounded and
/// never overflows.
const double kRailCardWidth = 262;

/// Clamps how far text can scale INSIDE the compact rail chips. These live in a
/// fixed-height horizontal rail, so unbounded scaling would overflow; the full,
/// unclamped text is always available on the Report/Experience details screen.
class _RailScale extends StatelessWidget {
  const _RailScale({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: 1.3),
      ),
      child: child,
    );
  }
}

/// Compact REPORT card for the Home "Nearby Reports" rail. Emphasizes category,
/// severity, location, status, and time. Navigation is provided via [onTap].
class ReportRailCard extends StatelessWidget {
  const ReportRailCard({super.key, required this.report, this.onTap});

  final Report report;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = report.category.isPositive
        ? AppColors.safe
        : report.severity.color;
    final resolved = report.status == ReportStatus.resolved;
    return _RailScale(
      child: SizedBox(
        width: kRailCardWidth,
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        height: 34,
                        width: 34,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          report.category.icon,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          report.category.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _Pill(
                    label: report.category.isPositive
                        ? 'Positive'
                        : '${report.severity.label} severity',
                    color: accent,
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: _IconLine(
                        icon: Icons.place_outlined,
                        text: report.locationText,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      _Pill(
                        label: resolved ? 'Resolved' : 'Active',
                        color: resolved ? AppColors.safe : AppColors.caution,
                      ),
                      const Spacer(),
                      Flexible(
                        child: Text(
                          timeAgo(report.createdAt),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact EXPERIENCE card for the Home "Nearby Experiences" rail. Emphasizes
/// feeling, type, location, note/tags, and an optional photo. Navigation via
/// [onTap].
class ExperienceRailCard extends StatelessWidget {
  const ExperienceRailCard({super.key, required this.experience, this.onTap});

  final Experience experience;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final e = experience;
    return _RailScale(
      child: SizedBox(
        width: kRailCardWidth,
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        height: 34,
                        width: 34,
                        decoration: BoxDecoration(
                          color: e.feeling.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          e.feeling.icon,
                          color: e.feeling.color,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.feeling.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: e.feeling.color,
                              ),
                            ),
                            Text(
                              e.experienceType.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (e.hasPhotos)
                        const Icon(
                          Icons.photo_outlined,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _IconLine(icon: Icons.place_outlined, text: e.locationText),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Text(
                      e.note.isNotEmpty
                          ? e.note
                          : (e.tags.isNotEmpty
                                ? e.tags
                                      .take(2)
                                      .map(ExperienceTag.labelFor)
                                      .join(' · ')
                                : e.timeOfDay.label),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _IconLine extends StatelessWidget {
  const _IconLine({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 13, color: AppColors.textSecondary),
        const SizedBox(width: 3),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}
