import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Community confirmation actions on a report (`confirmations` collection).
/// "Report abuse" is NOT here — abuse goes to `flaggedReports` instead.
enum ConfirmationType {
  stillHappening(
    'still_happening',
    'Still happening',
    Icons.report_gmailerrorred_outlined,
    AppColors.unsafe,
  ),
  resolved(
    'resolved',
    'Resolved',
    Icons.check_circle_outline,
    AppColors.safe,
  ),
  helpful(
    'helpful',
    'Helpful',
    Icons.thumb_up_outlined,
    AppColors.burgundy,
  );

  const ConfirmationType(this.id, this.label, this.icon, this.color);

  final String id;
  final String label;
  final IconData icon;
  final Color color;

  static ConfirmationType? fromId(String id) {
    for (final t in ConfirmationType.values) {
      if (t.id == id) return t;
    }
    return null;
  }
}

class Confirmation {
  final String id;
  final String reportId;
  final String uid;
  final ConfirmationType type;
  final DateTime? createdAt;

  const Confirmation({
    required this.id,
    required this.reportId,
    required this.uid,
    required this.type,
    this.createdAt,
  });

  Map<String, dynamic> toCreateMap() => {
        'reportId': reportId,
        'uid': uid,
        'type': type.id,
        'createdAt': FieldValue.serverTimestamp(),
      };

  static Confirmation? fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final type = ConfirmationType.fromId((d['type'] ?? '') as String);
    if (type == null) return null; // ignore unknown/legacy types
    return Confirmation(
      id: doc.id,
      reportId: (d['reportId'] ?? '') as String,
      uid: (d['uid'] ?? '') as String,
      type: type,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}
