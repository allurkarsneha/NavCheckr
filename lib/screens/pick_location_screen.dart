import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../services/places_service.dart';
import '../theme/app_colors.dart';

/// A location chosen in the picker: coordinates plus an optional place label
/// (present when chosen via search, null when tapped manually / current loc).
class PickedLocation {
  final LatLng latLng;
  final String? label;
  const PickedLocation(this.latLng, {this.label});
}

/// Full-screen map to choose a report location: search a place/bus stop/
/// address, or tap the map to drop a pin. Returns a [PickedLocation] or null.
/// Tapping works even if map tiles are blank (e.g. before a Maps key is set).
class PickLocationScreen extends StatefulWidget {
  const PickLocationScreen({super.key, this.initial, this.placesService});

  final LatLng? initial;
  final PlacesService? placesService;

  @override
  State<PickLocationScreen> createState() => _PickLocationScreenState();
}

class _PickLocationScreenState extends State<PickLocationScreen> {
  // Fallback camera target (Santa Clara) when no initial point is provided.
  static const _fallback = LatLng(37.3496, -121.9390);

  late final PlacesService _places = widget.placesService ?? PlacesService();
  final _searchController = TextEditingController();

  GoogleMapController? _controller;
  LatLng? _picked;
  String? _label;

  List<PlaceResult> _results = const [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _picked = widget.initial;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _searching = true);
    try {
      final results = await _places.searchText(query, bias: _picked ?? widget.initial);
      if (!mounted) return;
      setState(() => _results = results);
      if (results.isEmpty) {
        _snack('No places found. Tap the map to select manually.');
      }
    } on PlacesException catch (e) {
      if (mounted) _snack(e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _selectResult(PlaceResult r) async {
    final ll = LatLng(r.latitude, r.longitude);
    FocusScope.of(context).unfocus();
    setState(() {
      _picked = ll;
      _label = r.label;
      _results = const [];
    });
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(ll, 16));
  }

  void _onMapTap(LatLng latLng) {
    // Manual selection has no place label.
    setState(() {
      _picked = latLng;
      _label = null;
      _results = const [];
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.initial ?? _fallback;
    return Scaffold(
      appBar: AppBar(title: const Text('Choose location')),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: start, zoom: 15),
            onMapCreated: (c) => _controller = c,
            onTap: _onMapTap,
            markers: _picked == null
                ? const {}
                : {
                    Marker(
                      markerId: const MarkerId('picked'),
                      position: _picked!,
                    ),
                  },
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Column(
              children: [
                _SearchBar(
                  controller: _searchController,
                  searching: _searching,
                  onSubmit: _search,
                ),
                if (_results.isNotEmpty)
                  _ResultsList(results: _results, onTap: _selectResult),
                const SizedBox(height: 8),
                _StatusCard(picked: _picked, label: _label),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          8 + MediaQuery.of(context).padding.bottom,
        ),
        child: ElevatedButton(
          onPressed: _picked == null
              ? null
              : () => Navigator.of(context)
                  .pop(PickedLocation(_picked!, label: _label)),
          child: const Text('Use this location'),
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.searching,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final bool searching;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      child: TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => onSubmit(),
        decoration: InputDecoration(
          hintText: 'Search place, bus stop, or address',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: searching
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: onSubmit,
                ),
        ),
      ),
    );
  }
}

class _ResultsList extends StatelessWidget {
  const _ResultsList({required this.results, required this.onTap});

  final List<PlaceResult> results;
  final ValueChanged<PlaceResult> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxHeight: 260),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        itemCount: results.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final r = results[i];
          return ListTile(
            leading: const Icon(Icons.place_outlined,
                color: AppColors.burgundy),
            title: Text(r.name,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: r.address.isEmpty
                ? null
                : Text(r.address,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => onTap(r),
          );
        },
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.picked, required this.label});

  final LatLng? picked;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        children: [
          Icon(
            picked == null ? Icons.touch_app_outlined : Icons.location_on,
            color: picked == null ? AppColors.burgundy : AppColors.safe,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              picked == null
                  ? 'Search above, or tap the map to drop a pin.'
                  : (label ??
                      'Pin set: ${picked!.latitude.toStringAsFixed(5)}, '
                          '${picked!.longitude.toStringAsFixed(5)}'),
              style: const TextStyle(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
