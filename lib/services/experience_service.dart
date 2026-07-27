import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:geoflutterfire_plus/geoflutterfire_plus.dart';
import 'package:image_picker/image_picker.dart';

import '../models/experience.dart';
import '../models/report.dart' show TimeOfDay4;

/// Limits shared by the UI and the (client-side) service.
class ExperienceLimits {
  ExperienceLimits._();
  static const int maxPhotos = 3;
  static const int maxNoteLength = 500;
  static const int maxImageBytes = 5 * 1024 * 1024; // 5 MB (aligns with rules)
}

const Map<String, String> _extToMime = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'gif': 'image/gif',
};

/// Resolves an allowed image content-type for a picked file, or null if it is
/// explicitly a non-image. image_picker (with maxWidth/imageQuality) usually
/// re-encodes to JPEG, but does NOT guarantee it across platforms/inputs (e.g.
/// HEIC on iOS, PNG). We honor the real type when known and default to JPEG
/// only when nothing indicates otherwise. Pure + testable.
String? imageMimeOrNull(String? mimeType, String fileName) {
  final m = (mimeType ?? '').trim().toLowerCase();
  if (m.isNotEmpty) {
    if (!m.startsWith('image/')) return null; // explicitly not an image
    return m == 'image/jpg' ? 'image/jpeg' : m;
  }
  final ext = fileName.contains('.')
      ? fileName.split('.').last.toLowerCase()
      : '';
  return _extToMime[ext] ?? 'image/jpeg';
}

/// File extension (no dot) for a content type. Pure + testable.
String extensionForMime(String mime) {
  if (mime == 'image/jpeg') return 'jpg';
  final slash = mime.indexOf('/');
  final sub = slash >= 0 ? mime.substring(slash + 1) : '';
  return sub.isEmpty ? 'jpg' : sub;
}

/// Storage object path for an experience photo. Pure + testable.
String experiencePhotoPath(
  String uid,
  String experienceId,
  int index,
  String ext,
) =>
    'experiences/$uid/$experienceId/photo_$index.$ext';

/// Outcome of a helpful toggle.
enum HelpfulResult { added, removed }

/// Firestore + Storage access for community experiences.
class ExperienceService {
  ExperienceService({
    FirebaseFirestore? db,
    FirebaseAuth? auth,
    FirebaseStorage? storage,
  })  : _db = db ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _storage = storage ?? FirebaseStorage.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final FirebaseStorage _storage;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('experiences');

  // --- Reads -----------------------------------------------------------------

  /// Recent active experiences (fallback when location is unavailable).
  /// Single-field orderBy → covered by the automatic index; status filtered
  /// client-side, so no composite index is required.
  Stream<List<Experience>> watchRecent({int limit = 60}) {
    return _col
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs
            .map(Experience.fromDoc)
            .where((e) => e.status == ExperienceStatus.active)
            .toList());
  }

  /// Active experiences within [radiusKm] of a point, newest first.
  Stream<List<Experience>> watchNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 5,
  }) {
    final geoRef = GeoCollectionReference<Map<String, dynamic>>(_col);
    return geoRef
        .subscribeWithin(
          center: GeoFirePoint(GeoPoint(latitude, longitude)),
          radiusInKm: radiusKm,
          field: 'position',
          geopointFrom: (data) =>
              (data['position'] as Map<String, dynamic>)['geopoint']
                  as GeoPoint,
          strictMode: true,
        )
        .map((docs) => _sortNewest(docs
            .map(Experience.fromDoc)
            .where((e) => e.status == ExperienceStatus.active)
            .toList()));
  }

  /// One-time fetch of active experiences near a point (for Bus Stop Details).
  Future<List<Experience>> fetchNearbyOnce({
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
    return _sortNewest(docs
        .map(Experience.fromDoc)
        .where((e) => e.status == ExperienceStatus.active)
        .toList());
  }

  /// A user's own experiences (including their anonymous ones), newest first.
  /// Single-field where → automatic index; sorted client-side (no composite).
  Stream<List<Experience>> watchByAuthor(String uid) {
    return _col
        .where('authorId', isEqualTo: uid)
        .snapshots()
        .map((s) => _sortNewest(s.docs.map(Experience.fromDoc).toList()));
  }

  Future<Experience?> getById(String id) async {
    final snap = await _col.doc(id).get();
    return snap.exists ? Experience.fromDoc(snap) : null;
  }

  // --- Helpful (deterministic, per-uid) -------------------------------------

  CollectionReference<Map<String, dynamic>> _helpfulBy(String experienceId) =>
      _col.doc(experienceId).collection('helpfulBy');

  /// Live count of helpful marks, derived from real docs (counter is locked).
  Stream<int> watchHelpfulCount(String experienceId) =>
      _helpfulBy(experienceId).snapshots().map((s) => s.docs.length);

  Stream<bool> watchHasMarkedHelpful(String experienceId) {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(false);
    return _helpfulBy(experienceId).doc(uid).snapshots().map((s) => s.exists);
  }

  /// Toggles the current user's helpful mark (deterministic doc id = uid, so a
  /// user cannot inflate the count).
  Future<HelpfulResult> toggleHelpful(String experienceId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      throw StateError('Sign in to mark experiences helpful.');
    }
    final ref = _helpfulBy(experienceId).doc(uid);
    final snap = await ref.get();
    if (snap.exists) {
      await ref.delete();
      return HelpfulResult.removed;
    }
    await ref.set({
      'uid': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return HelpfulResult.added;
  }

  // --- Create (with photo upload) -------------------------------------------

  /// Creates an experience. If [photos] are provided they are uploaded to
  /// Storage FIRST; the Firestore doc is created only after all uploads
  /// succeed. On any upload failure, already-uploaded files are cleaned up and
  /// no document is created. Guests cannot call this.
  Future<String> addExperience({
    required ExperienceType experienceType,
    required Feeling feeling,
    required TimeOfDay4 timeOfDay,
    required double latitude,
    required double longitude,
    required List<String> tags,
    required String note,
    required bool isAnonymous,
    String? locationLabel,
    String? placeId,
    List<XFile> photos = const [],
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in to share an experience.');
    }
    if (note.length > ExperienceLimits.maxNoteLength) {
      throw StateError('Note is too long.');
    }
    if (photos.length > ExperienceLimits.maxPhotos) {
      throw StateError('Too many photos.');
    }

    // Pre-generate the id so photos live under experiences/{uid}/{id}/...
    final id = _col.doc().id;

    // Upload photos, then create the doc. A single try/catch covers BOTH upload
    // failures AND a Firestore-create failure, so no orphaned files remain. The
    // catch only runs on failure — files are never deleted after a successful
    // create.
    final uploadedRefs = <Reference>[];
    try {
      final photoUrls = <String>[];
      final photoPaths = <String>[];
      for (var i = 0; i < photos.length; i++) {
        final x = photos[i];
        final mime = imageMimeOrNull(x.mimeType, x.name);
        if (mime == null) {
          throw StateError('Unsupported image type. Use JPG, PNG, WebP or HEIC.');
        }
        final bytes = await x.readAsBytes();
        if (bytes.lengthInBytes > ExperienceLimits.maxImageBytes) {
          throw StateError('An image is larger than 5 MB.');
        }
        final path = experiencePhotoPath(
          user.uid,
          id,
          i,
          extensionForMime(mime),
        );
        final ref = _storage.ref().child(path);
        await ref.putData(
          Uint8List.fromList(bytes),
          SettableMetadata(contentType: mime),
        );
        uploadedRefs.add(ref);
        photoPaths.add(path);
        photoUrls.add(await ref.getDownloadURL());
      }

      final geoPoint = GeoFirePoint(GeoPoint(latitude, longitude));
      final experience = Experience(
        id: id,
        authorId: user.uid,
        authorDisplayName: user.displayName,
        isAnonymous: isAnonymous,
        latitude: latitude,
        longitude: longitude,
        geohash: geoPoint.geohash,
        locationLabel: locationLabel,
        placeId: placeId,
        experienceType: experienceType,
        feeling: feeling,
        timeOfDay: timeOfDay,
        tags: tags,
        note: note,
        photoUrls: photoUrls,
        photoPaths: photoPaths,
      );

      await _col.doc(id).set(experience.toCreateMap(position: geoPoint.data));
      return id;
    } catch (_) {
      await _deleteRefsBestEffort(uploadedRefs);
      rethrow;
    }
  }

  Future<void> _deleteRefsBestEffort(List<Reference> refs) async {
    for (final ref in refs) {
      try {
        await ref.delete();
      } catch (_) {/* best effort — orphan cleanup must not throw */}
    }
  }

  // --- Delete (owner only) --------------------------------------------------

  /// Deletes an owned experience and its Storage photos (best effort). Uses the
  /// stored exact object paths so cleanup works regardless of file extension.
  Future<void> deleteExperience(Experience experience) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid != experience.authorId) {
      throw StateError('You can only delete your own experiences.');
    }
    await _col.doc(experience.id).delete();
    // Best-effort photo cleanup — a failure here must not surface as an error.
    for (final path in experience.photoPaths) {
      try {
        await _storage.ref().child(path).delete();
      } catch (_) {/* ignore */}
    }
  }

  List<Experience> _sortNewest(List<Experience> list) {
    list.sort((a, b) {
      final ad = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bd = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    return list;
  }
}
