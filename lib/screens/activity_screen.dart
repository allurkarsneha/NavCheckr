import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../services/report_service.dart';
import '../theme/app_colors.dart';
import '../widgets/report_card.dart';
import 'experience_feed_screen.dart';

/// Live feed of recent reports saved in Firestore. Readable by guests too.
class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final reports = context.read<ReportService>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nearby Reports'),
        actions: [
          IconButton(
            tooltip: 'Community experiences',
            icon: const Icon(Icons.forum_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ExperienceFeedScreen()),
            ),
          ),
        ],
      ),
      body: StreamBuilder<List<Report>>(
        stream: reports.watchRecent(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _Message(
              icon: Icons.error_outline,
              title: 'Could not load reports',
              body: '${snapshot.error}',
            );
          }
          final items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return const _Message(
              icon: Icons.inbox_outlined,
              title: 'No reports yet',
              body: 'Be the first — tap the + button to add a condition report.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: items.length,
            itemBuilder: (_, i) => ReportCard(report: items[i]),
          );
        },
      ),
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
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.burgundy,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
