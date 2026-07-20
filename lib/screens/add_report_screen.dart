import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/report.dart';
import '../services/location_service.dart';
import '../services/report_service.dart';
import '../theme/app_colors.dart';
import '../widgets/gradient_button.dart';
import 'pick_location_screen.dart';

/// Add a condition-based report. NavCheckr reports places, not people — the
/// category list is deliberately limited to conditions.
class AddReportScreen extends StatefulWidget {
  const AddReportScreen({super.key});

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

  // Current device location, resolved once, used to bias place search and to
  // center the map picker even before the user picks a point.
  LatLng? _deviceLocation;

  // Tracks whether the user typed their own title. While false, selecting a
  // category auto-fills the title from the category label.
  bool _titleManuallyEdited = false;

  @override
  void initState() {
    super.initState();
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
    setState(() => _submitting = true);
    try {
      await context.read<ReportService>().addReport(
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
    } catch (e) {
      _snack('Could not submit: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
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
            onChanged: (v) => _titleManuallyEdited = v.trim().isNotEmpty,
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
          GradientButton(
            label: 'Submit Report',
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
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
