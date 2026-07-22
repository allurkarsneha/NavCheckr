import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'report.dart';

enum RiskLevel {
  low('Low risk', AppColors.safe),
  medium('Medium risk', AppColors.caution),
  high('High risk', AppColors.unsafe);

  const RiskLevel(this.label, this.color);
  final String label;
  final Color color;

  static RiskLevel fromId(String? id) => RiskLevel.values.firstWhere(
        (r) => r.name == id,
        orElse: () => RiskLevel.low,
      );
}

/// Extracts `details.reason` from a callable error's details map, if present.
String? reviewErrorReason(Object? details) {
  if (details is Map) {
    final r = details['reason'];
    if (r is String) return r;
  }
  return null;
}

/// Maps a review error to a user-facing message. `reason` (from details) takes
/// priority over `code` so app-level rate limiting is NOT shown as provider
/// quota. Pure + testable.
String reviewErrorMessage(String code, String? reason) {
  switch (reason) {
    case 'AI_RATE_LIMITED':
      return 'Please wait a few seconds before trying again.';
    case 'AI_DAILY_LIMIT':
      return 'Daily AI review limit reached. Please try again tomorrow.';
    case 'AI_QUOTA_EXCEEDED':
      return 'AI review quota reached. Please try again later.';
  }
  switch (code) {
    case 'unauthenticated':
      return 'Sign in to review a report.';
    case 'invalid-argument':
      return 'Please complete the report before reviewing.';
    default:
      return 'AI review is temporarily unavailable. Please try again.';
  }
}

/// Validated result of `analyzeReportDraft`. Never contains raw model output.
class ReportReview {
  /// Single-use review id that binds this review to the exact draft; passed to
  /// `submitReport` so the backend can verify the submission matches.
  final String reviewId;
  final RiskLevel riskLevel;
  final bool shouldBlockSubmission;
  final List<String> moderationReasons;
  final String suggestedTitle;
  final String suggestedDescription;
  final ReportCategory suggestedCategory;
  final Severity suggestedSeverity;
  final List<String> suggestedTags;
  final bool detectedPeopleTargeting;
  final bool detectedPrivateIdentificationRisk;
  final bool detectedAbusiveOrInappropriateContent;
  final bool detectedSpamOrNonsense;

  /// Whether each trusted variant (original / wording / catsev / all) is
  /// blocked from submission. Populated from backend-computed per-variant
  /// decisions — the client never decides this itself.
  final Map<String, bool> variantShouldBlock;

  const ReportReview({
    required this.reviewId,
    required this.riskLevel,
    required this.shouldBlockSubmission,
    required this.moderationReasons,
    required this.suggestedTitle,
    required this.suggestedDescription,
    required this.suggestedCategory,
    required this.suggestedSeverity,
    required this.suggestedTags,
    required this.detectedPeopleTargeting,
    required this.detectedPrivateIdentificationRisk,
    required this.detectedAbusiveOrInappropriateContent,
    required this.detectedSpamOrNonsense,
    required this.variantShouldBlock,
  });

  bool variantBlocked(String key) => variantShouldBlock[key] ?? true;

  bool get hasAnyDetection =>
      detectedPeopleTargeting ||
      detectedPrivateIdentificationRisk ||
      detectedAbusiveOrInappropriateContent ||
      detectedSpamOrNonsense;

  /// Parses the callable's already-sanitized map into a typed review.
  factory ReportReview.fromMap(Map<String, dynamic> m) {
    List<String> strList(dynamic v) =>
        (v is List) ? v.whereType<String>().toList() : const <String>[];

    return ReportReview(
      reviewId: (m['reviewId'] ?? '') as String,
      riskLevel: RiskLevel.fromId(m['riskLevel'] as String?),
      shouldBlockSubmission: m['shouldBlockSubmission'] == true,
      moderationReasons: strList(m['moderationReasons']),
      suggestedTitle: (m['suggestedTitle'] ?? '') as String,
      suggestedDescription: (m['suggestedDescription'] ?? '') as String,
      suggestedCategory:
          ReportCategory.fromId((m['suggestedCategory'] ?? 'other') as String),
      suggestedSeverity:
          Severity.fromId((m['suggestedSeverity'] ?? 'low') as String),
      suggestedTags: strList(m['suggestedTags']),
      detectedPeopleTargeting: m['detectedPeopleTargeting'] == true,
      detectedPrivateIdentificationRisk:
          m['detectedPrivateIdentificationRisk'] == true,
      detectedAbusiveOrInappropriateContent:
          m['detectedAbusiveOrInappropriateContent'] == true,
      detectedSpamOrNonsense: m['detectedSpamOrNonsense'] == true,
      variantShouldBlock: _parseVariants(
        m['variants'],
        m['shouldBlockSubmission'] == true,
      ),
    );
  }

  static Map<String, bool> _parseVariants(dynamic v, bool fallback) {
    final map = v is Map ? v : const {};
    final out = <String, bool>{};
    for (final k in ['original', 'wording', 'catsev', 'all']) {
      final e = map[k];
      out[k] = (e is Map) ? (e['shouldBlock'] == true) : fallback;
    }
    return out;
  }
}

/// Which reviewed variant (if any) the current form content matches, or null
/// if it was manually edited to something not covered by the review. Pure +
/// testable — the client uses this only for UX; the backend verifies by hash.
String? matchedVariant({
  required ReportReview review,
  required String baseTitle,
  required String baseDescription,
  required ReportCategory baseCategory,
  required Severity baseSeverity,
  required TimeOfDay4 baseTimeOfDay,
  required String currentTitle,
  required String currentDescription,
  required ReportCategory currentCategory,
  required Severity currentSeverity,
  required TimeOfDay4 currentTimeOfDay,
}) {
  if (currentTimeOfDay != baseTimeOfDay) return null;
  final t = currentTitle.trim();
  final d = currentDescription.trim();
  final bt = baseTitle.trim();
  final bd = baseDescription.trim();
  final sw = review.suggestedTitle.trim();
  final sd = review.suggestedDescription.trim();
  final sc = review.suggestedCategory;
  final ss = review.suggestedSeverity;

  bool m(String tt, String dd, ReportCategory c, Severity s) =>
      t == tt && d == dd && currentCategory == c && currentSeverity == s;

  if (m(bt, bd, baseCategory, baseSeverity)) return 'original';
  if (m(sw, sd, baseCategory, baseSeverity)) return 'wording';
  if (m(bt, bd, sc, ss)) return 'catsev';
  if (m(sw, sd, sc, ss)) return 'all';
  return null;
}
