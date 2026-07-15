import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/confirmation.dart';
import '../models/report.dart';

/// Outcome of attempting to add a confirmation.
enum ConfirmResult { success, alreadyDone }

/// Firestore access for condition-based reports (`reports` collection).
class ReportService {
  ReportService({FirebaseFirestore? db, FirebaseAuth? auth})
      : _db = db ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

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

  /// Creates a new report authored by the current signed-in user.
  /// Guests (no auth) cannot write — enforced here and in security rules.
  Future<String> addReport({
    required String title,
    required ReportCategory category,
    required Severity severity,
    required String description,
    required TimeOfDay4 timeOfDay,
    double? latitude,
    double? longitude,
    bool anonymous = false,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to submit a report.');
    }

    final report = Report(
      id: '',
      uid: user.uid,
      title: title.trim(),
      category: category,
      severity: severity,
      description: description.trim(),
      timeOfDay: timeOfDay,
      latitude: latitude,
      longitude: longitude,
      anonymous: anonymous,
    );

    final ref = await _col.add(report.toCreateMap());
    return ref.id;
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
