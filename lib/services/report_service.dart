import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geoflutterfire_plus/geoflutterfire_plus.dart';
import '../models/confirmation.dart';
import '../models/report.dart';
import '../models/report_review.dart';

/// Outcome of attempting to add a confirmation.
enum ConfirmResult { success, alreadyDone }

/// Firestore access for condition-based reports (`reports` collection).
class ReportService {
  ReportService({
    FirebaseFirestore? db,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _db = db ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;

  /// Runs the AI + deterministic review of a report draft (the "Review report"
  /// action). Sends only title/description/category/severity/timeOfDay — no
  /// uid, coordinates, address, or device data. May throw
  /// [FirebaseFunctionsException] (unauthenticated / resource-exhausted /
  /// unavailable / internal).
  Future<ReportReview> analyzeReportDraft({
    required String title,
    required String description,
    required ReportCategory category,
    required Severity severity,
    required TimeOfDay4 timeOfDay,
  }) async {
    final callable = _functions.httpsCallable('analyzeReportDraft');
    final res = await callable.call<dynamic>({
      'title': title,
      'description': description,
      'selectedCategory': category.name,
      'selectedSeverity': severity.name,
      'timeOfDay': timeOfDay.name,
    });
    return ReportReview.fromMap(Map<String, dynamic>.from(res.data as Map));
  }

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('reports');

  /// Live stream of the most recent active reports.
  /// Requires composite index: reports(status ASC, createdAt DESC).
  Stream<List<Report>> watchRecent({int limit = 50}) {
    return _col
        .where('status', isEqualTo: ReportStatus.active.name)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs.map(Report.fromDoc).toList());
  }

  /// Live stream of active reports within [radiusKm] of a point, newest first.
  /// Uses geohash range queries (geoflutterfire_plus) on the `position` field;
  /// status/recency are filtered client-side, so no composite index is needed.
  Stream<List<Report>> watchNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 2,
  }) {
    final geoRef = GeoCollectionReference<Map<String, dynamic>>(_col);
    final center = GeoFirePoint(GeoPoint(latitude, longitude));
    return geoRef
        .subscribeWithin(
          center: center,
          radiusInKm: radiusKm,
          field: 'position',
          geopointFrom: (data) =>
              (data['position'] as Map<String, dynamic>)['geopoint'] as GeoPoint,
          strictMode: true,
        )
        .map((docs) {
      final reports = docs
          .map(Report.fromDoc)
          .where((r) => r.status == ReportStatus.active)
          .toList()
        ..sort((a, b) {
          final ad = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bd = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bd.compareTo(ad);
        });
      return reports;
    });
  }

  /// One-time fetch of active reports within [radiusKm] of a point.
  /// Used to gather candidate reports for route scoring (no composite index).
  Future<List<Report>> fetchNearbyOnce({
    required double latitude,
    required double longitude,
    required double radiusKm,
  }) async {
    final geoRef = GeoCollectionReference<Map<String, dynamic>>(_col);
    final docs = await geoRef.fetchWithin(
      center: GeoFirePoint(GeoPoint(latitude, longitude)),
      radiusInKm: radiusKm,
      field: 'position',
      geopointFrom: (data) =>
          (data['position'] as Map<String, dynamic>)['geopoint'] as GeoPoint,
      strictMode: true,
    );
    return docs
        .map(Report.fromDoc)
        .where((r) => r.status == ReportStatus.active)
        .toList();
  }

  /// Live stream of a single user's reports, newest first.
  /// Requires composite index: reports(uid ASC, createdAt DESC).
  Stream<List<Report>> watchByUser(String uid, {int limit = 100}) {
    return _col
        .where('uid', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs.map(Report.fromDoc).toList());
  }

  /// Creates a new report via the secure `submitReport` Cloud Function.
  /// Clients cannot write `reports` directly (rules deny create), so moderation
  /// metadata and status are backend-controlled. The geohash is computed
  /// client-side (from public coordinates) and passed through; the backend sets
  /// the authoritative geopoint. Throws [FirebaseFunctionsException] on a
  /// deterministic moderation block (`failed-precondition`) or bad input.
  Future<String> addReport({
    required String reviewId,
    required String title,
    required ReportCategory category,
    required Severity severity,
    required String description,
    required TimeOfDay4 timeOfDay,
    double? latitude,
    double? longitude,
    String? placeLabel,
    bool anonymous = false,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to submit a report.');
    }

    String? geohash;
    if (latitude != null && longitude != null) {
      geohash = GeoFirePoint(GeoPoint(latitude, longitude)).geohash;
    }

    final callable = _functions.httpsCallable('submitReport');
    final res = await callable.call<dynamic>({
      'reviewId': reviewId,
      'title': title.trim(),
      'description': description.trim(),
      'category': category.name,
      'severity': severity.name,
      'timeOfDay': timeOfDay.name,
      'latitude': latitude,
      'longitude': longitude,
      'geohash': geohash,
      'placeLabel': placeLabel,
      'anonymous': anonymous,
    });
    final data = Map<String, dynamic>.from(res.data as Map);
    return (data['reportId'] ?? '') as String;
  }

  CollectionReference<Map<String, dynamic>> get _confirmations =>
      _db.collection('confirmations');

  /// Live stream of all confirmations for a report. Counts are derived from
  /// these real docs — we never touch the locked counter fields on the client.
  /// Single `where` on reportId needs no composite index.
  Stream<List<Confirmation>> watchConfirmations(String reportId) {
    return _confirmations
        .where('reportId', isEqualTo: reportId)
        .snapshots()
        .map((s) => s.docs
            .map(Confirmation.fromDoc)
            .whereType<Confirmation>()
            .toList());
  }

  /// Total "helpful" confirmations RECEIVED across the given reports (i.e. the
  /// user's own report ids). Computed from real `confirmations` docs because
  /// the `reports.helpfulCount` counter is not maintained yet. Uses single-field
  /// `whereIn` on reportId (no composite index) and filters type client-side.
  Future<int> countHelpfulReceived(List<String> reportIds) async {
    if (reportIds.isEmpty) return 0;
    var total = 0;
    for (var i = 0; i < reportIds.length; i += 10) {
      final end = (i + 10 < reportIds.length) ? i + 10 : reportIds.length;
      final chunk = reportIds.sublist(i, end);
      final snap = await _confirmations.where('reportId', whereIn: chunk).get();
      total += snap.docs
          .where((d) => d.data()['type'] == ConfirmationType.helpful.id)
          .length;
    }
    return total;
  }

  /// Adds a confirmation using a deterministic doc id
  /// (`reportId_uid_type`) so a user cannot confirm the same action twice —
  /// a repeat write becomes an update, which the security rules deny.
  Future<ConfirmResult> addConfirmation(
    String reportId,
    ConfirmationType type,
  ) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to confirm a report.');
    }
    final docId = '${reportId}_${user.uid}_${type.id}';
    final ref = _confirmations.doc(docId);
    final existing = await ref.get();
    if (existing.exists) return ConfirmResult.alreadyDone;

    await ref.set(
      Confirmation(
        id: docId,
        reportId: reportId,
        uid: user.uid,
        type: type,
      ).toCreateMap(),
    );
    return ConfirmResult.success;
  }

  /// Files an abuse/moderation flag into `flaggedReports` for admin review.
  Future<void> flagReport({
    required String reportId,
    required String reason,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to report abuse.');
    }
    await _db.collection('flaggedReports').add({
      'reportId': reportId,
      'flaggedBy': user.uid,
      'reason': reason,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
