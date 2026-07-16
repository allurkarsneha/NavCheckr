import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Condition-based report categories. NavCheckr reports PLACES, never people —
/// there is deliberately no person-targeting category here.
enum ReportCategory {
  poorLighting('Poor Lighting', Icons.lightbulb_outline, false),
  blockedSidewalk('Blocked Sidewalk', Icons.block, false),
  brokenPavement('Broken Pavement', Icons.dangerous_outlined, false),
  dangerousCrossing('Dangerous Crossing', Icons.directions_walk, false),
  construction('Construction', Icons.construction, false),
  unsafeWaitingArea('Unsafe Waiting Area', Icons.warning_amber_rounded, false),
  accessibilityIssue('Accessibility Issue', Icons.accessible, false),
  isolatedBusStop('Isolated Bus Stop', Icons.directions_bus_outlined, false),
  floodingSlippery('Flooding / Slippery', Icons.water_drop_outlined, false),
  positiveSafeArea('Positive / Safe Area', Icons.verified_user_outlined, true),
  wellLit('Well-Lit Route', Icons.wb_sunny_outlined, true),
  other('Other Condition', Icons.more_horiz, false);

  const ReportCategory(this.label, this.icon, this.isPositive);

  final String label;
  final IconData icon;

  /// Positive reports add to a route score; the rest subtract.
  final bool isPositive;

  static ReportCategory fromId(String id) =>
      ReportCategory.values.firstWhere((c) => c.name == id,
          orElse: () => ReportCategory.other);
}

enum Severity {
  low('Low', AppColors.safe), // low = green
  medium('Medium', AppColors.caution), // medium = amber
  high('High', AppColors.unsafe); // high = coral/red

  const Severity(this.label, this.color);
  final String label;
  final Color color;

  static Severity fromId(String id) =>
      Severity.values.firstWhere((s) => s.name == id, orElse: () => Severity.low);
}

enum TimeOfDay4 {
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening'),
  night('Night');

  const TimeOfDay4(this.label);
  final String label;

  static TimeOfDay4 fromId(String id) => TimeOfDay4.values
      .firstWhere((t) => t.name == id, orElse: () => TimeOfDay4.night);
}

enum ReportStatus { active, resolved, hidden }

/// A single condition-based report stored in Firestore `reports/{id}`.
class Report {
  final String id;
  final String uid; // stored for ownership rules; hidden in UI when anonymous
  final String title;
  final ReportCategory category;
  final Severity severity;
  final String description;
  final TimeOfDay4 timeOfDay;
  final double? latitude;
  final double? longitude;
  final String? geohash;
  final String? placeLabel;
  final String? photoUrl;
  final ReportStatus status;
  final int confirmationsCount;
  final int resolvedCount;
  final int helpfulCount;
  final bool anonymous;
  final DateTime? createdAt;

  const Report({
    required this.id,
    required this.uid,
    required this.title,
    required this.category,
    required this.severity,
    required this.description,
    required this.timeOfDay,
    this.latitude,
    this.longitude,
    this.geohash,
    this.placeLabel,
    this.photoUrl,
    this.status = ReportStatus.active,
    this.confirmationsCount = 0,
    this.resolvedCount = 0,
    this.helpfulCount = 0,
    this.anonymous = false,
    this.createdAt,
  });

  /// Human-readable location for display in cards and details.
  /// Prefers a place name; falls back to a generic label for map-tapped
  /// coordinates; otherwise reports that no location is attached.
  String get locationText {
    if ((placeLabel ?? '').trim().isNotEmpty) return placeLabel!;
    if (latitude != null && longitude != null) return 'Selected map location';
    return 'Location unavailable';
  }

  // TODO(ai-moderation): a future Cloud Function should scan `title`/
  // `description` for people-targeting language and suggest condition-based
  // wording before the report is published. Not implemented yet (no AI/LLM).

  /// Fields written on CREATE. Counters start at 0 and are locked by security
  /// rules so clients cannot inflate them.
  Map<String, dynamic> toCreateMap() => {
        'uid': uid,
        'title': title,
        'category': category.name,
        'severity': severity.name,
        'description': description,
        'timeOfDay': timeOfDay.name,
        'latitude': latitude,
        'longitude': longitude,
        'geohash': geohash,
        'placeLabel': placeLabel,
        'photoUrl': photoUrl,
        'status': ReportStatus.active.name,
        'confirmationsCount': 0,
        'resolvedCount': 0,
        'helpfulCount': 0,
        'anonymous': anonymous,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  factory Report.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final category =
        ReportCategory.fromId((d['category'] ?? 'other') as String);
    return Report(
      id: doc.id,
      uid: (d['uid'] ?? '') as String,
      // Fall back to the category label for legacy docs saved before `title`.
      title: ((d['title'] ?? '') as String).trim().isEmpty
          ? category.label
          : (d['title'] as String),
      category: category,
      severity: Severity.fromId((d['severity'] ?? 'low') as String),
      description: (d['description'] ?? '') as String,
      timeOfDay: TimeOfDay4.fromId((d['timeOfDay'] ?? 'night') as String),
      latitude: (d['latitude'] as num?)?.toDouble(),
      longitude: (d['longitude'] as num?)?.toDouble(),
      geohash: d['geohash'] as String?,
      placeLabel: d['placeLabel'] as String?,
      photoUrl: d['photoUrl'] as String?,
      status: ReportStatus.values.firstWhere(
        (s) => s.name == d['status'],
        orElse: () => ReportStatus.active,
      ),
      confirmationsCount: (d['confirmationsCount'] ?? 0) as int,
      resolvedCount: (d['resolvedCount'] ?? 0) as int,
      helpfulCount: (d['helpfulCount'] ?? 0) as int,
      anonymous: (d['anonymous'] ?? false) as bool,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}
