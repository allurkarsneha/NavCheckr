import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/report.dart';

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
}
