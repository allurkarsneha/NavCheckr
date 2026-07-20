import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/confirmation.dart';
import '../models/report.dart';
import '../services/report_service.dart';
import '../state/map_focus.dart';
import '../theme/app_colors.dart';

/// Full detail view for a single report, with community confirm actions.
class ReportDetailsScreen extends StatelessWidget {
  const ReportDetailsScreen({super.key, required this.report});

  final Report report;

  bool get _isGuest => FirebaseAuth.instance.currentUser == null;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  @override
  Widget build(BuildContext context) {
    final service = context.read<ReportService>();
    final accent =
        report.category.isPositive ? AppColors.safe : report.severity.color;
    final isOwner = _uid != null && _uid == report.uid;

    return Scaffold(
      appBar: AppBar(title: const Text('Report Details')),
      body: StreamBuilder<List<Confirmation>>(
        stream: service.watchConfirmations(report.id),
        builder: (context, snapshot) {
          final confirmations = snapshot.data ?? const <Confirmation>[];
          final counts = <ConfirmationType, int>{
            for (final t in ConfirmationType.values)
              t: confirmations.where((c) => c.type == t).length,
          };
          final mine = <ConfirmationType>{
            for (final c in confirmations)
              if (_uid != null && c.uid == _uid) c.type,
          };

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              const _PhotoPlaceholder(),
              const SizedBox(height: 16),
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
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(report.category.icon, color: accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                report.title,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                report.category.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _Chip(
                          icon: report.category.isPositive
                              ? Icons.check_circle_outline
                              : Icons.priority_high,
                          label: report.category.isPositive
                              ? 'Positive'
                              : '${report.severity.label} severity',
                          color: accent,
                        ),
                        _Chip(
                          icon: Icons.schedule,
                          label: 'Noticed: ${report.timeOfDay.label}',
                          color: AppColors.textSecondary,
                        ),
                        _Chip(
                          icon: report.status == ReportStatus.resolved
                              ? Icons.task_alt
                              : Icons.circle_notifications_outlined,
                          label: report.status == ReportStatus.resolved
                              ? 'Resolved'
                              : 'Active',
                          color: report.status == ReportStatus.resolved
                              ? AppColors.safe
                              : AppColors.caution,
                        ),
                        if (report.anonymous)
                          const _Chip(
                            icon: Icons.visibility_off_outlined,
                            label: 'Anonymous',
                            color: AppColors.textSecondary,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _LocationSection(report: report),
                    if (report.createdAt != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Reported ${DateFormat.yMMMd().add_jm().format(report.createdAt!.toLocal())}',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const _SectionLabel('Description'),
              const SizedBox(height: 6),
              Text(
                report.description.isEmpty
                    ? 'No description provided.'
                    : report.description,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              // TODO(add-experience): add an "Add Your Experience" CTA here and
              // a full Add Experience flow (feeling / time-of-day / tags) later.
              // TODO(bus-stop-details): link to a Bus Stop Details screen when
              // the report is at a transit stop, per the approved mockup.
              const _SectionLabel('Community input'),
              const SizedBox(height: 4),
              const Text(
                'Counts reflect real community confirmations.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              if (isOwner) ...[
                const _OwnerNote(),
                const SizedBox(height: 12),
                _CountsReadOnly(counts: counts),
              ] else if (_isGuest)
                const _GuestPrompt()
              else
                _Actions(
                  counts: counts,
                  mine: mine,
                  onConfirm: (t) => _confirm(context, service, t),
                ),
              // Owners can only view for now — no confirm or abuse actions.
              if (!isOwner) ...[
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: () => _reportAbuse(context, service),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.unsafeText,
                    side: const BorderSide(color: AppColors.unsafeText),
                  ),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Report abuse'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirm(
    BuildContext context,
    ReportService service,
    ConfirmationType type,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await service.addConfirmation(report.id, type);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(result == ConfirmResult.alreadyDone
              ? 'You already marked "${type.label}".'
              : 'Thanks — marked "${type.label}".'),
        ));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Could not submit: $e')));
    }
  }

  Future<void> _reportAbuse(
    BuildContext context,
    ReportService service,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (_isGuest) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Sign in to report abuse.')),
      );
      return;
    }
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _AbuseDialog(),
    );
    if (reason == null) return;
    try {
      await service.flagReport(reportId: report.id, reason: reason);
      messenger.showSnackBar(const SnackBar(
        content: Text('Report flagged for moderation. Thank you.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not flag: $e')));
    }
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.counts,
    required this.mine,
    required this.onConfirm,
  });

  final Map<ConfirmationType, int> counts;
  final Set<ConfirmationType> mine;
  final ValueChanged<ConfirmationType> onConfirm;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: ConfirmationType.values.map((t) {
        final active = mine.contains(t);
        return OutlinedButton.icon(
          onPressed: () => onConfirm(t),
          style: OutlinedButton.styleFrom(
            foregroundColor: t.color,
            backgroundColor:
                active ? t.color.withValues(alpha: 0.12) : Colors.transparent,
            side: BorderSide(
              color: t.color,
              width: active ? 2 : 1,
            ),
            minimumSize: const Size(0, 44),
          ),
          icon: Icon(active ? Icons.check : t.icon, size: 18),
          label: Text('${t.label} · ${counts[t] ?? 0}'),
        );
      }).toList(),
    );
  }
}

/// Shown to the report's author. Owners can view details and community
/// confirmations but cannot confirm, flag, edit, or resolve their own report.
class _OwnerNote extends StatelessWidget {
  const _OwnerNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.burgundy.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        children: [
          Icon(Icons.person_outline, color: AppColors.burgundy),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Created by you. You can view how the community responds below.',
              style: TextStyle(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Read-only tally of community confirmations (used for the owner view).
class _CountsReadOnly extends StatelessWidget {
  const _CountsReadOnly({required this.counts});
  final Map<ConfirmationType, int> counts;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: ConfirmationType.values.map((t) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: t.color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(t.icon, size: 18, color: t.color),
              const SizedBox(width: 6),
              Text(
                '${t.label} · ${counts[t] ?? 0}',
                style: TextStyle(color: t.color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _GuestPrompt extends StatelessWidget {
  const _GuestPrompt();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.caution.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: AppColors.caution),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sign in to confirm reports (Still happening / Resolved / '
              'Helpful). Guests can view but not confirm.',
              style: TextStyle(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _AbuseDialog extends StatefulWidget {
  const _AbuseDialog();

  @override
  State<_AbuseDialog> createState() => _AbuseDialogState();
}

class _AbuseDialogState extends State<_AbuseDialog> {
  static const _reasons = [
    'Targets or identifies a person',
    'Inappropriate content',
    'Spam or duplicate',
    'Other',
  ];
  String _reason = _reasons.first;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Report abuse'),
      content: RadioGroup<String>(
        groupValue: _reason,
        onChanged: (v) => setState(() => _reason = v!),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: _reasons
              .map((r) => RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: r,
                    title: Text(r),
                  ))
              .toList(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _reason),
          child: const Text('Submit flag'),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: AppColors.burgundy,
      ),
    );
  }
}

/// Placeholder banner where report photos will appear.
/// TODO(photo-support): show real photos here once Firebase Storage photo
/// upload is added to Add Report. No fake images and no upload in this step.
class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_camera_outlined,
                size: 34, color: AppColors.burgundy),
            SizedBox(height: 8),
            Text(
              'Photos coming soon',
              style: TextStyle(
                color: AppColors.burgundy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Location line + map actions. Shows action buttons only when the report has
/// real coordinates. Coordinates are shown only when there is no place label.
class _LocationSection extends StatelessWidget {
  const _LocationSection({required this.report});
  final Report report;

  bool get _hasCoords => report.latitude != null && report.longitude != null;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.place_outlined,
                size: 16, color: AppColors.burgundy),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                report.locationText,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        if (_hasCoords && (report.placeLabel ?? '').trim().isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 22, top: 2),
            child: Text(
              '${report.latitude!.toStringAsFixed(5)}, '
              '${report.longitude!.toStringAsFixed(5)}',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
        if (_hasCoords) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _viewOnMap(context),
                style: _actionStyle,
                icon: const Icon(Icons.map_outlined, size: 16),
                label: const Text('View on NavCheckr Map'),
              ),
              OutlinedButton.icon(
                onPressed: () => _openInGoogleMaps(context),
                style: _actionStyle,
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Open in Google Maps'),
              ),
              OutlinedButton.icon(
                onPressed: () => _getDirections(context),
                style: _actionStyle,
                icon: const Icon(Icons.directions_walk, size: 16),
                label: const Text('Get Directions'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  ButtonStyle get _actionStyle => OutlinedButton.styleFrom(
        foregroundColor: AppColors.burgundy,
        side: const BorderSide(color: AppColors.burgundy),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      );

  void _viewOnMap(BuildContext context) {
    // Focus only — no directions. Pop just this screen so the previous tab's
    // navigation stack stays intact; MainShell switches to the Map tab.
    // TODO: also programmatically select/open the report's marker info window.
    context.read<MapFocusController>().requestFocus(
          LatLng(report.latitude!, report.longitude!),
          title: report.title,
        );
    Navigator.of(context).pop();
  }

  void _getDirections(BuildContext context) {
    // In-app NavCheckr route preview from current location — NOT external Maps.
    context.read<MapFocusController>().requestDirections(
          LatLng(report.latitude!, report.longitude!),
          title: report.title,
        );
    Navigator.of(context).pop();
  }

  Future<void> _openInGoogleMaps(BuildContext context) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1'
      '&query=${report.latitude},${report.longitude}',
    );
    await _launch(context, uri);
  }

  Future<void> _launch(BuildContext context, Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
