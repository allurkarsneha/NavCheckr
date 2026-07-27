import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../models/report_review.dart';
import '../services/location_service.dart';
import '../services/report_service.dart';
import '../theme/app_colors.dart';
import '../widgets/gradient_button.dart';
import 'pick_location_screen.dart';

/// Add a condition-based report. NavCheckr reports places, not people — the
/// category list is deliberately limited to conditions.
class AddReportScreen extends StatefulWidget {
  const AddReportScreen({
    super.key,
    this.initialLocation,
    this.initialPlaceLabel,
  });

  /// Optional prefilled location (e.g. opened from Bus Stop Details).
  final LatLng? initialLocation;
  final String? initialPlaceLabel;

  @override
  State<AddReportScreen> createState() => _AddReportScreenState();
}

class _AddReportScreenState extends State<AddReportScreen> {
  ReportCategory? _category;
  Severity _severity = Severity.medium;
  TimeOfDay4 _timeOfDay = TimeOfDay4.night;
  final _title = TextEditingController();
  final _description = TextEditingController();
  bool _anonymous = false;
  bool _submitting = false;

  LatLng? _location;
  String? _placeLabel;
  bool _locating = false;

  // AI review state. The review is kept even as the user applies suggestions;
  // which trusted variant the current form matches is derived on the fly.
  ReportReview? _review;
  _ReviewBaseline? _baseline; // content that was reviewed
  bool _reviewing = false;

  /// Which trusted variant the current form matches (or null after a manual
  /// edit). The backend re-verifies by hash; this is only for UX gating.
  String? get _activeVariant {
    final r = _review;
    final b = _baseline;
    if (r == null || b == null || _category == null) return null;
    return matchedVariant(
      review: r,
      baseTitle: b.title,
      baseDescription: b.description,
      baseCategory: b.category,
      baseSeverity: b.severity,
      baseTimeOfDay: b.timeOfDay,
      currentTitle: _title.text,
      currentDescription: _description.text,
      currentCategory: _category!,
      currentSeverity: _severity,
      currentTimeOfDay: _timeOfDay,
    );
  }

  bool get _reviewedValid => _activeVariant != null;
  bool get _currentBlocked {
    final v = _activeVariant;
    return v == null ? true : _review!.variantBlocked(v);
  }

  // Current device location, resolved once, used to bias place search and to
  // center the map picker even before the user picks a point.
  LatLng? _deviceLocation;

  // Tracks whether the user typed their own title. While false, selecting a
  // category auto-fills the title from the category label.
  bool _titleManuallyEdited = false;

  @override
  void initState() {
    super.initState();
    // Prefill location when opened from Bus Stop Details.
    _location = widget.initialLocation;
    _placeLabel = widget.initialPlaceLabel;
    _resolveDeviceLocation();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _resolveDeviceLocation() async {
    final result = await LocationService().getCurrentPosition();
    if (!mounted || !result.ok) return;
    setState(() {
      _deviceLocation =
          LatLng(result.position!.latitude, result.position!.longitude);
    });
  }

  bool get _isGuest => FirebaseAuth.instance.currentUser == null;
  bool get _isOther => _category == ReportCategory.other;

  void _onCategorySelected(ReportCategory c) {
    setState(() {
      _category = c;
      if (!_titleManuallyEdited) {
        // "Other" has no sensible default title — force the user to write one.
        _title.text = c == ReportCategory.other ? '' : c.label;
      }
    });
  }

  Future<void> _reviewReport() async {
    if (_category == null) {
      _snack('Please choose what you are reporting.');
      return;
    }
    final title = _title.text.trim();
    if (title.isEmpty) {
      _snack('Please enter a title to review.');
      return;
    }
    setState(() => _reviewing = true);
    try {
      final review = await context.read<ReportService>().analyzeReportDraft(
            title: title,
            description: _description.text.trim(),
            category: _category!,
            severity: _severity,
            timeOfDay: _timeOfDay,
          );
      if (!mounted) return;
      setState(() {
        _review = review;
        // Baseline = exactly what was reviewed (the "original" variant).
        _baseline = _ReviewBaseline(
          title: title,
          description: _description.text.trim(),
          category: _category!,
          severity: _severity,
          timeOfDay: _timeOfDay,
        );
      });
      await _openReviewSheet(review);
    } on FirebaseFunctionsException catch (e) {
      if (mounted) _snack(_reviewErrorMessage(e));
    } catch (_) {
      if (mounted) {
        _snack('Could not complete the review. You can still submit.');
      }
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  String _reviewErrorMessage(FirebaseFunctionsException e) {
    // Inspect details.reason FIRST so app rate-limiting vs provider quota vs
    // generic failures each get the right message.
    return reviewErrorMessage(e.code, reviewErrorReason(e.details));
  }

  Future<void> _openReviewSheet(ReportReview review) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _ReviewSheet(
        review: review,
        originalTitle: _title.text.trim(),
        originalDescription: _description.text.trim(),
        currentCategory: _category ?? review.suggestedCategory,
        currentSeverity: _severity,
        onApplyAll: () {
          _applyWording(review);
          _applyCategorySeverity(review);
          Navigator.pop(ctx);
        },
        onApplyWording: () {
          _applyWording(review);
          Navigator.pop(ctx);
        },
        onApplyCategorySeverity: () {
          _applyCategorySeverity(review);
          Navigator.pop(ctx);
        },
        onRerun: () {
          Navigator.pop(ctx);
          _reviewReport();
        },
        onClose: () => Navigator.pop(ctx),
      ),
    );
  }

  // Applies suggested wording exactly (matches the backend 'wording' variant).
  // Does NOT clear the review — the active variant is derived from content.
  void _applyWording(ReportReview r) {
    setState(() {
      _title.text = r.suggestedTitle;
      _description.text = r.suggestedDescription;
      _titleManuallyEdited = true;
    });
  }

  // Applies category/severity, changing ONLY the fields that differ.
  void _applyCategorySeverity(ReportReview r) {
    setState(() {
      if (_category != r.suggestedCategory) _category = r.suggestedCategory;
      if (_severity != r.suggestedSeverity) _severity = r.suggestedSeverity;
    });
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);
    final result = await LocationService().getCurrentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (result.ok) {
        _location = LatLng(
          result.position!.latitude,
          result.position!.longitude,
        );
        _placeLabel = null; // current location has no place name
      }
    });
    if (!result.ok) _snack(result.message);
  }

  Future<void> _chooseOnMap() async {
    // Seed the picker with a location so map search is biased near the user
    // even before a pin is dropped (fixes "No places found" for generic terms
    // like "coffee" / "bus stop").
    final picked = await Navigator.of(context).push<PickedLocation>(
      MaterialPageRoute(
        builder: (_) => PickLocationScreen(initial: _location ?? _deviceLocation),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _location = picked.latLng;
        _placeLabel = picked.label;
      });
    }
  }

  Future<void> _submit() async {
    if (_isGuest) {
      _snack('Sign in to submit a report. Guests can only browse.');
      return;
    }
    if (_category == null) {
      _snack('Please choose what you are reporting.');
      return;
    }
    final title = _title.text.trim();
    if (title.isEmpty) {
      _snack(_isOther
          ? 'Please enter a title describing the condition.'
          : 'Please enter a title.');
      return;
    }
    if (_location == null) {
      _snack('Please choose a location for this report.');
      return;
    }
    if (_review == null || !_reviewedValid) {
      _snack('Please review this report before submitting.');
      return;
    }
    if (_currentBlocked) {
      _snack('This version needs changes. Apply a suggestion or review again '
          'before submitting.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await context.read<ReportService>().addReport(
            reviewId: _review!.reviewId,
            title: title,
            category: _category!,
            severity: _severity,
            description: _description.text,
            timeOfDay: _timeOfDay,
            latitude: _location!.latitude,
            longitude: _location!.longitude,
            placeLabel: _placeLabel,
            anonymous: _anonymous,
          );
      if (!mounted) return;
      _snack('Report submitted. Thank you for helping your community.');
      Navigator.of(context).pop();
    } on FirebaseFunctionsException catch (e) {
      // Server-side deterministic moderation block or bad input. Preserve the
      // form + location so the user can edit and re-review.
      if (mounted) _snack(_submitErrorMessage(e));
    } catch (e) {
      if (mounted) _snack('Could not submit: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _submitErrorMessage(FirebaseFunctionsException e) {
    if (e.code == 'failed-precondition') {
      final details = e.details;
      final reasons = (details is Map && details['moderationReasons'] is List)
          ? (details['moderationReasons'] as List).whereType<String>().toList()
          : const <String>[];
      final why = reasons.isEmpty ? '' : ' ${reasons.first}';
      return 'This report needs editing before it can be posted.$why';
    }
    if (e.code == 'unauthenticated') return 'Sign in to submit a report.';
    return e.message ?? 'Could not submit the report.';
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add a Report')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_isGuest)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.caution.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: AppColors.caution),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'You are browsing as a guest. Sign in to post reports.',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          const _SectionLabel('What are you reporting?'),
          const SizedBox(height: 4),
          const Text(
            'Report conditions such as lighting or sidewalks — never people.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          _CategoryGrid(
            selected: _category,
            onSelect: _onCategorySelected,
          ),
          const SizedBox(height: 24),
          const _SectionLabel('Title'),
          const SizedBox(height: 8),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            onChanged: (v) {
              setState(() => _titleManuallyEdited = v.trim().isNotEmpty);
            },
            decoration: InputDecoration(
              hintText: _isOther
                  ? 'Short title for this condition'
                  : 'e.g. Poor lighting at bus stop',
              helperMaxLines: 3,
              helperText: _isOther
                  ? 'Describe the condition clearly. Do not identify or '
                      'describe private individuals.'
                  : 'Auto-filled from the category — edit if you like.',
            ),
          ),
          const SizedBox(height: 16),
          const _SectionLabel('Location'),
          const SizedBox(height: 8),
          _LocationPicker(
            location: _location,
            placeLabel: _placeLabel,
            locating: _locating,
            onUseCurrent: _useCurrentLocation,
            onChooseOnMap: _chooseOnMap,
          ),
          const SizedBox(height: 24),
          const _SectionLabel('Severity'),
          const SizedBox(height: 8),
          _SeverityPicker(
            value: _severity,
            onChanged: (s) => setState(() => _severity = s),
          ),
          const SizedBox(height: 24),
          const _SectionLabel('Time noticed'),
          const SizedBox(height: 8),
          _TimePicker(
            value: _timeOfDay,
            onChanged: (t) => setState(() => _timeOfDay = t),
          ),
          const SizedBox(height: 24),
          const _SectionLabel('Description'),
          const SizedBox(height: 8),
          TextField(
            controller: _description,
            maxLines: 4,
            maxLength: 300,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Describe the condition (e.g. "streetlight is out, '
                  'very dark near the bus stop").',
            ),
          ),
          const SizedBox(height: 4),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _anonymous,
            activeThumbColor: AppColors.burgundy,
            onChanged: (v) => setState(() => _anonymous = v),
            title: const Text('Post anonymously'),
            subtitle: const Text('Your name will be hidden on this report.'),
          ),
          const SizedBox(height: 16),
          if (_review != null) ...[
            _ReviewStateBanner(
              valid: _reviewedValid,
              blocked: _currentBlocked,
              onView: () => _openReviewSheet(_review!),
            ),
            const SizedBox(height: 12),
          ],
          OutlinedButton.icon(
            onPressed: _reviewing ? null : _reviewReport,
            icon: _reviewing
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome, size: 18),
            label: Text(_reviewing
                ? 'Reviewing…'
                : _review == null
                    ? 'Review report'
                    : 'Review again'),
          ),
          const SizedBox(height: 10),
          GradientButton(
            label: 'Submit Report',
            loading: _submitting,
            onPressed: (_submitting || _reviewing) ? null : _submit,
          ),
          const SizedBox(height: 8),
          const Text(
            'Review is required before posting. Reports are about places and '
            'conditions — never people. Remove names or contact details.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Content reviewed at a point in time (the "original" variant).
class _ReviewBaseline {
  const _ReviewBaseline({
    required this.title,
    required this.description,
    required this.category,
    required this.severity,
    required this.timeOfDay,
  });
  final String title;
  final String description;
  final ReportCategory category;
  final Severity severity;
  final TimeOfDay4 timeOfDay;
}

/// Banner reflecting the current review state relative to the form content.
class _ReviewStateBanner extends StatelessWidget {
  const _ReviewStateBanner({
    required this.valid,
    required this.blocked,
    required this.onView,
  });

  /// Whether the current form matches a reviewed variant.
  final bool valid;

  /// Whether that matched variant is blocked from submission.
  final bool blocked;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String text) = !valid
        ? (
            AppColors.caution,
            Icons.edit_note,
            'Changes made — review again before submitting.',
          )
        : blocked
            ? (
                AppColors.unsafe,
                Icons.block,
                'This version needs changes. Apply a suggestion or review '
                    'again.',
              )
            : (
                AppColors.safe,
                Icons.verified_outlined,
                'Report reviewed — ready to submit.',
              );

    return InkWell(
      onTap: onView,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color),
        ),
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: const TextStyle(color: AppColors.textPrimary)),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: AppColors.burgundy,
      ),
    );
  }
}

/// Bottom sheet showing the AI review result and suggestion-apply actions.
class _ReviewSheet extends StatelessWidget {
  const _ReviewSheet({
    required this.review,
    required this.originalTitle,
    required this.originalDescription,
    required this.currentCategory,
    required this.currentSeverity,
    required this.onApplyAll,
    required this.onApplyWording,
    required this.onApplyCategorySeverity,
    required this.onRerun,
    required this.onClose,
  });

  final ReportReview review;
  final String originalTitle;
  final String originalDescription;
  final ReportCategory currentCategory;
  final Severity currentSeverity;
  final VoidCallback onApplyAll;
  final VoidCallback onApplyWording;
  final VoidCallback onApplyCategorySeverity;
  final VoidCallback onRerun;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final color = review.riskLevel.color;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Text(
                    'AI review',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.burgundy,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      review.riskLevel.label,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (review.shouldBlockSubmission) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.unsafe.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.block, color: AppColors.unsafeText, size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Please edit and re-review before this can be posted.',
                          style: TextStyle(color: AppColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (review.moderationReasons.isNotEmpty) ...[
                const SizedBox(height: 14),
                const _SectionLabel('Why'),
                const SizedBox(height: 6),
                ...review.moderationReasons.map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('•  '),
                        Expanded(child: Text(r)),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const _SectionLabel('Suggested wording'),
              const SizedBox(height: 8),
              _Compare(
                label: 'Title',
                original: originalTitle,
                suggested: review.suggestedTitle,
              ),
              const SizedBox(height: 10),
              _Compare(
                label: 'Description',
                original: originalDescription,
                suggested: review.suggestedDescription,
              ),
              const SizedBox(height: 14),
              const _SectionLabel('Category & severity'),
              const SizedBox(height: 8),
              _SuggestionRow(
                label: 'Category',
                currentText: currentCategory.label,
                suggestedText: review.suggestedCategory.label,
                changed: review.suggestedCategory != currentCategory,
              ),
              const SizedBox(height: 8),
              _SuggestionRow(
                label: 'Severity',
                currentText: currentSeverity.label,
                suggestedText: review.suggestedSeverity.label,
                changed: review.suggestedSeverity != currentSeverity,
              ),
              if (review.suggestedTags.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: review.suggestedTags
                      .map((t) =>
                          _MiniChip(icon: Icons.label_outline, label: t))
                      .toList(),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton(
                    onPressed: onApplyAll,
                    child: const Text('Apply all'),
                  ),
                  OutlinedButton(
                    onPressed: onApplyWording,
                    child: const Text('Apply wording only'),
                  ),
                  OutlinedButton(
                    onPressed: onApplyCategorySeverity,
                    child: const Text('Apply category/severity'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onRerun,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Re-run review'),
                  ),
                  TextButton(
                    onPressed: onClose,
                    child: Text(
                      review.shouldBlockSubmission
                          ? 'Edit manually'
                          : 'Keep original',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Compare extends StatelessWidget {
  const _Compare({
    required this.label,
    required this.original,
    required this.suggested,
  });
  final String label;
  final String original;
  final String suggested;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 4),
        _Box(
          title: 'Original',
          text: original.isEmpty ? '(empty)' : original,
          color: AppColors.divider,
        ),
        const SizedBox(height: 6),
        _Box(
          title: 'Suggested',
          text: suggested.isEmpty ? '(no change)' : suggested,
          color: AppColors.safe,
        ),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.title, required this.text, required this.color});
  final String title;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color == AppColors.safe
                  ? AppColors.safe
                  : AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(text, style: const TextStyle(color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

/// Shows the current (user-selected) value vs the AI suggestion, making clear
/// which is which and whether the AI proposes a change.
class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.label,
    required this.currentText,
    required this.suggestedText,
    required this.changed,
  });
  final String label;
  final String currentText;
  final String suggestedText;
  final bool changed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: changed ? AppColors.safe : AppColors.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Current $label: $currentText',
            style: const TextStyle(color: AppColors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            changed
                ? 'AI suggestion: $suggestedText'
                : 'No $label change suggested — keep current.',
            style: TextStyle(
              color: changed ? AppColors.safe : AppColors.textSecondary,
              fontWeight: changed ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.burgundy),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

class _LocationPicker extends StatelessWidget {
  const _LocationPicker({
    required this.location,
    required this.placeLabel,
    required this.locating,
    required this.onUseCurrent,
    required this.onChooseOnMap,
  });

  final LatLng? location;
  final String? placeLabel;
  final bool locating;
  final VoidCallback onUseCurrent;
  final VoidCallback onChooseOnMap;

  @override
  Widget build(BuildContext context) {
    final hasLocation = location != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: hasLocation
                ? AppColors.safe.withValues(alpha: 0.12)
                : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hasLocation ? AppColors.safe : AppColors.divider,
            ),
          ),
          child: Row(
            children: [
              Icon(
                hasLocation ? Icons.location_on : Icons.location_off_outlined,
                color: hasLocation ? AppColors.safe : AppColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  !hasLocation
                      ? 'No location selected yet.'
                      : (placeLabel ??
                          'Location set: '
                              '${location!.latitude.toStringAsFixed(5)}, '
                              '${location!.longitude.toStringAsFixed(5)}'),
                  style: const TextStyle(color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: locating ? null : onUseCurrent,
                icon: locating
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location, size: 18),
                label: const Text('Use current'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onChooseOnMap,
                icon: const Icon(Icons.map_outlined, size: 18),
                label: const Text('Choose on map'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.selected, required this.onSelect});
  final ReportCategory? selected;
  final ValueChanged<ReportCategory> onSelect;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 0.95,
      children: ReportCategory.values.map((c) {
        final isSelected = c == selected;
        final accent = c.isPositive ? AppColors.safe : AppColors.burgundy;
        return InkWell(
          onTap: () => onSelect(c),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? accent.withValues(alpha: 0.12)
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? accent : AppColors.divider,
                width: isSelected ? 2 : 1,
              ),
            ),
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(c.icon, color: accent, size: 26),
                const SizedBox(height: 6),
                Text(
                  c.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isSelected ? accent : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _SeverityPicker extends StatelessWidget {
  const _SeverityPicker({required this.value, required this.onChanged});
  final Severity value;
  final ValueChanged<Severity> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: Severity.values.map((s) {
        final isSelected = s == value;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => onChanged(s),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected
                      ? s.color.withValues(alpha: 0.16)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? s.color : AppColors.divider,
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    s.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: isSelected ? s.color : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _TimePicker extends StatelessWidget {
  const _TimePicker({required this.value, required this.onChanged});
  final TimeOfDay4 value;
  final ValueChanged<TimeOfDay4> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: TimeOfDay4.values.map((t) {
        final isSelected = t == value;
        return ChoiceChip(
          label: Text(t.label),
          selected: isSelected,
          onSelected: (_) => onChanged(t),
          selectedColor: AppColors.burgundy.withValues(alpha: 0.14),
          labelStyle: TextStyle(
            color: isSelected ? AppColors.burgundy : AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
          side: BorderSide(
            color: isSelected ? AppColors.burgundy : AppColors.divider,
          ),
        );
      }).toList(),
    );
  }
}
