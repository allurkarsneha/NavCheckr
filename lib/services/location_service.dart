import 'package:geolocator/geolocator.dart';

/// Result of a location request so callers can show the right message.
enum LocationStatus { success, serviceDisabled, denied, deniedForever, error }

class LocationResult {
  final LocationStatus status;
  final Position? position;
  const LocationResult(this.status, [this.position]);

  bool get ok => status == LocationStatus.success && position != null;

  String get message {
    switch (status) {
      case LocationStatus.success:
        return 'Location found.';
      case LocationStatus.serviceDisabled:
        return 'Location services are off. Turn them on to use your location.';
      case LocationStatus.denied:
        return 'Location permission denied.';
      case LocationStatus.deniedForever:
        return 'Location permission is permanently denied. Enable it in Settings.';
      case LocationStatus.error:
        return 'Could not get your location.';
    }
  }
}

/// Thin wrapper over geolocator for permission handling + current position.
class LocationService {
  Future<LocationResult> getCurrentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult(LocationStatus.serviceDisabled);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return const LocationResult(LocationStatus.denied);
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocationResult(LocationStatus.deniedForever);
      }
      final pos = await Geolocator.getCurrentPosition();
      return LocationResult(LocationStatus.success, pos);
    } catch (_) {
      return const LocationResult(LocationStatus.error);
    }
  }
}
