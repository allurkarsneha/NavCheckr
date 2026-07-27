import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../models/report.dart' show TimeOfDay4;
import '../services/experience_service.dart';
import '../services/location_service.dart';
import '../services/places_service.dart';
import '../theme/app_colors.dart';
import '../widgets/experience_card.dart';
import 'add_experience_screen.dart';
import 'bus_stop_details_screen.dart';
import 'experience_details_screen.dart';
import 'place_search_screen.dart';

/// Community experiences near the user (or recent when location is off), with
/// filters. Reachable from the Activity tab.
class ExperienceFeedScreen extends StatefulWidget {
  const ExperienceFeedScreen({super.key});

  @override
  State<ExperienceFeedScreen> createState() => _ExperienceFeedScreenState();
}

class _ExperienceFeedScreenState extends State<ExperienceFeedScreen> {
  static const double _radiusMiles = 3;
  static const double _radiusKm = _radiusMiles * 1.60934;

  LatLng? _center;
  bool _locationChecked = false;

  // Client-side filters (avoid composite indexes).
  ExperienceType? _fType;
  Feeling? _fFeeling;
  TimeOfDay4? _fTime;
  bool _fWithPhotos = false;

  @override
  void initState() {
    super.initState();
    _initLocation();
  }

  Future<void> _initLocation() async {
    final r = await LocationService().getCurrentPosition();
    if (!mounted) return;
    setState(() {
      if (r.ok) {
        _center = LatLng(r.position!.latitude, r.position!.longitude);
      }
      _locationChecked = true;
    });
  }

  int get _activeFilterCount =>
      (_fType != null ? 1 : 0) +
      (_fFeeling != null ? 1 : 0) +
      (_fTime != null ? 1 : 0) +
      (_fWithPhotos ? 1 : 0);

  List<Experience> _applyFilters(List<Experience> items) {
    return items.where((e) {
      if (_fType != null && e.experienceType != _fType) return false;
      if (_fFeeling != null && e.feeling != _fFeeling) return false;
      if (_fTime != null && e.timeOfDay != _fTime) return false;
      if (_fWithPhotos && !e.hasPhotos) return false;
      return true;
    }).toList();
  }

  Future<void> _openFilters() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void refresh() {
            setSheet(() {});
            setState(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Text('Filters',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.burgundy)),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          _fType = null;
                          _fFeeling = null;
                          _fTime = null;
                          _fWithPhotos = false;
                          refresh();
                        },
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                  const _FilterLabel('Experience type'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ExperienceType.values.map((t) {
                      return ChoiceChip(
                        label: Text(t.label),
                        selected: _fType == t,
                        onSelected: (_) {
                          _fType = _fType == t ? null : t;
                          refresh();
                        },
                      );
                    }).toList(),
                  ),
                  const _FilterLabel('Feeling'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: Feeling.values.map((f) {
                      return ChoiceChip(
                        label: Text(f.label),
                        selected: _fFeeling == f,
                        onSelected: (_) {
                          _fFeeling = _fFeeling == f ? null : f;
                          refresh();
                        },
                      );
                    }).toList(),
                  ),
                  const _FilterLabel('Time of day'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: TimeOfDay4.values.map((t) {
                      return ChoiceChip(
                        label: Text(t.label),
                        selected: _fTime == t,
                        onSelected: (_) {
                          _fTime = _fTime == t ? null : t;
                          refresh();
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _fWithPhotos,
                    activeThumbColor: AppColors.burgundy,
                    onChanged: (v) {
                      _fWithPhotos = v;
                      refresh();
                    },
                    title: const Text('With photos only'),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _busStopCheck() async {
    final result = await Navigator.of(context).push<PlaceResult>(
      MaterialPageRoute(builder: (_) => PlaceSearchScreen(bias: _center)),
    );
    if (result != null && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BusStopDetailsScreen(
            name: result.name,
            location: LatLng(result.latitude, result.longitude),
            locationLabel: result.label,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.read<ExperienceService>();
    final nearbyMode = _center != null;
    final stream = nearbyMode
        ? service.watchNearby(
            latitude: _center!.latitude,
            longitude: _center!.longitude,
            radiusKm: _radiusKm,
          )
        : service.watchRecent();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Experiences'),
        actions: [
          IconButton(
            tooltip: 'Check a bus stop',
            icon: const Icon(Icons.directions_bus_outlined),
            onPressed: _busStopCheck,
          ),
          IconButton(
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _activeFilterCount > 0,
              label: Text('$_activeFilterCount'),
              child: const Icon(Icons.tune),
            ),
            onPressed: _openFilters,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.coral,
        foregroundColor: Colors.white,
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AddExperienceScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Add experience'),
      ),
      body: !_locationChecked
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: [
                      Text(
                        nearbyMode
                            ? 'Within ${_radiusMiles.toStringAsFixed(0)} miles'
                            : 'Recent experiences',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: StreamBuilder<List<Experience>>(
                    stream: stream,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return _Message(
                          icon: Icons.error_outline,
                          title: 'Could not load experiences',
                          body: '${snapshot.error}',
                          onRetry: () => setState(() {}),
                        );
                      }
                      final all = snapshot.data ?? const <Experience>[];
                      final items = _applyFilters(all);
                      if (items.isEmpty) {
                        return _Message(
                          icon: Icons.inbox_outlined,
                          title: all.isEmpty
                              ? 'No experiences yet'
                              : 'Nothing matches your filters',
                          body: all.isEmpty
                              ? 'Be the first — tap "Add experience".'
                              : 'Try adjusting or resetting the filters.',
                          onRetry: _activeFilterCount > 0
                              ? () => setState(() {
                                    _fType = null;
                                    _fFeeling = null;
                                    _fTime = null;
                                    _fWithPhotos = false;
                                  })
                              : null,
                          retryLabel: 'Reset filters',
                        );
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96, top: 4),
                        itemCount: items.length,
                        itemBuilder: (_, i) => ExperienceCard(
                          experience: items[i],
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ExperienceDetailsScreen(
                                experience: items[i],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(text,
            style: const TextStyle(
                fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
      );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.onRetry,
    this.retryLabel = 'Retry',
  });
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onRetry;
  final String retryLabel;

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
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onRetry, child: Text(retryLabel)),
            ],
          ],
        ),
      ),
    );
  }
}
