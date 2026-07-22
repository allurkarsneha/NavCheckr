import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/moderation_record.dart';
import '../models/report.dart';
import '../services/admin_service.dart';
import '../theme/app_colors.dart';

/// Admin-only moderation. Access is enforced by security rules + admin-only
/// callables; this screen also verifies the claim before showing any data.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final admin = context.read<AdminService>();

    return FutureBuilder<bool>(
      future: admin.isCurrentUserAdmin(forceRefresh: true),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data != true) {
          return Scaffold(
            appBar: AppBar(title: const Text('Admin')),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Admin access required.',
                    style: TextStyle(color: AppColors.textSecondary)),
              ),
            ),
          );
        }

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Moderation'),
              bottom: const TabBar(
                labelColor: AppColors.burgundy,
                indicatorColor: AppColors.burgundy,
                tabs: [
                  Tab(text: 'AI Flagged'),
                  Tab(text: 'User Flags'),
                  Tab(text: 'Hidden'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _FlaggedTab(admin: admin),
                _UserFlagsTab(admin: admin),
                _HiddenTab(admin: admin),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FlaggedTab extends StatelessWidget {
  const _FlaggedTab({required this.admin});
  final AdminService admin;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ModerationRecord>>(
      stream: admin.watchFlagged(),
      builder: (context, snapshot) {
        final records = snapshot.data;
        if (snapshot.hasError) return _Error('${snapshot.error}');
        if (records == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (records.isEmpty) return const _Empty('No AI-flagged reports.');
        return ListView(
          padding: const EdgeInsets.all(12),
          children: records
              .map((r) => _ModerationCard(
                    record: r,
                    actions: [
                      _Action('Mark reviewed', Icons.check,
                          () => admin.markReviewed(r.reportId)),
                      _Action('Hide', Icons.visibility_off,
                          () => admin.hideReport(r.reportId)),
                    ],
                  ))
              .toList(),
        );
      },
    );
  }
}

class _HiddenTab extends StatelessWidget {
  const _HiddenTab({required this.admin});
  final AdminService admin;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ModerationRecord>>(
      stream: admin.watchHidden(),
      builder: (context, snapshot) {
        final records = snapshot.data;
        if (snapshot.hasError) return _Error('${snapshot.error}');
        if (records == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (records.isEmpty) return const _Empty('No hidden reports.');
        return ListView(
          padding: const EdgeInsets.all(12),
          children: records
              .map((r) => _ModerationCard(
                    record: r,
                    actions: [
                      _Action('Restore', Icons.restore,
                          () => admin.restoreReport(r.reportId)),
                    ],
                  ))
              .toList(),
        );
      },
    );
  }
}

class _UserFlagsTab extends StatelessWidget {
  const _UserFlagsTab({required this.admin});
  final AdminService admin;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FlagRecord>>(
      stream: admin.watchUserFlags(),
      builder: (context, snapshot) {
        final flags = snapshot.data;
        if (snapshot.hasError) return _Error('${snapshot.error}');
        if (flags == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (flags.isEmpty) return const _Empty('No user-submitted flags.');
        return ListView(
          padding: const EdgeInsets.all(12),
          children:
              flags.map((f) => _FlagCard(admin: admin, flag: f)).toList(),
        );
      },
    );
  }
}

/// A user flag with its resolved report details and moderation actions.
class _FlagCard extends StatelessWidget {
  const _FlagCard({required this.admin, required this.flag});
  final AdminService admin;
  final FlagRecord flag;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.flag, size: 16, color: AppColors.unsafeText),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Reason: ${flag.reason}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                _StatusPill(flag.status),
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<Report?>(
              future: admin.getReport(flag.reportId),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  );
                }
                final report = snapshot.data;
                if (report == null) {
                  return const Text('Report no longer exists.',
                      style: TextStyle(color: AppColors.textSecondary));
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(report.title,
                        style:
                            const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                      '${report.category.label} · ${report.severity.label} · '
                      'status ${report.status.name}',
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: 12),
                    ),
                    if (report.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(report.description),
                    ],
                    Text(report.locationText,
                        style: const TextStyle(
                            color: AppColors.textSecondary, fontSize: 12)),
                  ],
                );
              },
            ),
            const SizedBox(height: 6),
            Text(
              _meta(flag),
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _run(context,
                      () => admin.resolveFlagReviewed(flag.id), 'Flag reviewed.'),
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('Mark reviewed'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _run(context,
                      () => admin.resolveFlagHide(flag.id), 'Report hidden.'),
                  icon: const Icon(Icons.visibility_off, size: 16),
                  label: const Text('Hide report'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _meta(FlagRecord f) {
    final when = f.createdAt == null
        ? ''
        : 'flagged ${DateFormat.MMMd().add_jm().format(f.createdAt!.toLocal())}';
    final by = f.reviewedBy == null ? '' : ' · reviewed by ${f.reviewedBy}';
    return '$when$by';
  }
}

class _ModerationCard extends StatelessWidget {
  const _ModerationCard({required this.record, required this.actions});
  final ModerationRecord record;
  final List<_Action> actions;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(record.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 15)),
                ),
                _StatusPill(record.moderationStatus),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${record.category.label} · ${record.severity.label} · '
              'risk ${record.aiRiskLevel ?? '—'} · ${record.status}',
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12),
            ),
            if (record.description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(record.description),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.place_outlined,
                    size: 14, color: AppColors.textSecondary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(record.locationText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: 12)),
                ),
              ],
            ),
            if (record.aiModerationReasons.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(record.aiModerationReasons.join(' • '),
                  style: const TextStyle(
                      color: AppColors.unsafeText, fontSize: 12)),
            ],
            if (record.reviewedBy != null) ...[
              const SizedBox(height: 4),
              Text('Reviewed by ${record.reviewedBy}',
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 11)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: actions
                  .map((a) => OutlinedButton.icon(
                        onPressed: () =>
                            _run(context, a.run, '${a.label} done.'),
                        icon: Icon(a.icon, size: 16),
                        label: Text(a.label),
                      ))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _ActionFn = Future<void> Function();

class _Action {
  const _Action(this.label, this.icon, this.run);
  final String label;
  final IconData icon;
  final _ActionFn run;
}

Future<void> _run(BuildContext context, _ActionFn fn, String success) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await fn();
    messenger.showSnackBar(SnackBar(content: Text(success)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Action failed: $e')));
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'flagged' => AppColors.unsafe,
      'reviewed' => AppColors.safe,
      'actioned' => AppColors.safe,
      'hidden' => AppColors.textSecondary,
      _ => AppColors.caution,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(status,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text,
              style: const TextStyle(color: AppColors.textSecondary)),
        ),
      );
}

class _Error extends StatelessWidget {
  const _Error(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('Could not load: $text',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary)),
        ),
      );
}
