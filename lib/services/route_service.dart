import 'package:cloud_functions/cloud_functions.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../utils/polyline_codec.dart';

/// A computed walking route.
class WalkingRoute {
  final List<LatLng> points;
  final int distanceMeters;
  final int durationSeconds;

  const WalkingRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });

  double get miles => distanceMeters / 1609.34;
  int get minutes => (durationSeconds / 60).round();
}

class RouteException implements Exception {
  final String message;
  RouteException(this.message);
  @override
  String toString() => message;
}

/// Computes walking routes via the `computeWalkingRoute` Cloud Function.
/// The Routes API key stays backend-only — no key in the Flutter app.
class RouteService {
  RouteService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  Future<WalkingRoute> computeWalkingRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    try {
      final callable = _functions.httpsCallable('computeWalkingRoute');
      final result = await callable.call<dynamic>({
        'originLatitude': origin.latitude,
        'originLongitude': origin.longitude,
        'destinationLatitude': destination.latitude,
        'destinationLongitude': destination.longitude,
      });
      final data = result.data as Map;
      final encoded = (data['encodedPolyline'] ?? '') as String;
      if (encoded.isEmpty) {
        throw RouteException('No walking route found.');
      }
      return WalkingRoute(
        points: decodePolyline(encoded),
        distanceMeters: (data['distanceMeters'] as num?)?.toInt() ?? 0,
        durationSeconds: (data['durationSeconds'] as num?)?.toInt() ?? 0,
      );
    } on FirebaseFunctionsException catch (e) {
      throw RouteException(e.message ?? 'Could not compute the route.');
    } on RouteException {
      rethrow;
    } catch (_) {
      throw RouteException('Could not compute the route.');
    }
  }
}
