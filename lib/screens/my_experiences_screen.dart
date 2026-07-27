import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../services/experience_service.dart';
import '../theme/app_colors.dart';
import '../widgets/experience_card.dart';
import 'experience_details_screen.dart';

/// The signed-in user's own experiences (including their anonymous ones, which
/// stay anonymous in public views but are visible to their author here).
/// Editing is intentionally deferred to a later build; delete is supported.
class MyExperiencesScreen extends StatelessWidget {
  const MyExperiencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ExperienceService>();
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      appBar: AppBar(title: const Text('My Experiences')),
      body: uid == null
          ? const _Message(
              icon: Icons.person_outline,
              title: 'Sign in required',
              body: 'Sign in to see your experiences.',
            )
          : StreamBuilder<List<Experience>>(
              stream: service.watchByAuthor(uid),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _Message(
                    icon: Icons.error_outline,
                    title: 'Could not load your experiences',
                    body: '${snapshot.error}',
                  );
                }
                final items = snapshot.data ?? const <Experience>[];
                if (items.isEmpty) {
                  return const _Message(
                    icon: Icons.inbox_outlined,
                    title: 'No experiences yet',
                    body: 'Share your first experience from the Experiences '
                        'feed.',
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _OwnedTile(
                    experience: items[i],
                    service: service,
                  ),
                );
              },
            ),
    );
  }
}

class _OwnedTile extends StatelessWidget {
  const _OwnedTile({required this.experience, required this.service});
  final Experience experience;
  final ExperienceService service;

  Future<void> _confirmDelete(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete experience?'),
        content: const Text(
            'This removes the experience and its photos. This cannot be '
            'undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.unsafe),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await service.deleteExperience(experience);
      messenger.showSnackBar(const SnackBar(content: Text('Experience deleted.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not delete: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ExperienceCard(
          experience: experience,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ExperienceDetailsScreen(experience: experience),
            ),
          ),
        ),
        Positioned(
          top: 10,
          right: 24,
          child: Material(
            color: AppColors.surface,
            shape: const CircleBorder(
              side: BorderSide(color: AppColors.divider),
            ),
            child: IconButton(
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline, color: AppColors.unsafeText),
              onPressed: () => _confirmDelete(context),
            ),
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: AppColors.burgundy),
            const SizedBox(height: 16),
            Text(title,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.burgundy)),
            const SizedBox(height: 8),
            Text(body,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
