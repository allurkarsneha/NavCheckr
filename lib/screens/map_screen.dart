import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../services/report_service.dart';
import '../theme/app_colors.dart';
import '../widgets/report_card.dart';
import 'add_report_screen.dart';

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

/// The Map tab IS the Home screen. Its central placeholder is where the real
/// GoogleMap widget will be mounted once an API key is configured — the rest of
/// the screen (search, filters, nearby reports) stays the same.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  HomeFilter _filter = HomeFilter.all;

  void _soon(String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$what coming soon')));
  }

  void _openAddReport() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AddReportScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reports = context.read<ReportService>();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(
              onMenu: () => _soon('Menu'),
              onSearch: () => _soon('Search'),
              onNotifications: () => _soon('Notifications'),
            ),
            _FilterChips(
              selected: _filter,
              onSelect: (f) => setState(() => _filter = f),
            ),
            const _MapPlaceholder(),
            Expanded(
              child: _NearbyReports(
                stream: reports.watchRecent(),
                filter: _filter,
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAddReport,
        backgroundColor: AppColors.coral,
        tooltip: 'Add a report',
        child: const Icon(Icons.add, color: Colors.white),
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

class _MapPlaceholder extends StatelessWidget {
  const _MapPlaceholder();

  @override
  Widget build(BuildContext context) {
    // Fixed-height slot so swapping in a bounded GoogleMap later is trivial.
    return Container(
      height: 240,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.map_outlined, size: 44, color: AppColors.burgundy),
            SizedBox(height: 10),
            Text(
              'Google Map will appear here',
              style: TextStyle(
                color: AppColors.burgundy,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Add an API key to render the live map with report pins.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _NearbyReports extends StatelessWidget {
  const _NearbyReports({required this.stream, required this.filter});
  final Stream<List<Report>> stream;
  final HomeFilter filter;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Report>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _empty(
            Icons.error_outline,
            'Could not load reports',
            '${snapshot.error}',
          );
        }
        final all = snapshot.data ?? const <Report>[];
        final items =
            all.where((r) => filter.matches(r.category)).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'Nearby Reports',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.burgundy,
                ),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? _empty(
                      Icons.inbox_outlined,
                      all.isEmpty ? 'No reports yet' : 'Nothing for this filter',
                      all.isEmpty
                          ? 'Be the first — tap + to add a condition report.'
                          : 'Try a different category filter above.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: items.length,
                      itemBuilder: (_, i) => ReportCard(report: items[i]),
                    ),
            ),
          ],
        );
      },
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
