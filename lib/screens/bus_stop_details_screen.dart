import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../models/report.dart';
import '../services/comfort_scorer.dart';
import '../services/experience_service.dart';
import '../services/report_service.dart';
import '../theme/app_colors.dart';
import '../widgets/experience_card.dart';
import '../widgets/report_card.dart';
import 'add_experience_screen.dart';
import 'add_report_screen.dart';
import 'experience_details_screen.dart';

/// Details for a selected/searched place treated as a bus stop. Shows nearby
/// reports and experiences plus a deterministic community-comfort summary.
class BusStopDetailsScreen extends StatefulWidget {
  const BusStopDetailsScreen({
    super.key,
    required this.name,
    required this.location,
    this.locationLabel,
    this.placeId,
  });

  final String name;
  final LatLng location;
  final String? locationLabel;
  final String? placeId;

  @override
  State<BusStopDetailsScreen> createState() => _BusStopDetailsScreenState();
}

class _BusStopDetailsScreenState extends State<BusStopDetailsScreen> {
  // "At this stop" radius (~0.35 km).
  static const double _radiusKm = 0.35;

  late Future<_BusStopData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_BusStopData> _load() async {
    final reports = context.read<ReportService>();
    final experiences = context.read<ExperienceService>();
    final results = await Future.wait([
      reports.fetchNearbyOnce(
        latitude: widget.location.latitude,
        longitude: widget.location.longitude,
        radiusKm: _radiusKm,
      ),
      experiences.fetchNearbyOnce(
        latitude: widget.location.latitude,
        longitude: widget.location.longitude,
        radiusKm: _radiusKm,
      ),
    ]);
    return _BusStopData(
      reports: results[0] as List<Report>,
      experiences: results[1] as List<Experience>,
    );
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _addExperience() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddExperienceScreen(
          initialLocation: widget.location,
          initialLabel: widget.locationLabel ?? widget.name,
          initialPlaceId: widget.placeId,
          initialType: ExperienceType.busStop,
        ),
      ),
    );
    if (added == true) _reload();
  }

  void _addReport() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddReportScreen(
          initialLocation: widget.location,
          initialPlaceLabel: widget.locationLabel ?? widget.name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bus Stop Check')),
      body: FutureBuilder<_BusStopData>(
        future: _future,
        builder: (context, snapshot) {
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _header()),
              if (snapshot.connectionState == ConnectionState.waiting)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (snapshot.hasError)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _ErrorState(
                      message: '${snapshot.error}', onRetry: _reload),
                )
              else
                ..._content(snapshot.data!),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _addReport,
                  icon: const Icon(Icons.report_gmailerrorred_outlined, size: 18),
                  label: const Text('Report an issue'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _addExperience,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add your experience'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.name,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary)),
          if ((widget.locationLabel ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(widget.locationLabel!,
                  style: const TextStyle(color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 12),
          Container(
            height: 160,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.divider),
            ),
            child: GoogleMap(
              initialCameraPosition:
                  CameraPosition(target: widget.location, zoom: 16),
              markers: {
                Marker(
                    markerId: const MarkerId('stop'), position: widget.location),
              },
              zoomControlsEnabled: false,
              myLocationButtonEnabled: false,
              liteModeEnabled: true,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(_BusStopData data) {
    final comfort = computeComfort(data.experiences, now: DateTime.now());
    final commonTags = _commonTags(data.experiences);

    return [
      SliverToBoxAdapter(child: _comfortCard(comfort)),
      if (commonTags.isNotEmpty)
        SliverToBoxAdapter(child: _commonTagsSection(commonTags)),
      SliverToBoxAdapter(
        child: _sectionHeader(
            'Recent experiences (${data.experiences.length})'),
      ),
      if (data.experiences.isEmpty)
        const SliverToBoxAdapter(
          child: _EmptyLine('No experiences shared here yet.'),
        )
      else
        SliverList.builder(
          itemCount: data.experiences.length,
          itemBuilder: (_, i) => ExperienceCard(
            experience: data.experiences[i],
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ExperienceDetailsScreen(
                    experience: data.experiences[i]),
              ),
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: _sectionHeader('Nearby reports (${data.reports.length})'),
      ),
      if (data.reports.isEmpty)
        const SliverToBoxAdapter(
          child: _EmptyLine('No reports near this stop.'),
        )
      else
        SliverList.builder(
          itemCount: data.reports.length,
          itemBuilder: (_, i) => ReportCard(report: data.reports[i]),
        ),
    ];
  }

  Widget _comfortCard(ComfortSummary c) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.label.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.label.color),
      ),
      child: Row(
        children: [
          Icon(Icons.emoji_people_outlined, color: c.label.color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Community comfort: ${c.label.label}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: c.label.color)),
                const SizedBox(height: 2),
                Text(c.explanation,
                    style: const TextStyle(color: AppColors.textPrimary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _commonTagsSection(List<MapEntry<String, int>> tags) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Common tags',
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: AppColors.burgundy)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: tags
                .map((e) => Chip(
                      label: Text(
                          '${ExperienceTag.labelFor(e.key)} · ${e.value}'),
                      backgroundColor: AppColors.surfaceAlt,
                      side: const BorderSide(color: AppColors.divider),
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Text(text,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.burgundy)),
      );

  List<MapEntry<String, int>> _commonTags(List<Experience> experiences) {
    final counts = <String, int>{};
    for (final e in experiences) {
      for (final t in e.tags) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(5).toList();
  }
}

class _BusStopData {
  const _BusStopData({required this.reports, required this.experiences});
  final List<Report> reports;
  final List<Experience> experiences;
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Text(text,
            style: const TextStyle(color: AppColors.textSecondary)),
      );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: AppColors.burgundy),
            const SizedBox(height: 12),
            Text('Could not load this stop.\n$message',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
