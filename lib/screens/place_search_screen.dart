import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../services/places_service.dart';
import '../theme/app_colors.dart';

/// Destination search screen. Reuses the Places Cloud Function via
/// [PlacesService] and returns the selected [PlaceResult] via Navigator.pop.
class PlaceSearchScreen extends StatefulWidget {
  const PlaceSearchScreen({super.key, this.placesService, this.bias});

  final PlacesService? placesService;

  /// Current user/map location used to bias search results toward the user.
  final LatLng? bias;

  @override
  State<PlaceSearchScreen> createState() => _PlaceSearchScreenState();
}

class _PlaceSearchScreenState extends State<PlaceSearchScreen> {
  late final PlacesService _places = widget.placesService ?? PlacesService();
  final _controller = TextEditingController();

  List<PlaceResult> _results = const [];
  bool _searching = false;
  String? _error;
  bool _searched = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _error = null;
      _searched = true;
    });
    try {
      final results = await _places.searchText(q, bias: widget.bias);
      if (mounted) setState(() => _results = results);
    } on PlacesException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Where do you want to go?')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Search destination, place, or address',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searching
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
                        onPressed: _search,
                      ),
              ),
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return _message(Icons.error_outline, _error!);
    }
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_searched) {
      return _message(
        Icons.travel_explore,
        'Search for a destination to preview a walking route.',
      );
    }
    if (_results.isEmpty) {
      return _message(Icons.search_off, 'No places found. Try another search.');
    }
    return ListView.separated(
      itemCount: _results.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final r = _results[i];
        return ListTile(
          leading: const Icon(Icons.place_outlined, color: AppColors.burgundy),
          title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: r.address.isEmpty
              ? null
              : Text(r.address, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.of(context).pop(r),
        );
      },
    );
  }

  Widget _message(IconData icon, String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: AppColors.burgundy),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
