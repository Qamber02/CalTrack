import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/theme/tokens.dart';

enum CaptureOption { takePhoto, pickGallery, manualEntry }

abstract final class ImageCaptureHelper {
  static Future<File?> pickFromGallery() async {
    final picker = ImagePicker();
    final XFile? xFile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
    );
    if (xFile == null) return null;
    return File(xFile.path);
  }

  static Future<File?> captureFromCamera() async {
    final picker = ImagePicker();
    final XFile? xFile = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 90,
    );
    if (xFile == null) return null;
    return File(xFile.path);
  }
}

class CaptureSheet extends StatefulWidget {
  const CaptureSheet({
    super.key,
    required this.onFileCaptured,
    required this.onManualEntrySelected,
  });

  final void Function(File file, bool isLabelMode) onFileCaptured;
  final VoidCallback onManualEntrySelected;

  @override
  State<CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends State<CaptureSheet> {
  bool _isLabelMode = false;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = context.text;
    final AppColors colors = context.colors;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(Space.sm),
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: Icon(
                    _isLabelMode ? Icons.qr_code_scanner_rounded : Icons.center_focus_strong_rounded,
                    color: colors.accent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _isLabelMode ? 'Scan Nutrition Label' : 'Scan a meal',
                        style: textTheme.titleLarge,
                      ),
                      Text(
                        _isLabelMode
                            ? 'AI reads printed label facts directly'
                            : 'AI estimates food items and portions',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            SegmentedButton<bool>(
              segments: const <ButtonSegment<bool>>[
                ButtonSegment<bool>(
                  value: false,
                  label: Text('Plate Photo'),
                  icon: Icon(Icons.restaurant_rounded, size: 18),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text('Nutrition Label'),
                  icon: Icon(Icons.qr_code_scanner_rounded, size: 18),
                ),
              ],
              selected: <bool>{_isLabelMode},
              onSelectionChanged: (Set<bool> sel) {
                setState(() {
                  _isLabelMode = sel.first;
                });
              },
            ),
            const SizedBox(height: Space.lg),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.xl,
                  vertical: Space.md + 2,
                ),
              ),
              onPressed: () async {
                Navigator.pop(context);
                final File? file = await ImageCaptureHelper.captureFromCamera();
                if (file != null) widget.onFileCaptured(file, _isLabelMode);
              },
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('Take photo with Camera'),
            ),
            const SizedBox(height: Space.md),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.xl,
                  vertical: Space.md + 2,
                ),
              ),
              onPressed: () async {
                Navigator.pop(context);
                final File? file = await ImageCaptureHelper.pickFromGallery();
                if (file != null) widget.onFileCaptured(file, _isLabelMode);
              },
              icon: const Icon(Icons.photo_library_rounded),
              label: const Text('Choose from Photo Gallery'),
            ),
            const SizedBox(height: Space.md),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.onManualEntrySelected();
              },
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Add items manually'),
            ),
            const SizedBox(height: Space.md),
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      'Tip: Ensure good lighting and include the full plate for best accuracy.',
                      style: textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
