import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/models/experience.dart';
import 'package:navcheckr_app/models/report.dart' show TimeOfDay4;
import 'package:navcheckr_app/services/experience_service.dart';

Experience _exp({
  bool anonymous = false,
  String? name = 'Sam',
  List<String> tags = const [],
  String note = '',
  List<String> photos = const [],
}) =>
    Experience(
      id: 'e1',
      authorId: 'u1',
      authorDisplayName: name,
      isAnonymous: anonymous,
      latitude: 37.0,
      longitude: -122.0,
      experienceType: ExperienceType.busStop,
      feeling: Feeling.comfortable,
      timeOfDay: TimeOfDay4.night,
      tags: tags,
      note: note,
      photoUrls: photos,
    );

void main() {
  group('enum parsing', () {
    test('ExperienceType.fromId round-trips + falls back', () {
      expect(ExperienceType.fromId('bus_stop'), ExperienceType.busStop);
      expect(ExperienceType.fromId('walking_route'),
          ExperienceType.walkingRoute);
      expect(ExperienceType.fromId('nope'), ExperienceType.generalArea);
    });

    test('Feeling.fromId + scores', () {
      expect(Feeling.fromId('very_comfortable'), Feeling.veryComfortable);
      expect(Feeling.fromId('bogus'), Feeling.neutral);
      expect(Feeling.veryComfortable.score, 2);
      expect(Feeling.neutral.score, 0);
      expect(Feeling.veryUncomfortable.score, -2);
    });

    test('ExperienceTag.labelFor', () {
      expect(ExperienceTag.labelFor('well_lit'), 'Well lit');
      expect(ExperienceTag.labelFor('unknown_tag'), 'unknown_tag');
    });
  });

  group('anonymous display', () {
    test('anonymous hides the name', () {
      expect(_exp(anonymous: true).authorLabel, 'Anonymous');
    });
    test('named author shows the name', () {
      expect(_exp(name: 'Alex').authorLabel, 'Alex');
    });
    test('missing name falls back to a safe label', () {
      expect(_exp(name: '').authorLabel, 'NavCheckr user');
      expect(_exp(name: null).authorLabel, 'NavCheckr user');
    });
  });

  group('serialization', () {
    test('toCreateMap locks counters/status and hides name when anonymous', () {
      final map = _exp(anonymous: true, tags: ['well_lit'], note: 'ok')
          .toCreateMap(position: {'geohash': 'abc'});
      expect(map['authorId'], 'u1');
      expect(map['isAnonymous'], true);
      expect(map['authorDisplayName'], isNull); // never stored for anonymous
      expect(map['status'], 'active');
      expect(map['helpfulCount'], 0);
      expect(map['tags'], ['well_lit']);
      expect(map['position'], {'geohash': 'abc'});
      expect(map['photoUrls'], isA<List>());
      expect(map['photoPaths'], isA<List>());
    });

    test('fromMap parses photoPaths (used for deletion)', () {
      final e = Experience.fromMap('e4', {
        'photoUrls': ['https://x/1.jpg'],
        'photoPaths': ['experiences/u/e4/photo_0.jpg'],
      });
      expect(e.photoPaths, ['experiences/u/e4/photo_0.jpg']);
    });

    test('non-anonymous keeps the display name', () {
      final map = _exp(name: 'Sam').toCreateMap(position: {'geohash': 'x'});
      expect(map['authorDisplayName'], 'Sam');
    });

    test('fromMap parses fields and defaults', () {
      final e = Experience.fromMap('e2', {
        'authorId': 'u2',
        'authorDisplayName': 'Kim',
        'isAnonymous': false,
        'latitude': 1.5,
        'longitude': 2.5,
        'experienceType': 'sidewalk',
        'feeling': 'uncomfortable',
        'timeOfDay': 'morning',
        'tags': ['isolated', 'poor_lighting'],
        'note': 'dark here',
        'photoUrls': ['https://x/1.jpg'],
        'status': 'active',
        'helpfulCount': 4,
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
      });
      expect(e.id, 'e2');
      expect(e.experienceType, ExperienceType.sidewalk);
      expect(e.feeling, Feeling.uncomfortable);
      expect(e.timeOfDay, TimeOfDay4.morning);
      expect(e.tags, ['isolated', 'poor_lighting']);
      expect(e.photoUrls.length, 1);
      expect(e.hasPhotos, isTrue);
      expect(e.helpfulCount, 4);
      expect(e.createdAt, DateTime(2026, 1, 1));
    });

    test('fromMap tolerates missing fields', () {
      final e = Experience.fromMap('e3', {});
      expect(e.experienceType, ExperienceType.generalArea);
      expect(e.feeling, Feeling.neutral);
      expect(e.tags, isEmpty);
      expect(e.photoUrls, isEmpty);
      expect(e.status, ExperienceStatus.active);
    });
  });

  group('limits', () {
    test('reasonable photo + note limits', () {
      expect(ExperienceLimits.maxPhotos, 3);
      expect(ExperienceLimits.maxNoteLength, 500);
    });
  });
}
