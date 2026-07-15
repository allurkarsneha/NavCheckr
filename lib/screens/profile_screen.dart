import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../services/auth_service.dart';
import '../services/report_service.dart';
import '../state/session.dart';
import '../theme/app_colors.dart';
import '../widgets/report_card.dart';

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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            color: AppColors.surfaceAlt,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: AppColors.burgundy,
                  child: Text(
                    isGuest
                        ? 'G'
                        : (user.displayName?.isNotEmpty == true
                                ? user.displayName![0]
                                : (user.email?[0] ?? '?'))
                            .toUpperCase(),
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
                        isGuest
                            ? 'Guest'
                            : (user.displayName?.isNotEmpty == true
                                ? user.displayName!
                                : 'NavCheckr user'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.burgundy,
                        ),
                      ),
                      Text(
                        isGuest ? 'Browsing only' : (user.email ?? ''),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: isGuest
                ? const _GuestBody()
                : _MyReports(reports: reports, uid: user.uid),
          ),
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
