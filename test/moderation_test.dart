import 'package:flutter_test/flutter_test.dart';
import 'package:navcheckr_app/models/report.dart';
import 'package:navcheckr_app/models/report_review.dart';
import 'package:navcheckr_app/services/admin_service.dart';

void main() {
  group('ReportReview.fromMap (AI response parsing)', () {
    test('parses a valid, allowed review', () {
      final r = ReportReview.fromMap({
        'reviewId': 'rev_123',
        'riskLevel': 'low',
        'shouldBlockSubmission': false,
        'moderationReasons': ['a', 'b'],
        'suggestedTitle': 'Poor lighting at bus stop',
        'suggestedDescription': 'The area is very dark at night.',
        'suggestedCategory': 'poorLighting',
        'suggestedSeverity': 'medium',
        'suggestedTags': ['lighting', 'night'],
        'detectedPeopleTargeting': false,
        'detectedPrivateIdentificationRisk': false,
        'detectedAbusiveOrInappropriateContent': false,
        'detectedSpamOrNonsense': false,
      });
      expect(r.reviewId, 'rev_123');
      expect(r.riskLevel, RiskLevel.low);
      expect(r.shouldBlockSubmission, isFalse);
      expect(r.moderationReasons, ['a', 'b']);
      expect(r.suggestedCategory, ReportCategory.poorLighting);
      expect(r.suggestedSeverity, Severity.medium);
      expect(r.suggestedTags, ['lighting', 'night']);
      expect(r.hasAnyDetection, isFalse);
    });

    test('parses a high-risk blocked review with detections', () {
      final r = ReportReview.fromMap({
        'riskLevel': 'high',
        'shouldBlockSubmission': true,
        'suggestedCategory': 'other',
        'suggestedSeverity': 'high',
        'detectedPeopleTargeting': true,
        'detectedPrivateIdentificationRisk': true,
        'detectedAbusiveOrInappropriateContent': false,
        'detectedSpamOrNonsense': false,
      });
      expect(r.riskLevel, RiskLevel.high);
      expect(r.shouldBlockSubmission, isTrue);
      expect(r.detectedPeopleTargeting, isTrue);
      expect(r.hasAnyDetection, isTrue);
    });

    test('missing/invalid fields fall back to safe defaults', () {
      final r = ReportReview.fromMap({});
      expect(r.reviewId, '');
      expect(r.riskLevel, RiskLevel.low);
      expect(r.shouldBlockSubmission, isFalse);
      expect(r.moderationReasons, isEmpty);
      expect(r.suggestedTitle, '');
      expect(r.suggestedCategory, ReportCategory.other);
      expect(r.suggestedSeverity, Severity.low);
      expect(r.suggestedTags, isEmpty);
      expect(r.detectedPeopleTargeting, isFalse);
    });

    test('non-list reasons/tags and bad enums are handled', () {
      final r = ReportReview.fromMap({
        'riskLevel': 'nonsense',
        'moderationReasons': 'not a list',
        'suggestedTags': 42,
        'suggestedCategory': 'notACategory',
        'suggestedSeverity': 'urgent',
      });
      expect(r.riskLevel, RiskLevel.low);
      expect(r.moderationReasons, isEmpty);
      expect(r.suggestedTags, isEmpty);
      expect(r.suggestedCategory, ReportCategory.other);
      expect(r.suggestedSeverity, Severity.low);
    });

    test('RiskLevel.fromId parses and falls back', () {
      expect(RiskLevel.fromId('high'), RiskLevel.high);
      expect(RiskLevel.fromId('medium'), RiskLevel.medium);
      expect(RiskLevel.fromId(null), RiskLevel.low);
      expect(RiskLevel.fromId('bogus'), RiskLevel.low);
    });
  });

  group('review error mapping (rate-limit vs quota)', () {
    test('AI_RATE_LIMITED is NOT mapped to quota', () {
      final msg = reviewErrorMessage('resource-exhausted', 'AI_RATE_LIMITED');
      expect(msg, 'Please wait a few seconds before trying again.');
      expect(msg.toLowerCase(), isNot(contains('quota')));
    });

    test('AI_DAILY_LIMIT has its own message, not quota', () {
      final msg = reviewErrorMessage('resource-exhausted', 'AI_DAILY_LIMIT');
      expect(msg, contains('Daily AI review limit'));
      expect(msg.toLowerCase(), isNot(contains('quota')));
    });

    test('AI_QUOTA_EXCEEDED IS mapped to quota', () {
      final msg = reviewErrorMessage('resource-exhausted', 'AI_QUOTA_EXCEEDED');
      expect(msg.toLowerCase(), contains('quota reached'));
    });

    test('resource-exhausted with no reason falls back to generic (not quota)',
        () {
      final msg = reviewErrorMessage('resource-exhausted', null);
      expect(msg.toLowerCase(), isNot(contains('quota')));
      expect(msg, contains('temporarily unavailable'));
    });

    test('reviewErrorReason extracts details.reason safely', () {
      expect(reviewErrorReason({'reason': 'AI_RATE_LIMITED'}),
          'AI_RATE_LIMITED');
      expect(reviewErrorReason({'other': 1}), isNull);
      expect(reviewErrorReason(null), isNull);
      expect(reviewErrorReason('not a map'), isNull);
    });
  });

  group('review variants (apply keeps a valid review)', () {
    ReportReview buildReview() => ReportReview.fromMap({
          'reviewId': 'r1',
          'riskLevel': 'high',
          'shouldBlockSubmission': true,
          'suggestedTitle': 'Clean title',
          'suggestedDescription': 'Clean description',
          'suggestedCategory': 'isolatedBusStop',
          'suggestedSeverity': 'medium',
          'variants': {
            'original': {'shouldBlock': true},
            'wording': {'shouldBlock': false},
            'catsev': {'shouldBlock': true},
            'all': {'shouldBlock': false},
          },
        });

    String? match({
      required ReportReview review,
      required String title,
      required String description,
      required ReportCategory category,
      required Severity severity,
      TimeOfDay4 timeOfDay = TimeOfDay4.night,
    }) =>
        matchedVariant(
          review: review,
          baseTitle: 'Orig title',
          baseDescription: 'Orig desc',
          baseCategory: ReportCategory.poorLighting,
          baseSeverity: Severity.high,
          baseTimeOfDay: TimeOfDay4.night,
          currentTitle: title,
          currentDescription: description,
          currentCategory: category,
          currentSeverity: severity,
          currentTimeOfDay: timeOfDay,
        );

    test('parses per-variant shouldBlock (and fallback when absent)', () {
      final r = buildReview();
      expect(r.variantBlocked('original'), isTrue);
      expect(r.variantBlocked('wording'), isFalse);
      expect(r.variantBlocked('all'), isFalse);

      final noVariants = ReportReview.fromMap({'shouldBlockSubmission': true});
      expect(noVariants.variantBlocked('wording'), isTrue); // fallback
    });

    test('original variant matches unedited content, submittable check', () {
      final r = buildReview();
      expect(
        match(
          review: r,
          title: 'Orig title',
          description: 'Orig desc',
          category: ReportCategory.poorLighting,
          severity: Severity.high,
        ),
        'original',
      );
    });

    test('apply wording matches the wording variant', () {
      final r = buildReview();
      expect(
        match(
          review: r,
          title: 'Clean title',
          description: 'Clean description',
          category: ReportCategory.poorLighting,
          severity: Severity.high,
        ),
        'wording',
      );
    });

    test('apply category/severity matches the catsev variant', () {
      final r = buildReview();
      expect(
        match(
          review: r,
          title: 'Orig title',
          description: 'Orig desc',
          category: ReportCategory.isolatedBusStop,
          severity: Severity.medium,
        ),
        'catsev',
      );
    });

    test('apply all matches the all variant', () {
      final r = buildReview();
      expect(
        match(
          review: r,
          title: 'Clean title',
          description: 'Clean description',
          category: ReportCategory.isolatedBusStop,
          severity: Severity.medium,
        ),
        'all',
      );
    });

    test('manual edit matches no variant (requires re-review)', () {
      final r = buildReview();
      expect(
        match(
          review: r,
          title: 'Something I typed',
          description: 'Orig desc',
          category: ReportCategory.poorLighting,
          severity: Severity.high,
        ),
        isNull,
      );
    });

    test('changing time of day invalidates the review', () {
      final r = buildReview();
      expect(
        match(
          review: r,
          title: 'Orig title',
          description: 'Orig desc',
          category: ReportCategory.poorLighting,
          severity: Severity.high,
          timeOfDay: TimeOfDay4.morning,
        ),
        isNull,
      );
    });

    test('current vs suggested category/severity are distinguishable', () {
      final r = buildReview();
      // Differs from a poorLighting/high draft -> "changed".
      expect(r.suggestedCategory != ReportCategory.poorLighting, isTrue);
      expect(r.suggestedSeverity != Severity.high, isTrue);
      // Matches an isolatedBusStop/medium draft -> "keep current".
      expect(r.suggestedCategory != ReportCategory.isolatedBusStop, isFalse);
      expect(r.suggestedSeverity != Severity.medium, isFalse);
    });
  });

  group('admin access gating', () {
    test('only claims with admin==true grant access', () {
      expect(AdminService.hasAdminClaim({'admin': true}), isTrue);
      expect(AdminService.hasAdminClaim({'admin': false}), isFalse);
      expect(AdminService.hasAdminClaim({'admin': 'true'}), isFalse);
      expect(AdminService.hasAdminClaim({}), isFalse);
      expect(AdminService.hasAdminClaim(null), isFalse);
    });
  });
}
