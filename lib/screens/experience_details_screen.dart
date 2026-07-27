import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../services/experience_service.dart';
import '../theme/app_colors.dart';

/// Full detail view for a single community experience.
class ExperienceDetailsScreen extends StatelessWidget {
  const ExperienceDetailsScreen({super.key, required this.experience});
  final Experience experience;

  bool get _isGuest => FirebaseAuth.instance.currentUser == null;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  @override
  Widget build(BuildContext context) {
    final e = experience;
    final service = context.read<ExperienceService>();
    final target = LatLng(e.latitude, e.longitude);
    final isOwner = _uid != null && _uid == e.authorId;

    return Scaffold(
      appBar: AppBar(title: const Text('Experience')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      height: 48,
                      width: 48,
                      decoration: BoxDecoration(
                        color: e.feeling.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(e.feeling.icon, color: e.feeling.color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.feeling.label,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: e.feeling.color,
                            ),
                          ),
                          Text(
                            e.experienceType.label,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _MetaRow(icon: Icons.place_outlined, text: e.locationText),
                _MetaRow(icon: Icons.schedule, text: e.timeOfDay.label),
                _MetaRow(
                  icon: e.isAnonymous
                      ? Icons.visibility_off_outlined
                      : Icons.person_outline,
                  text: e.authorLabel,
                ),
                if (e.createdAt != null)
                  _MetaRow(
                    icon: Icons.access_time,
                    text: DateFormat.yMMMd()
                        .add_jm()
                        .format(e.createdAt!.toLocal()),
                  ),
              ],
            ),
          ),
          if (e.hasPhotos) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 180,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: e.photoUrls.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    e.photoUrls[i],
                    width: 240,
                    height: 180,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                            ? child
                            : Container(
                                width: 240,
                                color: AppColors.surfaceAlt,
                                child: const Center(
                                    child: CircularProgressIndicator()),
                              ),
                    errorBuilder: (_, _, _) => Container(
                      width: 240,
                      color: AppColors.surfaceAlt,
                      child: const Icon(Icons.broken_image_outlined,
                          color: AppColors.textSecondary),
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (e.note.isNotEmpty) ...[
            const SizedBox(height: 20),
            const _Section('Note'),
            const SizedBox(height: 6),
            Text(e.note,
                style: const TextStyle(color: AppColors.textPrimary, height: 1.4)),
          ],
          if (e.tags.isNotEmpty) ...[
            const SizedBox(height: 20),
            const _Section('Tags'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: e.tags
                  .map((t) => Chip(
                        label: Text(ExperienceTag.labelFor(t)),
                        backgroundColor: AppColors.surfaceAlt,
                        side: const BorderSide(color: AppColors.divider),
                      ))
                  .toList(),
            ),
          ],
          const SizedBox(height: 20),
          const _Section('Location'),
          const SizedBox(height: 8),
          Container(
            height: 180,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.divider),
            ),
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: target, zoom: 15),
              markers: {
                Marker(markerId: const MarkerId('exp'), position: target),
              },
              zoomControlsEnabled: false,
              myLocationButtonEnabled: false,
              liteModeEnabled: true, // static, lightweight preview (Android)
            ),
          ),
          const SizedBox(height: 20),
          HelpfulBar(
            countStream: service.watchHelpfulCount(e.id),
            markedStream: service.watchHasMarkedHelpful(e.id),
            onToggle: () => service.toggleHelpful(e.id),
            isGuest: _isGuest,
            isOwner: isOwner,
          ),
        ],
      ),
    );
  }
}

/// Helpful toggle + live count. Decoupled from the service (takes streams +
/// an onToggle callback) so it lays out — and is testable — without Firebase.
class HelpfulBar extends StatelessWidget {
  const HelpfulBar({
    super.key,
    required this.countStream,
    required this.markedStream,
    required this.onToggle,
    required this.isGuest,
    this.isOwner = false,
  });

  final Stream<int> countStream;
  final Stream<bool> markedStream;
  final Future<void> Function() onToggle;
  final bool isGuest;

  /// The signed-in author of this experience — cannot mark their own helpful.
  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: countStream,
      builder: (context, countSnap) {
        final count = countSnap.data ?? 0;

        // Owners see a non-interactive label + count — they cannot mark their
        // own experience helpful (also enforced by Firestore rules).
        if (isOwner) {
          return Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.divider),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.badge_outlined,
                      size: 18, color: AppColors.textSecondary),
                  const SizedBox(width: 8),
                  Text(
                    'Your experience · $count helpful',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return StreamBuilder<bool>(
          stream: markedStream,
          builder: (context, mineSnap) {
            final marked = mineSnap.data ?? false;
            // Left-aligned so the button sizes to its content instead of
            // stretching. The overridden finite `minimumSize` also cancels the
            // global theme's Size.fromHeight(52) (infinite min-width), which
            // would otherwise force infinite width in an unbounded parent.
            return Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: isGuest
                    ? () => ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Sign in to mark helpful.')),
                        )
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await onToggle();
                        } catch (e) {
                          messenger
                              .showSnackBar(SnackBar(content: Text('$e')));
                        }
                      },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  foregroundColor: AppColors.burgundy,
                  backgroundColor: marked
                      ? AppColors.burgundy.withValues(alpha: 0.10)
                      : null,
                  side: BorderSide(
                    color: AppColors.burgundy,
                    width: marked ? 2 : 1,
                  ),
                ),
                icon: Icon(
                  marked ? Icons.thumb_up : Icons.thumb_up_outlined,
                  size: 18,
                ),
                label: Text('Helpful · $count'),
              ),
            );
          },
        );
      },
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Icon(icon, size: 15, color: AppColors.textSecondary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(text,
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 13)),
            ),
          ],
        ),
      );
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: AppColors.burgundy,
        ),
      );
}
