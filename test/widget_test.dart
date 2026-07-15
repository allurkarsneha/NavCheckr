// Basic smoke tests for NavCheckr that do not require Firebase.
//
// The full app initializes Firebase in main(), so widget-pumping the whole
// app needs the Firebase test harness. These tests cover pure model logic
// that the Week-1 spine relies on.

import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/models/report.dart';
import 'package:navcheckr_app/theme/app_colors.dart';

void main() {
  test('ReportCategory.fromId round-trips and falls back to other', () {
    expect(ReportCategory.fromId('poorLighting'), ReportCategory.poorLighting);
    expect(ReportCategory.fromId('nope'), ReportCategory.other);
  });

  test('positive categories are flagged as positive', () {
    expect(ReportCategory.positiveSafeArea.isPositive, isTrue);
    expect(ReportCategory.wellLit.isPositive, isTrue);
    expect(ReportCategory.poorLighting.isPositive, isFalse);
  });

  test('Severity and TimeOfDay4 parse with safe fallbacks', () {
    expect(Severity.fromId('high'), Severity.high);
    expect(Severity.fromId('bogus'), Severity.low);
    expect(TimeOfDay4.fromId('night'), TimeOfDay4.night);
    expect(TimeOfDay4.fromId('bogus'), TimeOfDay4.night);
  });

  test('severity color coding: low=green, medium=amber, high=coral', () {
    expect(Severity.low.color, AppColors.safe);
    expect(Severity.medium.color, AppColors.caution);
    expect(Severity.high.color, AppColors.unsafe);
  });
}
