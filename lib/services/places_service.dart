import 'package:cloud_functions/cloud_functions.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// A single place search result returned by the backend.
class PlaceResult {
  final String name;
  final String address;
  final double latitude;
  final double longitude;

  const PlaceResult({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  /// Human-readable label to store on a report (name + address when distinct).
  String get label {
    if (address.isEmpty || address == name) return name;
    return '$name, $address';
  }

  factory PlaceResult.fromMap(Map<String, dynamic> m) => PlaceResult(
        name: (m['name'] ?? '') as String,
        address: (m['address'] ?? '') as String,
        latitude: (m['latitude'] as num).toDouble(),
        longitude: (m['longitude'] as num).toDouble(),
      );
}

class PlacesException implements Exception {
  final String message;
  PlacesException(this.message);
  @override
  String toString() => message;
}

/// Place search that calls the `searchPlacesText` Cloud Function. The Google
/// Places API key stays backend-only — there is NO key in the Flutter app.
class PlacesService {
  PlacesService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  /// Searches for places. When [bias] is provided, results are biased toward
  /// that location (the backend applies a ~10-mile radius); otherwise it falls
  /// back to a plain, unbiased search.
  Future<List<PlaceResult>> searchText(String query, {LatLng? bias}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    try {
      final callable = _functions.httpsCallable('searchPlacesText');
      final result = await callable.call<dynamic>({
        'query': q,
        if (bias != null) 'latitude': bias.latitude,
        if (bias != null) 'longitude': bias.longitude,
      });
      final raw = result.data;
      final list = (raw is Map && raw['results'] is List)
          ? raw['results'] as List
          : const [];
      return list
          .map((e) => PlaceResult.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
    } on FirebaseFunctionsException catch (e) {
      throw PlacesException(e.message ?? 'Place search failed.');
    } catch (_) {
      throw PlacesException('Place search failed. Tap the map to select.');
    }
  }
}
