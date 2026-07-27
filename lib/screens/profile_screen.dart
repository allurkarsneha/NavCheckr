import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../services/admin_service.dart';
import '../services/auth_service.dart';
import '../services/report_service.dart';
import '../state/session.dart';
import '../theme/app_colors.dart';
import '../widgets/report_card.dart';
import 'add_experience_screen.dart';
import 'admin_screen.dart';
import 'experience_feed_screen.dart';
import 'my_experiences_screen.dart';

/// Profile: identity, this user's own reports, and sign-out / leave-guest.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final isGuest = user == null;
    final reports = context.read<ReportService>();

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Column(
        children: [
          _ProfileHeader(isGuest: isGuest, user: user, reports: reports),
          if (!isGuest) const _ExperienceLinks(),
          Expanded(
            child: isGuest
                ? const _GuestBody()
                : _MyReports(reports: reports, uid: user.uid),
          ),
          if (!isGuest) _AdminEntry(admin: context.read<AdminService>()),
          if (!isGuest)
            Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('Log out'),
                onPressed: () async {
                  await context.read<AuthService>().signOut();
                  if (context.mounted) {
                    context.read<SessionProvider>().exitGuestMode();
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Community experience shortcuts on Profile (Build 2). No new nav tab.
class _ExperienceLinks extends StatelessWidget {
  const _ExperienceLinks();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.forum_outlined, color: AppColors.burgundy),
          title: const Text('Community experiences'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ExperienceFeedScreen()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.add_comment_outlined,
              color: AppColors.burgundy),
          title: const Text('Share an experience'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const AddExperienceScreen()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.history_edu_outlined,
              color: AppColors.burgundy),
          title: const Text('My experiences'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const MyExperiencesScreen()),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

/// Admin moderation entry — renders only when the current user has the admin
/// custom claim. Access is also enforced by security rules and AdminScreen.
class _AdminEntry extends StatelessWidget {
  const _AdminEntry({required this.admin});
  final AdminService admin;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: admin.isCurrentUserAdmin(),
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        return ListTile(
          leading: const Icon(Icons.shield_outlined, color: AppColors.burgundy),
          title: const Text('Admin moderation'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const AdminScreen()),
          ),
        );
      },
    );
  }
}

/// Profile header: gradient banner + avatar + name/handle, plus a stats row
/// for signed-in users. Matches the approved mockup direction.
/// TODO(profile-menu): add My Experiences / Saved Places / Trusted Contacts /
/// Settings list items in a later step.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.isGuest,
    required this.user,
    required this.reports,
  });

  final bool isGuest;
  final User? user;
  final ReportService reports;

  String get _initial {
    if (isGuest) return 'G';
    final name = user?.displayName;
    if (name != null && name.isNotEmpty) return name[0].toUpperCase();
    final email = user?.email;
    if (email != null && email.isNotEmpty) return email[0].toUpperCase();
    return '?';
  }

  String get _handle {
    final email = user?.email ?? '';
    final at = email.indexOf('@');
    return at > 0 ? '@${email.substring(0, at)}' : email;
  }

  @override
  Widget build(BuildContext context) {
    final name = isGuest
        ? 'Guest'
        : (user?.displayName?.isNotEmpty == true
            ? user!.displayName!
            : 'NavCheckr user');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        gradient: isGuest ? null : AppColors.ctaGradient,
        color: isGuest ? AppColors.surfaceAlt : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor:
                    isGuest ? AppColors.burgundy : Colors.white24,
                child: Text(
                  _initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: isGuest ? AppColors.burgundy : Colors.white,
                      ),
                    ),
                    Text(
                      isGuest ? 'Browsing only' : _handle,
                      style: TextStyle(
                        color: isGuest
                            ? AppColors.textSecondary
                            : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!isGuest) ...[
            const SizedBox(height: 16),
            _ProfileStats(reports: reports, uid: user!.uid),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Real profile stats: Reports (count of the user's reports) and Helpful
/// (total "helpful" confirmations received on those reports). "Community" was
/// removed — there is no Community feature or metric backing it yet.
class _ProfileStats extends StatelessWidget {
  const _ProfileStats({required this.reports, required this.uid});
  final ReportService reports;
  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Report>>(
      stream: reports.watchByUser(uid),
      builder: (context, snapshot) {
        final list = snapshot.data;
        final count = list?.length;
        final ids = list?.map((r) => r.id).toList() ?? const <String>[];
        return Row(
          children: [
            _StatTile(label: 'Reports', value: count?.toString() ?? '—'),
            _HelpfulStat(reports: reports, reportIds: ids),
          ],
        );
      },
    );
  }
}

/// Loads and displays total helpful confirmations received, recomputing when
/// the set of report ids changes.
class _HelpfulStat extends StatefulWidget {
  const _HelpfulStat({required this.reports, required this.reportIds});
  final ReportService reports;
  final List<String> reportIds;

  @override
  State<_HelpfulStat> createState() => _HelpfulStatState();
}

class _HelpfulStatState extends State<_HelpfulStat> {
  int? _helpful;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _HelpfulStat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reportIds.join(',') != widget.reportIds.join(',')) {
      _load();
    }
  }

  Future<void> _load() async {
    final count = await widget.reports.countHelpfulReceived(widget.reportIds);
    if (mounted) setState(() => _helpful = count);
  }

  @override
  Widget build(BuildContext context) {
    return _StatTile(label: 'Helpful', value: _helpful?.toString() ?? '—');
  }
}

class _GuestBody extends StatelessWidget {
  const _GuestBody();

  @override
  Widget build(BuildContext context) {
    // Both actions leave guest mode; AuthGate then shows the login screen.
    void leaveGuest() => context.read<SessionProvider>().exitGuestMode();

    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.explore_outlined,
              size: 56, color: AppColors.burgundy),
          const SizedBox(height: 16),
          const Text(
            'You are browsing as a guest',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.burgundy,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Guests can browse the map and reports, but cannot submit reports, '
            'confirm issues, or track contributions. Sign in to participate.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: leaveGuest,
            icon: const Icon(Icons.login),
            label: const Text('Sign In'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: leaveGuest,
            icon: const Icon(Icons.logout),
            label: const Text('Exit Guest Mode'),
          ),
        ],
      ),
    );
  }
}

class _MyReports extends StatelessWidget {
  const _MyReports({required this.reports, required this.uid});
  final ReportService reports;
  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Report>>(
      // uid-filtered query (requires reports(uid ASC, createdAt DESC) index).
      stream: reports.watchByUser(uid),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'Could not load your reports.\n${snapshot.error}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          );
        }
        final mine = snapshot.data ?? const [];
        if (mine.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'You haven\'t posted any reports yet.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          );
        }
        return ListView(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'My Reports',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.burgundy,
                ),
              ),
            ),
            ...mine.map((r) => ReportCard(report: r)),
          ],
        );
      },
    );
  }
}
