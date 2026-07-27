import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../models/report.dart';
import '../services/experience_service.dart';
import '../services/location_service.dart';
import '../services/places_service.dart';
import '../services/report_service.dart';
import '../services/route_scorer.dart';
import '../services/route_service.dart';
import '../state/map_focus.dart';
import '../theme/app_colors.dart';
import '../widgets/rail_cards.dart';
import 'activity_screen.dart';
import 'experience_details_screen.dart';
import 'experience_feed_screen.dart';
import 'place_search_screen.dart';
import 'report_details_screen.dart';

/// The Map tab IS the Home screen: a live GoogleMap with report pins, an
/// optional walking-route preview, and two horizontal sections (Nearby Reports
/// and Nearby Experiences). Detailed filtering lives on the full feed screens.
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

  LatLng? _center; // user's current location, if permission granted
  bool _locationChecked = false;

  // Route preview state.
  PlaceResult? _destination;
  WalkingRoute? _route;
  RouteScore? _routeScore;
  bool _routeLoading = false;
  String? _routeError;

  // Last map-focus request handled (from "View on Map" / "Get Directions").
  int _handledFocusId = 0;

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

  Future<void> _openDestinationSearch() async {
    final result = await Navigator.of(context).push<PlaceResult>(
      MaterialPageRoute(builder: (_) => PlaceSearchScreen(bias: _center)),
    );
    if (result != null && mounted) {
      setState(() => _destination = result);
      _computeRoute();
    }
  }

  Future<void> _computeRoute() async {
    final dest = _destination;
    if (dest == null) return;
    if (_center == null) {
      setState(() {
        _routeError =
            'Route preview needs your current location. Enable location to '
            'preview a route.';
        _route = null;
        _routeScore = null;
        _routeLoading = false;
      });
      return;
    }

    setState(() {
      _routeLoading = true;
      _routeError = null;
      _route = null;
      _routeScore = null;
    });

    final origin = _center!;
    final destination = LatLng(dest.latitude, dest.longitude);
    final routeService = context.read<RouteService>();
    final reportService = context.read<ReportService>();

    try {
      final route = await routeService.computeWalkingRoute(
        origin: origin,
        destination: destination,
      );

      // Gather candidate reports around the route corridor for scoring.
      final midLat = (origin.latitude + destination.latitude) / 2;
      final midLng = (origin.longitude + destination.longitude) / 2;
      final halfKm = Geolocator.distanceBetween(
            origin.latitude,
            origin.longitude,
            destination.latitude,
            destination.longitude,
          ) /
          2000;
      final radiusKm = (halfKm + 0.5).clamp(nearbyRadiusKm, 20.0);
      final candidates = await reportService.fetchNearbyOnce(
        latitude: midLat,
        longitude: midLng,
        radiusKm: radiusKm,
      );

      final now = DateTime.now();
      final isNight = now.hour >= 19 || now.hour < 6;
      final score = scoreRoute(
        route: route.points,
        reports: candidates,
        now: now,
        isNight: isNight,
      );

      if (!mounted) return;
      setState(() {
        _route = route;
        _routeScore = score;
        _routeLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _routeError =
            e is RouteException ? e.message : 'Could not compute the route.';
        _routeLoading = false;
      });
    }
  }

  void _clearRoute() {
    setState(() {
      _destination = null;
      _route = null;
      _routeScore = null;
      _routeError = null;
      _routeLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reports = context.read<ReportService>();
    final focus = context.watch<MapFocusController>();

    // A "Get Directions" request from Report Details: build a route to it.
    if (focus.requestId != _handledFocusId) {
      _handledFocusId = focus.requestId;
      if (focus.mode == MapFocusMode.directions && focus.target != null) {
        final target = focus.target!;
        final title = focus.title;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _destination = PlaceResult(
              name: title ?? 'Report location',
              address: '',
              latitude: target.latitude,
              longitude: target.longitude,
            );
          });
          _computeRoute();
        });
      }
    }

    final nearbyMode = _center != null;

    final stream = nearbyMode
        ? reports.watchNearby(
            latitude: _center!.latitude,
            longitude: _center!.longitude,
            radiusKm: nearbyRadiusKm,
          )
        : reports.watchRecent();

    final destinationLatLng = _destination == null
        ? null
        : LatLng(_destination!.latitude, _destination!.longitude);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(
              // TODO: hamburger menu later opens settings/preferences/admin.
              onMenu: () => _soon('Menu'),
              onSearch: _openDestinationSearch,
              // TODO: notifications later use FCM.
              onNotifications: () => _soon('Notifications'),
            ),
            Expanded(
              child: !_locationChecked
                  ? const Center(child: CircularProgressIndicator())
                  : StreamBuilder<List<Report>>(
                      stream: stream,
                      builder: (context, snapshot) {
                        final loading = snapshot.connectionState ==
                            ConnectionState.waiting;
                        // Home shows ALL nearby reports (no category filter).
                        final all = snapshot.data ?? const <Report>[];

                        return Column(
                          children: [
                            _HomeMap(
                              center: _center,
                              reports: all,
                              routePoints: _route?.points ?? const [],
                              destination: destinationLatLng,
                              destinationTitle: _destination?.name,
                              // Only "View on Map" (focus mode) drops a focus
                              // marker; directions mode draws a route instead.
                              focusTarget: focus.mode == MapFocusMode.focus
                                  ? focus.target
                                  : null,
                              focusTitle: focus.mode == MapFocusMode.focus
                                  ? focus.title
                                  : null,
                              focusRequestId: focus.requestId,
                            ),
                            if (_destination != null)
                              _RouteSummaryCard(
                                loading: _routeLoading,
                                error: _routeError,
                                route: _route,
                                score: _routeScore,
                                destinationLabel: _destination!.label,
                                onRetry: _computeRoute,
                                onClear: _clearRoute,
                              ),
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.only(bottom: 96),
                                children: [
                                  _SectionHeader(
                                    title: 'Nearby Reports',
                                    subtitle:
                                        'Current conditions reported around you',
                                    onSeeAll: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const ActivityScreen(),
                                      ),
                                    ),
                                  ),
                                  _ReportsRail(
                                    loading: loading,
                                    error: snapshot.error,
                                    reports: all,
                                    hasAny: all.isNotEmpty,
                                  ),
                                  const SizedBox(height: 10),
                                  _SectionHeader(
                                    title: 'Nearby Experiences',
                                    subtitle: 'How people recently felt nearby',
                                    onSeeAll: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const ExperienceFeedScreen(),
                                      ),
                                    ),
                                  ),
                                  _ExperiencesRail(center: _center),
                                ],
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

/// Fixed-height live map with report markers, an optional route polyline +
/// destination marker, and optional focus-on-report behavior.
class _HomeMap extends StatefulWidget {
  const _HomeMap({
    required this.center,
    required this.reports,
    this.routePoints = const [],
    this.destination,
    this.destinationTitle,
    this.focusTarget,
    this.focusTitle,
    this.focusRequestId = 0,
  });

  final LatLng? center;
  final List<Report> reports;
  final List<LatLng> routePoints;
  final LatLng? destination;
  final String? destinationTitle;
  final LatLng? focusTarget;
  final String? focusTitle;
  final int focusRequestId;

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

  @override
  void didUpdateWidget(covariant _HomeMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.routePoints, oldWidget.routePoints) &&
        widget.routePoints.isNotEmpty) {
      _fitRoute();
    } else if (widget.focusRequestId != oldWidget.focusRequestId &&
        widget.focusTarget != null) {
      _goTo(widget.focusTarget!);
    }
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
    final markers = widget.reports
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

    if (widget.destination != null) {
      markers.add(Marker(
        markerId: const MarkerId('destination'),
        position: widget.destination!,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
        infoWindow: InfoWindow(title: widget.destinationTitle ?? 'Destination'),
      ));
    }
    if (widget.focusTarget != null) {
      markers.add(Marker(
        markerId: const MarkerId('focus'),
        position: widget.focusTarget!,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(title: widget.focusTitle ?? 'Report location'),
      ));
    }
    return markers;
  }

  Set<Polyline> _polylines() {
    if (widget.routePoints.isEmpty) return const {};
    return {
      Polyline(
        polylineId: const PolylineId('route'),
        points: widget.routePoints,
        color: AppColors.burgundy,
        width: 5,
      ),
    };
  }

  Future<void> _fitRoute() async {
    final pts = widget.routePoints;
    if (pts.isEmpty || _controller == null) return;
    var minLat = pts.first.latitude, maxLat = pts.first.latitude;
    var minLng = pts.first.longitude, maxLng = pts.first.longitude;
    for (final p in pts) {
      minLat = p.latitude < minLat ? p.latitude : minLat;
      maxLat = p.latitude > maxLat ? p.latitude : maxLat;
      minLng = p.longitude < minLng ? p.longitude : minLng;
      maxLng = p.longitude > maxLng ? p.longitude : maxLng;
    }
    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
    try {
      await _controller!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
    } catch (_) {
      // Bounds can fail if the map isn't laid out yet; ignore.
    }
  }

  Future<void> _goTo(LatLng target) async {
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(target, 16));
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
        onMapCreated: (c) {
          _controller = c;
          if (widget.routePoints.isNotEmpty) {
            _fitRoute();
          } else if (widget.focusTarget != null) {
            _goTo(widget.focusTarget!);
          }
        },
        markers: _markers(),
        polylines: _polylines(),
        myLocationEnabled: widget.center != null,
        myLocationButtonEnabled: widget.center != null,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
      ),
    );
  }
}

/// Summary card for a walking-route preview (distance, duration, safety score).
/// TODO(route-options): a future Route Options / Route Safety Comparison screen
/// will show multiple alternative routes; this single-route card stays for now.
class _RouteSummaryCard extends StatelessWidget {
  const _RouteSummaryCard({
    required this.loading,
    required this.error,
    required this.route,
    required this.score,
    required this.destinationLabel,
    required this.onRetry,
    required this.onClear,
  });

  final bool loading;
  final String? error;
  final WalkingRoute? route;
  final RouteScore? score;
  final String destinationLabel;
  final VoidCallback onRetry;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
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
              const Icon(Icons.flag, size: 18, color: AppColors.burgundy),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  destinationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              InkWell(
                onTap: onClear,
                child: const Icon(Icons.close, size: 20,
                    color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _body(),
        ],
      ),
    );
  }

  Widget _body() {
    if (loading) {
      return const Row(
        children: [
          SizedBox(
            height: 18,
            width: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 10),
          Text('Calculating walking route…',
              style: TextStyle(color: AppColors.textSecondary)),
        ],
      );
    }
    if (error != null) {
      return Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.unsafeText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(error!,
                style: const TextStyle(color: AppColors.textPrimary)),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      );
    }
    final r = route;
    final s = score;
    if (r == null || s == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.directions_walk,
                size: 16, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Text(
              '${r.miles.toStringAsFixed(1)} mi  •  ~${r.minutes} min walk',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 46,
              width: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: s.color.withValues(alpha: 0.16),
                shape: BoxShape.circle,
                border: Border.all(color: s.color, width: 2),
              ),
              child: Text(
                '${s.score}',
                style: TextStyle(
                  color: s.color,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.label,
                    style: TextStyle(
                      color: s.color,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.explanation,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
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

/// Header for a Home section: title + subtitle + "See all".
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.subtitle,
    required this.onSeeAll,
  });
  final String title;
  final String subtitle;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.burgundy,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onSeeAll, child: const Text('See all')),
        ],
      ),
    );
  }
}

const double _railHeight = 168;

/// Horizontal rail of nearby reports (current conditions).
class _ReportsRail extends StatelessWidget {
  const _ReportsRail({
    required this.loading,
    required this.error,
    required this.reports,
    required this.hasAny,
  });
  final bool loading;
  final Object? error;
  final List<Report> reports;
  final bool hasAny;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _railHeight,
      child: Builder(builder: (context) {
        if (loading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (error != null) {
          return _RailMessage(
              icon: Icons.error_outline, text: 'Could not load reports.');
        }
        if (reports.isEmpty) {
          return _RailMessage(
            icon: Icons.inbox_outlined,
            text: hasAny
                ? 'Nothing for this filter.'
                : 'No reports nearby yet.',
          );
        }
        return ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: reports.length,
          itemBuilder: (_, i) => ReportRailCard(
            report: reports[i],
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => ReportDetailsScreen(report: reports[i])),
            ),
          ),
        );
      }),
    );
  }
}

/// Horizontal rail of nearby experiences (how people felt).
class _ExperiencesRail extends StatelessWidget {
  const _ExperiencesRail({required this.center});
  final LatLng? center;

  @override
  Widget build(BuildContext context) {
    final service = context.read<ExperienceService>();
    final stream = center != null
        ? service.watchNearby(
            latitude: center!.latitude,
            longitude: center!.longitude,
            radiusKm: _MapScreenState.nearbyRadiusKm,
          )
        : service.watchRecent();

    return SizedBox(
      height: _railHeight,
      child: StreamBuilder<List<Experience>>(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _RailMessage(
                icon: Icons.error_outline,
                text: 'Could not load experiences.');
          }
          final items = snapshot.data ?? const <Experience>[];
          if (items.isEmpty) {
            return _RailMessage(
              icon: Icons.mood_outlined,
              text: 'No experiences shared nearby yet.',
            );
          }
          return ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: items.length,
            itemBuilder: (_, i) => ExperienceRailCard(
              experience: items[i],
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) =>
                        ExperienceDetailsScreen(experience: items[i])),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RailMessage extends StatelessWidget {
  const _RailMessage({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.burgundy),
            const SizedBox(height: 8),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

