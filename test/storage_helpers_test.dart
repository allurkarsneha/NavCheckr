import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/services/experience_service.dart';

void main() {
  group('imageMimeOrNull', () {
    test('honors known image mime types', () {
      expect(imageMimeOrNull('image/jpeg', 'a.jpg'), 'image/jpeg');
      expect(imageMimeOrNull('image/png', 'a.png'), 'image/png');
      expect(imageMimeOrNull('image/webp', 'a.webp'), 'image/webp');
      expect(imageMimeOrNull('image/heic', 'a.heic'), 'image/heic');
    });

    test('normalizes image/jpg to image/jpeg', () {
      expect(imageMimeOrNull('image/jpg', 'a'), 'image/jpeg');
    });

    test('rejects explicitly non-image types', () {
      expect(imageMimeOrNull('application/pdf', 'a.pdf'), isNull);
      expect(imageMimeOrNull('text/plain', 'a.txt'), isNull);
    });

    test('infers from filename extension when mime is null', () {
      expect(imageMimeOrNull(null, 'photo.PNG'), 'image/png');
      expect(imageMimeOrNull(null, 'shot.heic'), 'image/heic');
      expect(imageMimeOrNull(null, 'pic.webp'), 'image/webp');
    });

    test('defaults to jpeg when nothing indicates otherwise', () {
      // image_picker with imageQuality re-encodes to JPEG in practice.
      expect(imageMimeOrNull(null, 'noextension'), 'image/jpeg');
      expect(imageMimeOrNull('', 'x.unknownext'), 'image/jpeg');
    });
  });

  group('extensionForMime', () {
    test('maps content types to extensions', () {
      expect(extensionForMime('image/jpeg'), 'jpg');
      expect(extensionForMime('image/png'), 'png');
      expect(extensionForMime('image/webp'), 'webp');
      expect(extensionForMime('image/heic'), 'heic');
      expect(extensionForMime('image/gif'), 'gif');
    });

    test('falls back to jpg for malformed mime', () {
      expect(extensionForMime('weird'), 'jpg');
      expect(extensionForMime('image/'), 'jpg');
    });
  });

  group('experiencePhotoPath', () {
    test('builds owner-scoped path with the right extension', () {
      expect(experiencePhotoPath('u1', 'e1', 0, 'jpg'),
          'experiences/u1/e1/photo_0.jpg');
      expect(experiencePhotoPath('u1', 'e1', 2, 'png'),
          'experiences/u1/e1/photo_2.png');
    });
  });

  test('client image size limit aligns with the 5 MB Storage rule', () {
    expect(ExperienceLimits.maxImageBytes, 5 * 1024 * 1024);
  });
}
