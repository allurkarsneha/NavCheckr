import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Whether a map request just focuses a location or starts a route preview.
enum MapFocusMode { focus, directions }

/// Lets other screens ask the Home/Map tab to either focus on a report
/// location or start a walking-route preview to it.
///
/// [requestId] increments on each request so the map reacts even when the same
/// target is requested twice.
class MapFocusController extends ChangeNotifier {
  LatLng? _target;
  String? _title;
  MapFocusMode _mode = MapFocusMode.focus;
  int _requestId = 0;

  LatLng? get target => _target;
  String? get title => _title;
  MapFocusMode get mode => _mode;
  int get requestId => _requestId;

  /// Focus the map camera on [target] (no directions).
  void requestFocus(LatLng target, {String? title}) {
    _set(target, title, MapFocusMode.focus);
  }

  /// Start a walking-route preview from current location to [target].
  void requestDirections(LatLng target, {String? title}) {
    _set(target, title, MapFocusMode.directions);
  }

  void _set(LatLng target, String? title, MapFocusMode mode) {
    _target = target;
    _title = title;
    _mode = mode;
    _requestId++;
    notifyListeners();
  }
}
