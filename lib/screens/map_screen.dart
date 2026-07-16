import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../services/location_service.dart';
import '../services/report_service.dart';
import '../theme/app_colors.dart';
import '../widgets/report_card.dart';
import 'report_details_screen.dart';

/// Home filter chips shown above the map. Each maps to a set of categories.
enum HomeFilter {
  all('All'),
  safety('Safety'),
  lighting('Lighting'),
  accessibility('Accessibility'),
  busStops('Bus Stops');

  const HomeFilter(this.label);
  final String label;

  bool matches(ReportCategory c) {
    switch (this) {
      case HomeFilter.all:
        return true;
      case HomeFilter.safety:
        return c == ReportCategory.unsafeWaitingArea ||
            c == ReportCategory.dangerousCrossing ||
            c == ReportCategory.positiveSafeArea;
      case HomeFilter.lighting:
        return c == ReportCategory.poorLighting || c == ReportCategory.wellLit;
      case HomeFilter.accessibility:
        return c == ReportCategory.accessibilityIssue ||
            c == ReportCategory.brokenPavement ||
            c == ReportCategory.blockedSidewalk;
      case HomeFilter.busStops:
        return c == ReportCategory.isolatedBusStop;
    }
  }
}

/// The Map tab IS the Home screen: a live GoogleMap with report pins on top,
/// and a filterable "Nearby Reports" list below.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  // U.S.-focused: show miles in the UI, convert to km for the geohash query.
  static const double nearbyRadiusMiles = 3.0;
  static const double nearbyRadiusKm = nearbyRadiusMiles * 1.60934;

  // TODO(notifications): future FCM logic (not implemented yet):
  //  - notify nearby users for high-severity reports within their radius
  //  - notify a report's creator when others confirm or mark it resolved
  //  - user notification preferences: 1 mile / 3 miles / 5 miles,
  //    high-severity only, night alerts, accessibility alerts

  HomeFilter _filter = HomeFilter.all;
  LatLng? _center; // user's current location, if permission granted
  bool _locationChecked = false;

  @override
  void initState() {
    super.initState();
    _initLocation();
  }

  Future<void> _initLocation() async {
    final result = await LocationService().getCurrentPosition();
    if (!mounted) return;
    setState(() {
      if (result.ok) {
        _center = LatLng(result.position!.latitude, result.position!.longitude);
      }
      _locationChecked = true;
    });
  }

  void _soon(String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$what coming soon')));
  }

  @override
  Widget build(BuildContext context) {
    final reports = context.read<ReportService>();
    final nearbyMode = _center != null;

    // Nearby (within radius) when we have a location; otherwise recent reports.
    final stream = nearbyMode
        ? reports.watchNearby(
            latitude: _center!.latitude,
            longitude: _center!.longitude,
            radiusKm: nearbyRadiusKm,
          )
        : reports.watchRecent();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(
              // TODO: hamburger menu later opens settings/preferences/admin.
              onMenu: () => _soon('Menu'),
              // TODO: search later becomes destination/place search.
              onSearch: () => _soon('Search'),
              // TODO: notifications later use FCM.
              onNotifications: () => _soon('Notifications'),
            ),
            _FilterChips(
              selected: _filter,
              onSelect: (f) => setState(() => _filter = f),
            ),
            Expanded(
              child: !_locationChecked
                  ? const Center(child: CircularProgressIndicator())
                  : StreamBuilder<List<Report>>(
                      stream: stream,
                      builder: (context, snapshot) {
                        final loading = snapshot.connectionState ==
                            ConnectionState.waiting;
                        final all = snapshot.data ?? const <Report>[];
                        final filtered = all
                            .where((r) => _filter.matches(r.category))
                            .toList();

                        return Column(
                          children: [
                            _HomeMap(center: _center, reports: filtered),
                            Expanded(
                              child: _NearbyList(
                                subtitle: nearbyMode
                                    ? 'Within ${nearbyRadiusMiles.toStringAsFixed(0)} miles'
                                    : 'Recent reports',
                                loading: loading,
                                error: snapshot.error,
                                hasAny: all.isNotEmpty,
                                filtered: filtered,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      // No FAB here: the bottom-nav center button is the single Add Report entry.
    );
  }
}

/// Fixed-height live map with report markers, centered on the user's location
/// (passed in from the parent, which already resolved the permission).
class _HomeMap extends StatefulWidget {
  const _HomeMap({required this.center, required this.reports});
  final LatLng? center;
  final List<Report> reports;

  @override
  State<_HomeMap> createState() => _HomeMapState();
}

class _HomeMapState extends State<_HomeMap> {
  static const _fallback = LatLng(37.3496, -121.9390); // Santa Clara
  GoogleMapController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  double _hue(Report r) {
    if (r.category.isPositive) return BitmapDescriptor.hueGreen;
    switch (r.severity) {
      case Severity.high:
        return BitmapDescriptor.hueRed;
      case Severity.medium:
        return BitmapDescriptor.hueOrange;
      case Severity.low:
        return BitmapDescriptor.hueYellow;
    }
  }

  Set<Marker> _markers() {
    return widget.reports
        .where((r) => r.latitude != null && r.longitude != null)
        .map(
          (r) => Marker(
            markerId: MarkerId(r.id),
            position: LatLng(r.latitude!, r.longitude!),
            icon: BitmapDescriptor.defaultMarkerWithHue(_hue(r)),
            infoWindow: InfoWindow(title: r.title, snippet: r.category.label),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ReportDetailsScreen(report: r),
              ),
            ),
          ),
        )
        .toSet();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 240,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: GoogleMap(
        initialCameraPosition: CameraPosition(
          target: widget.center ?? _fallback,
          zoom: 14,
        ),
        onMapCreated: (c) => _controller = c,
        markers: _markers(),
        myLocationEnabled: widget.center != null,
        myLocationButtonEnabled: widget.center != null,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.onMenu,
    required this.onSearch,
    required this.onNotifications,
  });
  final VoidCallback onMenu;
  final VoidCallback onSearch;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: onMenu,
            icon: const Icon(Icons.menu, color: AppColors.burgundy),
          ),
          Expanded(
            child: InkWell(
              onTap: onSearch,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.divider),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.search, color: AppColors.textSecondary),
                    SizedBox(width: 8),
                    Text(
                      'Where do you want to go?',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onNotifications,
            icon: const Icon(Icons.notifications_none,
                color: AppColors.burgundy),
          ),
        ],
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.onSelect});
  final HomeFilter selected;
  final ValueChanged<HomeFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: HomeFilter.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final f = HomeFilter.values[i];
          final isSelected = f == selected;
          return ChoiceChip(
            label: Text(f.label),
            selected: isSelected,
            onSelected: (_) => onSelect(f),
            selectedColor: AppColors.burgundy.withValues(alpha: 0.14),
            labelStyle: TextStyle(
              color: isSelected ? AppColors.burgundy : AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
            side: BorderSide(
              color: isSelected ? AppColors.burgundy : AppColors.divider,
            ),
          );
        },
      ),
    );
  }
}

class _NearbyList extends StatelessWidget {
  const _NearbyList({
    required this.subtitle,
    required this.loading,
    required this.error,
    required this.hasAny,
    required this.filtered,
  });

  final String subtitle;
  final bool loading;
  final Object? error;
  final bool hasAny;
  final List<Report> filtered;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text(
                'Nearby Reports',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.burgundy,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _body(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return _empty(Icons.error_outline, 'Could not load reports', '$error');
    }
    if (filtered.isEmpty) {
      return _empty(
        Icons.inbox_outlined,
        hasAny ? 'Nothing for this filter' : 'No reports yet',
        hasAny
            ? 'Try a different category filter above.'
            : 'Be the first — tap + to add a condition report.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: filtered.length,
      itemBuilder: (_, i) => ReportCard(report: filtered[i]),
    );
  }

  Widget _empty(IconData icon, String title, String body) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: AppColors.burgundy),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.burgundy,
              ),
            ),
            const SizedBox(height: 6),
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
