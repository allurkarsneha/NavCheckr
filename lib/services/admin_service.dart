import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/moderation_record.dart';
import '../models/report.dart';

/// A user-submitted moderation flag (from "Report abuse").
class FlagRecord {
  final String id;
  final String reportId;
  final String reason;
  final String status;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  const FlagRecord({
    required this.id,
    required this.reportId,
    required this.reason,
    required this.status,
    this.reviewedBy,
    this.reviewedAt,
    this.createdAt,
  });

  factory FlagRecord.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    return FlagRecord(
      id: doc.id,
      reportId: (d['reportId'] ?? '') as String,
      reason: (d['reason'] ?? '') as String,
      status: (d['status'] ?? 'open') as String,
      reviewedBy: d['reviewedBy'] as String?,
      reviewedAt: (d['reviewedAt'] as Timestamp?)?.toDate(),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Admin moderation access. Admin authorization is a Firebase custom claim
/// (`admin: true`) — enforced in security rules AND in admin-only callable
/// Functions. All mutations go through callables (never direct writes).
class AdminService {
  AdminService({
    FirebaseFirestore? db,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _db = db ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;

  CollectionReference<Map<String, dynamic>> get _moderation =>
      _db.collection('reportModeration');

  /// Pure check for the admin custom claim (testable without Firebase).
  static bool hasAdminClaim(Map<String, dynamic>? claims) =>
      claims?['admin'] == true;

  Future<bool> isCurrentUserAdmin({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) return false;
    final token = await user.getIdTokenResult(forceRefresh);
    return hasAdminClaim(token.claims);
  }

  /// AI-flagged moderation records (moderationStatus == 'flagged'), newest
  /// first. Single-field query + client-side sort → no composite index.
  Stream<List<ModerationRecord>> watchFlagged() {
    return _moderation
        .where('moderationStatus', isEqualTo: 'flagged')
        .snapshots()
        .map((s) => _sorted(s.docs.map(ModerationRecord.fromDoc).toList()));
  }

  /// Hidden reports (for restore), newest first.
  Stream<List<ModerationRecord>> watchHidden() {
    return _moderation
        .where('status', isEqualTo: 'hidden')
        .snapshots()
        .map((s) => _sorted(s.docs.map(ModerationRecord.fromDoc).toList()));
  }

  /// User-submitted abuse flags, newest first.
  Stream<List<FlagRecord>> watchUserFlags() {
    return _db
        .collection('flaggedReports')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(FlagRecord.fromDoc).toList());
  }

  /// Loads a public report by id (for showing details next to a user flag).
  Future<Report?> getReport(String reportId) async {
    final snap = await _db.collection('reports').doc(reportId).get();
    return snap.exists ? Report.fromDoc(snap) : null;
  }

  Future<void> markReviewed(String reportId) =>
      _moderate(reportId, 'mark_reviewed');
  Future<void> hideReport(String reportId) => _moderate(reportId, 'hide');
  Future<void> restoreReport(String reportId) => _moderate(reportId, 'restore');

  Future<void> _moderate(String reportId, String action) async {
    await _functions.httpsCallable('moderateReport').call<dynamic>({
      'reportId': reportId,
      'action': action,
    });
  }

  Future<void> resolveFlagReviewed(String flagId) =>
      _resolveFlag(flagId, 'mark_reviewed');
  Future<void> resolveFlagHide(String flagId) => _resolveFlag(flagId, 'hide');

  Future<void> _resolveFlag(String flagId, String action) async {
    await _functions.httpsCallable('resolveFlag').call<dynamic>({
      'flagId': flagId,
      'action': action,
    });
  }

  List<ModerationRecord> _sorted(List<ModerationRecord> records) {
    records.sort((a, b) {
      final ad = a.moderationCreatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bd = b.moderationCreatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    return records;
  }
}
