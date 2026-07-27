import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../models/report.dart' show TimeOfDay4;
import '../services/experience_service.dart';
import '../theme/app_colors.dart';
import '../widgets/gradient_button.dart';
import '../widgets/location_field.dart';

/// Share a community experience. Reachable from the Experience Feed, Profile,
/// and Bus Stop Details (which prefills location + type).
class AddExperienceScreen extends StatefulWidget {
  const AddExperienceScreen({
    super.key,
    this.initialLocation,
    this.initialLabel,
    this.initialPlaceId,
    this.initialType,
  });

  final LatLng? initialLocation;
  final String? initialLabel;
  final String? initialPlaceId;
  final ExperienceType? initialType;

  @override
  State<AddExperienceScreen> createState() => _AddExperienceScreenState();
}

class _AddExperienceScreenState extends State<AddExperienceScreen> {
  ExperienceType? _type;
  Feeling? _feeling;
  TimeOfDay4? _timeOfDay;
  LocationSelection? _location;
  final Set<String> _tags = {};
  final _note = TextEditingController();
  final List<XFile> _photos = [];
  bool _anonymous = false;
  bool _submitting = false;

  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    if (widget.initialLocation != null) {
      _location = LocationSelection(widget.initialLocation!, widget.initialLabel);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _isGuest => FirebaseAuth.instance.currentUser == null;

  Future<void> _addPhoto() async {
    if (_photos.length >= ExperienceLimits.maxPhotos) {
      _snack('You can add up to ${ExperienceLimits.maxPhotos} photos.');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      // Resize/compress at capture time — no extra dependency needed.
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 70,
      );
      if (picked != null && mounted) {
        setState(() => _photos.add(picked));
      }
    } catch (e) {
      if (mounted) _snack('Could not add photo: $e');
    }
  }

  Future<void> _submit() async {
    if (_isGuest) {
      _snack('Sign in to share an experience. Guests can only browse.');
      return;
    }
    if (_type == null) return _snack('Choose an experience type.');
    if (_feeling == null) return _snack('How did this place feel?');
    if (_location == null) return _snack('Choose a location.');
    if (_timeOfDay == null) return _snack('Choose the time of day.');

    setState(() => _submitting = true);
    try {
      await context.read<ExperienceService>().addExperience(
            experienceType: _type!,
            feeling: _feeling!,
            timeOfDay: _timeOfDay!,
            latitude: _location!.latLng.latitude,
            longitude: _location!.latLng.longitude,
            locationLabel: _location!.label,
            placeId: widget.initialPlaceId,
            tags: _tags.toList(),
            note: _note.text.trim(),
            isAnonymous: _anonymous,
            photos: List.of(_photos),
          );
      if (!mounted) return;
      _snack('Experience shared. Thank you!');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) _snack('Could not share: $e');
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
      appBar: AppBar(title: const Text('Add Your Experience')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (_isGuest)
            _GuestBanner(),
          const _Label('Experience type'),
          const SizedBox(height: 8),
          _TypeGrid(selected: _type, onSelect: (t) => setState(() => _type = t)),
          const SizedBox(height: 24),
          const _Label('How did this place feel?'),
          const SizedBox(height: 8),
          _FeelingPicker(
            selected: _feeling,
            onSelect: (f) => setState(() => _feeling = f),
          ),
          const SizedBox(height: 24),
          const _Label('Location'),
          const SizedBox(height: 8),
          LocationField(
            value: _location,
            onChanged: (v) => setState(() => _location = v),
          ),
          const SizedBox(height: 24),
          const _Label('Time of day'),
          const SizedBox(height: 8),
          _TimePicker(
            value: _timeOfDay,
            onChanged: (t) => setState(() => _timeOfDay = t),
          ),
          const SizedBox(height: 24),
          const _Label('Tags (optional)'),
          const SizedBox(height: 8),
          _TagsPicker(
            selected: _tags,
            onToggle: (id) => setState(() {
              _tags.contains(id) ? _tags.remove(id) : _tags.add(id);
            }),
          ),
          const SizedBox(height: 24),
          const _Label('Note (optional)'),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLines: 4,
            maxLength: ExperienceLimits.maxNoteLength,
            decoration: const InputDecoration(
              hintText: 'Describe the place/condition — not people. e.g. '
                  '"Well lit and busy, felt comfortable at night."',
            ),
          ),
          const SizedBox(height: 8),
          const _Label('Photos (optional)'),
          const SizedBox(height: 8),
          _PhotoRow(
            photos: _photos,
            onAdd: _addPhoto,
            onRemove: (i) => setState(() => _photos.removeAt(i)),
          ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _anonymous,
            activeThumbColor: AppColors.burgundy,
            onChanged: (v) => setState(() => _anonymous = v),
            title: const Text('Post anonymously'),
            subtitle: const Text('Your name will be hidden on this experience.'),
          ),
          const SizedBox(height: 16),
          GradientButton(
            label: 'Submit Experience',
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class _GuestBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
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
              'You are browsing as a guest. Sign in to share experiences.',
              style: TextStyle(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: AppColors.burgundy,
        ),
      );
}

class _TypeGrid extends StatelessWidget {
  const _TypeGrid({required this.selected, required this.onSelect});
  final ExperienceType? selected;
  final ValueChanged<ExperienceType> onSelect;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.0,
      children: ExperienceType.values.map((t) {
        final isSel = t == selected;
        return InkWell(
          onTap: () => onSelect(t),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(
              color: isSel
                  ? AppColors.burgundy.withValues(alpha: 0.12)
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSel ? AppColors.burgundy : AppColors.divider,
                width: isSel ? 2 : 1,
              ),
            ),
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(t.icon,
                    color: isSel ? AppColors.burgundy : AppColors.textPrimary,
                    size: 24),
                const SizedBox(height: 6),
                Text(
                  t.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isSel ? AppColors.burgundy : AppColors.textPrimary,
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

class _FeelingPicker extends StatelessWidget {
  const _FeelingPicker({required this.selected, required this.onSelect});
  final Feeling? selected;
  final ValueChanged<Feeling> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: Feeling.values.map((f) {
        final isSel = f == selected;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            onTap: () => onSelect(f),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: isSel
                    ? f.color.withValues(alpha: 0.14)
                    : AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSel ? f.color : AppColors.divider,
                  width: isSel ? 2 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(f.icon, color: f.color),
                  const SizedBox(width: 10),
                  Text(
                    f.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: isSel ? f.color : AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (isSel) Icon(Icons.check_circle, color: f.color, size: 20),
                ],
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
  final TimeOfDay4? value;
  final ValueChanged<TimeOfDay4> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: TimeOfDay4.values.map((t) {
        final isSel = t == value;
        return ChoiceChip(
          label: Text(t.label),
          selected: isSel,
          onSelected: (_) => onChanged(t),
          selectedColor: AppColors.burgundy.withValues(alpha: 0.14),
          labelStyle: TextStyle(
            color: isSel ? AppColors.burgundy : AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
          side: BorderSide(
            color: isSel ? AppColors.burgundy : AppColors.divider,
          ),
        );
      }).toList(),
    );
  }
}

class _TagsPicker extends StatelessWidget {
  const _TagsPicker({required this.selected, required this.onToggle});
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: ExperienceTag.values.map((t) {
        final isSel = selected.contains(t.id);
        return FilterChip(
          label: Text(t.label),
          selected: isSel,
          onSelected: (_) => onToggle(t.id),
          selectedColor: AppColors.burgundy.withValues(alpha: 0.14),
          checkmarkColor: AppColors.burgundy,
          labelStyle: TextStyle(
            color: isSel ? AppColors.burgundy : AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
          side: BorderSide(
            color: isSel ? AppColors.burgundy : AppColors.divider,
          ),
        );
      }).toList(),
    );
  }
}

class _PhotoRow extends StatelessWidget {
  const _PhotoRow({
    required this.photos,
    required this.onAdd,
    required this.onRemove,
  });
  final List<XFile> photos;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < photos.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(photos[i].path),
                      height: 84,
                      width: 84,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    top: 2,
                    right: 2,
                    child: InkWell(
                      onTap: () => onRemove(i),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        padding: const EdgeInsets.all(2),
                        child: const Icon(Icons.close,
                            size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (photos.length < ExperienceLimits.maxPhotos)
            InkWell(
              onTap: onAdd,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 84,
                width: 84,
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.divider),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo_outlined, color: AppColors.burgundy),
                    SizedBox(height: 4),
                    Text('Add', style: TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
