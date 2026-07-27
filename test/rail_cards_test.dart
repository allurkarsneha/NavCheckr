import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/models/experience.dart';
import 'package:navcheckr_app/models/report.dart';
import 'package:navcheckr_app/theme/app_theme.dart';
import 'package:navcheckr_app/widgets/rail_cards.dart';

Report _report({
  ReportCategory category = ReportCategory.poorLighting,
  Severity severity = Severity.high,
  ReportStatus status = ReportStatus.active,
  String? placeLabel = 'Main St & 5th Ave',
}) =>
    Report(
      id: 'r1',
      uid: 'u1',
      title: 'Dark stretch',
      category: category,
      severity: severity,
      description: 'No working lights along this block.',
      timeOfDay: TimeOfDay4.night,
      latitude: 37.0,
      longitude: -122.0,
      placeLabel: placeLabel,
      status: status,
      createdAt: DateTime(2026, 1, 1),
    );

Experience _experience({
  ExperienceType type = ExperienceType.busStop,
  Feeling feeling = Feeling.comfortable,
  List<String> tags = const ['well_lit'],
  String note = '',
  List<String> photos = const [],
}) =>
    Experience(
      id: 'e1',
      authorId: 'u1',
      authorDisplayName: 'Sam',
      isAnonymous: false,
      latitude: 37.0,
      longitude: -122.0,
      experienceType: type,
      feeling: feeling,
      timeOfDay: TimeOfDay4.night,
      tags: tags,
      note: note,
      photoUrls: photos,
    );

// Hosts a rail card the way the Home rail does: inside a horizontal ListView so
// the parent imposes NO finite width — the card must supply its own bound.
// Uses the real theme so the global outlinedButtonTheme (infinite min-width)
// is active, matching production.
Widget _railHost(Widget card, {TextScaler? textScaler}) {
  final rail = SizedBox(
    height: 180,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [card],
    ),
  );
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: textScaler == null
          ? rail
          : MediaQuery(
              data: MediaQueryData(textScaler: textScaler),
              child: rail,
            ),
    ),
  );
}

void main() {
  group('ReportRailCard', () {
    testWidgets('lays out under a horizontal rail with no overflow', (t) async {
      await t.pumpWidget(_railHost(ReportRailCard(report: _report())));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      // Bounded width — never stretches to infinity inside the unbounded row.
      expect(t.getSize(find.byType(ReportRailCard)).width, kRailCardWidth);
      expect(find.text('Poor Lighting'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
    });

    testWidgets('shows Resolved for resolved reports', (t) async {
      await t.pumpWidget(_railHost(
          ReportRailCard(report: _report(status: ReportStatus.resolved))));
      await t.pumpAndSettle();
      expect(find.text('Resolved'), findsOneWidget);
    });

    testWidgets('fires onTap', (t) async {
      var tapped = false;
      await t.pumpWidget(_railHost(
          ReportRailCard(report: _report(), onTap: () => tapped = true)));
      await t.pumpAndSettle();
      await t.tap(find.byType(ReportRailCard));
      expect(tapped, isTrue);
    });

    testWidgets('survives 2x text scaling with no overflow', (t) async {
      await t.pumpWidget(_railHost(
        ReportRailCard(report: _report()),
        textScaler: const TextScaler.linear(2.0),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ReportRailCard)).width, kRailCardWidth);
    });
  });

  group('ExperienceRailCard', () {
    testWidgets('lays out under a horizontal rail with no overflow', (t) async {
      await t.pumpWidget(_railHost(ExperienceRailCard(experience: _experience())));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ExperienceRailCard)).width, kRailCardWidth);
      expect(find.text('Comfortable'), findsOneWidget);
      expect(find.text('Bus Stop'), findsOneWidget);
    });

    testWidgets('shows a photo glyph only when photos exist', (t) async {
      await t.pumpWidget(
          _railHost(ExperienceRailCard(experience: _experience())));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.photo_outlined), findsNothing);

      await t.pumpWidget(_railHost(ExperienceRailCard(
          experience: _experience(photos: const ['gs://x/1.jpg']))));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.photo_outlined), findsOneWidget);
    });

    testWidgets('fires onTap', (t) async {
      var tapped = false;
      await t.pumpWidget(_railHost(ExperienceRailCard(
          experience: _experience(), onTap: () => tapped = true)));
      await t.pumpAndSettle();
      await t.tap(find.byType(ExperienceRailCard));
      expect(tapped, isTrue);
    });

    testWidgets('survives 2x text scaling with no overflow', (t) async {
      await t.pumpWidget(_railHost(
        ExperienceRailCard(
            experience: _experience(note: 'Felt calm and well lit tonight.')),
        textScaler: const TextScaler.linear(2.0),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ExperienceRailCard)).width, kRailCardWidth);
    });
  });
}
