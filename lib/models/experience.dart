import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'report.dart' show TimeOfDay4; // reuse the shared time-of-day enum

/// What a community experience is about. Condition/place-based only.
enum ExperienceType {
  walkingRoute('walking_route', 'Walking Route', Icons.directions_walk),
  busStop('bus_stop', 'Bus Stop', Icons.directions_bus_outlined),
  sidewalk('sidewalk', 'Sidewalk', Icons.dvr_outlined),
  crossing('crossing', 'Crossing', Icons.directions),
  accessibility('accessibility', 'Accessibility', Icons.accessible),
  generalArea('general_area', 'General Area', Icons.place_outlined);

  const ExperienceType(this.id, this.label, this.icon);
  final String id;
  final String label;
  final IconData icon;

  static ExperienceType fromId(String? id) => ExperienceType.values.firstWhere(
        (t) => t.id == id,
        orElse: () => ExperienceType.generalArea,
      );
}

/// How the place felt. Score is used for the deterministic comfort summary.
enum Feeling {
  veryComfortable(
      'very_comfortable', 'Very Comfortable', 2, AppColors.safe,
      Icons.sentiment_very_satisfied),
  comfortable('comfortable', 'Comfortable', 1, AppColors.safe,
      Icons.sentiment_satisfied),
  neutral('neutral', 'Neutral', 0, AppColors.caution,
      Icons.sentiment_neutral),
  uncomfortable('uncomfortable', 'Uncomfortable', -1, AppColors.unsafe,
      Icons.sentiment_dissatisfied),
  veryUncomfortable('very_uncomfortable', 'Very Uncomfortable', -2,
      AppColors.unsafe, Icons.sentiment_very_dissatisfied);

  const Feeling(this.id, this.label, this.score, this.color, this.icon);
  final String id;
  final String label;
  final int score;
  final Color color;
  final IconData icon;

  static Feeling fromId(String? id) => Feeling.values.firstWhere(
        (f) => f.id == id,
        orElse: () => Feeling.neutral,
      );
}

/// Condition-based, community tags. Never people-targeting.
enum ExperienceTag {
  wellLit('well_lit', 'Well lit'),
  busyArea('busy_area', 'Busy area'),
  quietArea('quiet_area', 'Quiet area'),
  clearSidewalk('clear_sidewalk', 'Clear sidewalk'),
  accessible('accessible', 'Accessible'),
  poorLighting('poor_lighting', 'Poor lighting'),
  longWait('long_wait', 'Long wait'),
  isolated('isolated', 'Isolated'),
  construction('construction', 'Construction'),
  heavyTraffic('heavy_traffic', 'Heavy traffic'),
  comfortableSeating('comfortable_seating', 'Comfortable seating'),
  shelterAvailable('shelter_available', 'Shelter available');

  const ExperienceTag(this.id, this.label);
  final String id;
  final String label;

  static ExperienceTag? fromId(String id) {
    for (final t in ExperienceTag.values) {
      if (t.id == id) return t;
    }
    return null;
  }

  static String labelFor(String id) => fromId(id)?.label ?? id;
}

enum ExperienceStatus { active, hidden }

/// A community experience stored in `experiences/{id}`.
class Experience {
  final String id;
  final String authorId;
  final String? authorDisplayName;
  final bool isAnonymous;

  final double latitude;
  final double longitude;
  final String? geohash;
  final String? locationLabel;
  final String? placeId;

  final ExperienceType experienceType;
  final Feeling feeling;
  final TimeOfDay4 timeOfDay;
  final List<String> tags;
  final String note;
  final List<String> photoUrls;

  /// Exact Storage object paths for each photo, so deletion works regardless of
  /// file extension/content type. Not sensitive (the download URL already
  /// references the object).
  final List<String> photoPaths;

  final ExperienceStatus status;
  final int helpfulCount; // locked; real count derived from helpfulBy
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Experience({
    required this.id,
    required this.authorId,
    required this.isAnonymous,
    required this.latitude,
    required this.longitude,
    required this.experienceType,
    required this.feeling,
    required this.timeOfDay,
    this.authorDisplayName,
    this.geohash,
    this.locationLabel,
    this.placeId,
    this.tags = const [],
    this.note = '',
    this.photoUrls = const [],
    this.photoPaths = const [],
    this.status = ExperienceStatus.active,
    this.helpfulCount = 0,
    this.createdAt,
    this.updatedAt,
  });

  /// Safe public attribution — never exposes authorId, and hides the name for
  /// anonymous posts.
  String get authorLabel {
    if (isAnonymous) return 'Anonymous';
    final name = authorDisplayName?.trim();
    return (name != null && name.isNotEmpty) ? name : 'NavCheckr user';
  }

  String get locationText =>
      (locationLabel ?? '').trim().isNotEmpty ? locationLabel! : 'On map';

  bool get hasPhotos => photoUrls.isNotEmpty;

  /// Fields written on CREATE (client-side). Counters are locked by rules.
  Map<String, dynamic> toCreateMap({required Map<String, dynamic> position}) => {
        'authorId': authorId,
        'authorDisplayName': isAnonymous ? null : authorDisplayName,
        'isAnonymous': isAnonymous,
        'latitude': latitude,
        'longitude': longitude,
        'geohash': geohash,
        'position': position,
        'locationLabel': locationLabel,
        'placeId': placeId,
        'experienceType': experienceType.id,
        'feeling': feeling.id,
        'timeOfDay': timeOfDay.name,
        'tags': tags,
        'note': note,
        'photoUrls': photoUrls,
        'photoPaths': photoPaths,
        'status': ExperienceStatus.active.name,
        'helpfulCount': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  factory Experience.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Experience.fromMap(doc.id, doc.data() ?? const {});

  /// Parses a plain map (testable without a Firestore snapshot).
  factory Experience.fromMap(String id, Map<String, dynamic> d) {
    return Experience(
      id: id,
      authorId: (d['authorId'] ?? '') as String,
      authorDisplayName: d['authorDisplayName'] as String?,
      isAnonymous: (d['isAnonymous'] ?? false) as bool,
      latitude: (d['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (d['longitude'] as num?)?.toDouble() ?? 0,
      geohash: d['geohash'] as String?,
      locationLabel: d['locationLabel'] as String?,
      placeId: d['placeId'] as String?,
      experienceType: ExperienceType.fromId(d['experienceType'] as String?),
      feeling: Feeling.fromId(d['feeling'] as String?),
      timeOfDay: TimeOfDay4.fromId((d['timeOfDay'] ?? 'night') as String),
      tags: (d['tags'] as List?)?.cast<String>() ?? const [],
      note: (d['note'] ?? '') as String,
      photoUrls: (d['photoUrls'] as List?)?.cast<String>() ?? const [],
      photoPaths: (d['photoPaths'] as List?)?.cast<String>() ?? const [],
      status: ExperienceStatus.values.firstWhere(
        (s) => s.name == d['status'],
        orElse: () => ExperienceStatus.active,
      ),
      helpfulCount: (d['helpfulCount'] ?? 0) as int,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (d['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
