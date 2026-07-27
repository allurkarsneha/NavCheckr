import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../screens/pick_location_screen.dart';
import '../screens/place_search_screen.dart';
import '../services/location_service.dart';
import '../services/places_service.dart';
import '../theme/app_colors.dart';

/// A chosen location: coordinates + an optional human-readable label.
class LocationSelection {
  final LatLng latLng;
  final String? label;
  const LocationSelection(this.latLng, this.label);
}

/// Reusable location picker used by Add Experience (and any future form).
/// Reuses the existing current-location / map-pick / place-search mechanisms.
class LocationField extends StatefulWidget {
  const LocationField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final LocationSelection? value;
  final ValueChanged<LocationSelection> onChanged;

  @override
  State<LocationField> createState() => _LocationFieldState();
}

class _LocationFieldState extends State<LocationField> {
  LatLng? _deviceLocation;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    _resolveDevice();
  }

  Future<void> _resolveDevice() async {
    final r = await LocationService().getCurrentPosition();
    if (!mounted || !r.ok) return;
    setState(() =>
        _deviceLocation = LatLng(r.position!.latitude, r.position!.longitude));
  }

  LatLng? get _bias => widget.value?.latLng ?? _deviceLocation;

  Future<void> _useCurrent() async {
    setState(() => _locating = true);
    final r = await LocationService().getCurrentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (r.ok) {
      widget.onChanged(
        LocationSelection(
          LatLng(r.position!.latitude, r.position!.longitude),
          null,
        ),
      );
    } else {
      _snack(r.message);
    }
  }

  Future<void> _chooseOnMap() async {
    final picked = await Navigator.of(context).push<PickedLocation>(
      MaterialPageRoute(
        builder: (_) => PickLocationScreen(initial: _bias),
      ),
    );
    if (picked != null && mounted) {
      widget.onChanged(LocationSelection(picked.latLng, picked.label));
    }
  }

  Future<void> _search() async {
    final result = await Navigator.of(context).push<PlaceResult>(
      MaterialPageRoute(builder: (_) => PlaceSearchScreen(bias: _bias)),
    );
    if (result != null && mounted) {
      widget.onChanged(
        LocationSelection(
          LatLng(result.latitude, result.longitude),
          result.label,
        ),
      );
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final has = v != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: has
                ? AppColors.safe.withValues(alpha: 0.12)
                : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: has ? AppColors.safe : AppColors.divider),
          ),
          child: Row(
            children: [
              Icon(
                has ? Icons.location_on : Icons.location_off_outlined,
                color: has ? AppColors.safe : AppColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  !has
                      ? 'No location selected yet.'
                      : (v.label ??
                          'Location set: '
                              '${v.latLng.latitude.toStringAsFixed(5)}, '
                              '${v.latLng.longitude.toStringAsFixed(5)}'),
                  style: const TextStyle(color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _locating ? null : _useCurrent,
                icon: _locating
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location, size: 18),
                label: const Text('Current'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _search,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Search'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _chooseOnMap,
                icon: const Icon(Icons.map_outlined, size: 18),
                label: const Text('Map'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
