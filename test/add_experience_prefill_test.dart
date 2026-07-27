import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:navcheckr_app/models/experience.dart';
import 'package:navcheckr_app/screens/add_experience_screen.dart';

void main() {
  group('Add Experience stays general', () {
    test('exposes all six general experience types', () {
      // The type grid iterates ExperienceType.values, so the general Add
      // Experience form is never limited to bus stops.
      expect(ExperienceType.values, containsAll(const [
        ExperienceType.walkingRoute,
        ExperienceType.busStop,
        ExperienceType.sidewalk,
        ExperienceType.crossing,
        ExperienceType.accessibility,
        ExperienceType.generalArea,
      ]));
      expect(ExperienceType.values.length, 6);
    });

    test('opens with no preselected type when launched generally', () {
      const screen = AddExperienceScreen();
      expect(screen.initialType, isNull);
      expect(screen.initialLocation, isNull);
      expect(screen.initialLabel, isNull);
      expect(screen.initialPlaceId, isNull);
    });
  });

  group('Bus Stop Details prefill', () {
    test('prefills bus-stop type, location, label, and place id', () {
      const location = LatLng(37.0, -122.0);
      const screen = AddExperienceScreen(
        initialLocation: location,
        initialLabel: 'Main St Stop',
        initialPlaceId: 'place_123',
        initialType: ExperienceType.busStop,
      );

      expect(screen.initialType, ExperienceType.busStop);
      expect(screen.initialLocation, location);
      expect(screen.initialLabel, 'Main St Stop');
      expect(screen.initialPlaceId, 'place_123');
    });
  });
}
