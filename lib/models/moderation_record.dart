import 'package:cloud_firestore/cloud_firestore.dart';

import 'report.dart';

/// Admin-only moderation record (`reportModeration/{reportId}`). Holds the
/// sensitive AI/moderator detail that must NOT live on the public report.
class ModerationRecord {
  final String reportId;
  final String title;
  final String description;
  final ReportCategory category;
  final Severity severity;
  final String? placeLabel;
  final String status; // active | hidden
  final String moderationStatus; // pending | flagged | reviewed
  final String? aiRiskLevel; // low | medium | high
  final List<String> aiModerationReasons;
  final List<String> aiSuggestedTags;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final DateTime? moderationCreatedAt;

  const ModerationRecord({
    required this.reportId,
    required this.title,
    required this.description,
    required this.category,
    required this.severity,
    required this.status,
    required this.moderationStatus,
    this.placeLabel,
    this.aiRiskLevel,
    this.aiModerationReasons = const [],
    this.aiSuggestedTags = const [],
    this.reviewedBy,
    this.reviewedAt,
    this.moderationCreatedAt,
  });

  String get locationText =>
      (placeLabel ?? '').trim().isNotEmpty ? placeLabel! : 'Location on map';

  factory ModerationRecord.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data() ?? const {};
    return ModerationRecord(
      reportId: (d['reportId'] ?? doc.id) as String,
      title: (d['title'] ?? '') as String,
      description: (d['description'] ?? '') as String,
      category: ReportCategory.fromId((d['category'] ?? 'other') as String),
      severity: Severity.fromId((d['severity'] ?? 'low') as String),
      placeLabel: d['placeLabel'] as String?,
      status: (d['status'] ?? 'active') as String,
      moderationStatus: (d['moderationStatus'] ?? 'pending') as String,
      aiRiskLevel: d['aiRiskLevel'] as String?,
      aiModerationReasons:
          (d['aiModerationReasons'] as List?)?.cast<String>() ?? const [],
      aiSuggestedTags:
          (d['aiSuggestedTags'] as List?)?.cast<String>() ?? const [],
      reviewedBy: d['reviewedBy'] as String?,
      reviewedAt: (d['reviewedAt'] as Timestamp?)?.toDate(),
      moderationCreatedAt: (d['moderationCreatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
