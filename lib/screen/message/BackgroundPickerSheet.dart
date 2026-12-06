import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../provider/AuthProvider.dart';
import '../../provider/ConversationProvider.dart';
import '../../service/ChatAppearanceService.dart';
import '../../util/ConversationBackgroundTemplates.dart';

class BackgroundPickerSheet extends StatefulWidget {
  final String conversationId;
  final String? initialTemplate;

  const BackgroundPickerSheet({
    super.key,
    required this.conversationId,
    required this.initialTemplate,
  });

  static Future<void> show(
    BuildContext context, {
    required String conversationId,
    required String? initialTemplate,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => BackgroundPickerSheet(
        conversationId: conversationId,
        initialTemplate: initialTemplate,
      ),
    );
  }

  @override
  State<BackgroundPickerSheet> createState() => _BackgroundPickerSheetState();
}

class _BackgroundPickerSheetState extends State<BackgroundPickerSheet> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _urlController = TextEditingController();

  late int _activeTab; // 0 = Templates, 1 = Colors, 2 = Photo
  String? _draftTemplate;
  bool _isGradientMode = false;
  int _editingGradientStop = 0; // 0 = start color, 1 = end color
  Color _primaryColor = const Color(0xFFFFF0F5);
  Color _secondaryColor = const Color(0xFFFFD6E6);
  double _photoBlur = 6.0;

  bool _isUploadingPhoto = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTemplate?.trim();
    _draftTemplate = (initial == null || initial.isEmpty) ? null : initial;

    final linear = ConversationBackgroundTemplates.parseLinearGradient(initial);
    final hex = ConversationBackgroundTemplates.parseHexColor(initial);
    final imageSpec = ConversationBackgroundTemplates.parseImageSpec(initial);

    if (linear != null) {
      _activeTab = 1;
      _isGradientMode = true;
      _primaryColor = linear[0];
      _secondaryColor = linear[1];
    } else if (hex != null) {
      _activeTab = 1;
      _isGradientMode = false;
      _primaryColor = hex;
      _secondaryColor = Color.lerp(hex, Colors.white, 0.35) ?? hex;
    } else if (imageSpec != null) {
      _activeTab = 2;
      _urlController.text = imageSpec.url;
      _photoBlur = imageSpec.blur;
    } else {
      _activeTab = 0;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _syncColorDraft() {
    setState(() {
      _draftTemplate = _isGradientMode
          ? ConversationBackgroundTemplates.encodeLinearGradient(
              _primaryColor,
              _secondaryColor,
            )
          : ConversationBackgroundTemplates.toHex(_primaryColor);
    });
  }

  void _syncPhotoDraft([String? explicitUrl]) {
    final rawUrl = (explicitUrl ?? _urlController.text).trim();
    if (!ConversationBackgroundTemplates.isImageUrl(rawUrl)) return;
    final clean =
        ConversationBackgroundTemplates.parseImageSpec(rawUrl)?.url ?? rawUrl;
    setState(() {
      _urlController.text = clean;
      _draftTemplate = ConversationBackgroundTemplates.encodeImageSpec(
        clean,
        blur: _photoBlur,
      );
    });
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    if (_isUploadingPhoto || _isSaving) return;
    final picked = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1600,
    );
    if (picked == null || !mounted) return;

    setState(() => _isUploadingPhoto = true);
    final bytes = await picked.readAsBytes();
    if (!mounted) return;

    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    final uploadedUrl = await convos.uploadBackgroundImage(
      auth,
      bytes,
      picked.name,
    );

    if (!mounted) return;
    setState(() => _isUploadingPhoto = false);

    if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
      _syncPhotoDraft(uploadedUrl);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to upload photo. Please try again.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _applyBackground(String? value) async {
    if (_isSaving || _isUploadingPhoto) return;
    setState(() => _isSaving = true);

    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    final ok = await convos.updateBackgroundTemplate(
      auth,
      widget.conversationId,
      value,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (value == null || value.isEmpty
                  ? 'Chat background reset to default'
                  : 'Chat background updated')
              : 'Failed to update chat background',
        ),
        backgroundColor: ok ? Colors.pinkAccent : Colors.redAccent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = Theme.of(context).cardColor;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Chat Background',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    ConversationBackgroundTemplates.describe(_draftTemplate),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.pinkAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Live Mini Chat Preview
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  height: 132,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isDark
                          ? Colors.white12
                          : Colors.black.withValues(alpha: 0.08),
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17),
                    child: ConversationBackgroundView(
                      template: _draftTemplate,
                      fallbackColor: ChatAppearanceService.backgroundColor.value,
                      isDark: isDark,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF2B2B31)
                                      : Colors.white.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.08,
                                      ),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: Text(
                                  'Hey! How does this look?',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.pinkAccent,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Text(
                                  'Looks great ✨',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // 3-Tab Mode Selector: Templates | Colors | Photo
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white10 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _buildModeTab(
                      index: 0,
                      icon: Icons.auto_awesome_outlined,
                      label: 'Templates',
                    ),
                    _buildModeTab(
                      index: 1,
                      icon: Icons.palette_outlined,
                      label: 'Colors',
                    ),
                    _buildModeTab(
                      index: 2,
                      icon: Icons.photo_library_outlined,
                      label: 'Photo',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_activeTab == 0) _buildTemplatesTab(isDark),
              if (_activeTab == 1) _buildColorsTab(isDark),
              if (_activeTab == 2) _buildPhotoTab(isDark),

              const SizedBox(height: 18),
              Row(
                children: [
                  if ((widget.initialTemplate ?? '').isNotEmpty ||
                      _draftTemplate != null) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          side: const BorderSide(color: Colors.redAccent),
                          foregroundColor: Colors.redAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: (_isSaving || _isUploadingPhoto)
                            ? null
                            : () => _applyBackground(null),
                        icon: const Icon(Icons.layers_clear_outlined, size: 18),
                        label: const Text('Reset'),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        backgroundColor: Colors.pinkAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: (_isSaving || _isUploadingPhoto)
                          ? null
                          : () => _applyBackground(_draftTemplate),
                      child: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Apply Background',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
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

  Widget _buildModeTab({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final selected = _activeTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Colors.pinkAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : Colors.grey.shade600,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : Colors.grey.shade700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTemplatesTab(bool isDark) {
    final patternTemplates = ConversationBackgroundTemplates.presets
        .where((p) => p.pattern != BackgroundPatternType.none)
        .toList();
    final gradientTemplates = ConversationBackgroundTemplates.presets
        .where((p) => p.pattern == BackgroundPatternType.none)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'App Wallpapers',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: patternTemplates.length + 1,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.85,
          ),
          itemBuilder: (context, index) {
            if (index == 0) {
              final isSelected = _draftTemplate == null;
              return _buildTemplateCard(
                label: 'Default',
                selected: isSelected,
                onTap: () => setState(() => _draftTemplate = null),
                preview: ConversationBackgroundView(
                  template: null,
                  fallbackColor: ChatAppearanceService.backgroundColor.value,
                  isDark: isDark,
                  child: Center(
                    child: Icon(
                      isSelected
                          ? Icons.check_circle
                          : Icons.format_color_reset_outlined,
                      color: isSelected ? Colors.pinkAccent : Colors.grey,
                      size: 20,
                    ),
                  ),
                ),
              );
            }
            final preset = patternTemplates[index - 1];
            final isSelected = _draftTemplate == preset.id;
            return _buildTemplateCard(
              label: preset.label,
              selected: isSelected,
              onTap: () => setState(() => _draftTemplate = preset.id),
              preview: ConversationBackgroundView(
                template: preset.id,
                fallbackColor: ChatAppearanceService.backgroundColor.value,
                isDark: isDark,
                child: isSelected
                    ? const Center(
                        child: Icon(
                          Icons.check_circle,
                          color: Colors.pinkAccent,
                          size: 22,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        const Text(
          'Soft Gradients',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final preset in gradientTemplates)
              SizedBox(
                width: 72,
                height: 82,
                child: _buildTemplateCard(
                  label: preset.label,
                  selected: _draftTemplate == preset.id,
                  onTap: () => setState(() => _draftTemplate = preset.id),
                  preview: ConversationBackgroundView(
                    template: preset.id,
                    fallbackColor: ChatAppearanceService.backgroundColor.value,
                    isDark: isDark,
                    child: _draftTemplate == preset.id
                        ? const Center(
                            child: Icon(
                              Icons.check_circle,
                              color: Colors.pinkAccent,
                              size: 20,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildTemplateCard({
    required String label,
    required bool selected,
    required Widget preview,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected ? Colors.pinkAccent : Colors.grey.shade300,
                    width: selected ? 2.5 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: preview,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              color: selected ? Colors.pinkAccent : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorsTab(bool isDark) {
    final activeColor =
        (_isGradientMode && _editingGradientStop == 1)
            ? _secondaryColor
            : _primaryColor;
    final hsl = HSLColor.fromColor(activeColor);

    void updateActiveColor(Color next) {
      if (_isGradientMode && _editingGradientStop == 1) {
        _secondaryColor = next;
      } else {
        _primaryColor = next;
      }
      _syncColorDraft();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Solid vs 2-Color Gradient Switch
        Row(
          children: [
            ChoiceChip(
              label: const Text('Solid Color'),
              selected: !_isGradientMode,
              selectedColor: Colors.pinkAccent.withValues(alpha: 0.18),
              onSelected: (_) {
                _isGradientMode = false;
                _editingGradientStop = 0;
                _syncColorDraft();
              },
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('2-Color Gradient'),
              selected: _isGradientMode,
              selectedColor: Colors.pinkAccent.withValues(alpha: 0.18),
              onSelected: (_) {
                _isGradientMode = true;
                _syncColorDraft();
              },
            ),
          ],
        ),
        if (_isGradientMode) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              _buildGradientStopChip(
                label: 'Start Color',
                color: _primaryColor,
                selected: _editingGradientStop == 0,
                onTap: () => setState(() => _editingGradientStop = 0),
              ),
              const SizedBox(width: 10),
              _buildGradientStopChip(
                label: 'End Color',
                color: _secondaryColor,
                selected: _editingGradientStop == 1,
                onTap: () => setState(() => _editingGradientStop = 1),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),

        // Quick Swatches
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final swatch in ConversationBackgroundTemplates.colorSwatches)
              GestureDetector(
                onTap: () => updateActiveColor(swatch),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: swatch,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: activeColor.toARGB32() == swatch.toARGB32()
                          ? Colors.pinkAccent
                          : Colors.grey.shade400,
                      width: activeColor.toARGB32() == swatch.toARGB32()
                          ? 2.5
                          : 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // Custom Hue & Lightness Sliders
        _buildColorSliderRow(
          label: 'Hue',
          value: hsl.hue,
          max: 360,
          gradientColors: const [
            Color(0xFFFF0000),
            Color(0xFFFFFF00),
            Color(0xFF00FF00),
            Color(0xFF00FFFF),
            Color(0xFF0000FF),
            Color(0xFFFF00FF),
            Color(0xFFFF0000),
          ],
          onChanged: (v) => updateActiveColor(hsl.withHue(v).toColor()),
        ),
        const SizedBox(height: 8),
        _buildColorSliderRow(
          label: 'Tone',
          value: hsl.lightness,
          max: 1.0,
          gradientColors: [
            hsl.withLightness(0.12).toColor(),
            hsl.withLightness(0.55).toColor(),
            hsl.withLightness(0.96).toColor(),
          ],
          onChanged: (v) =>
              updateActiveColor(hsl.withLightness(v.clamp(0.08, 0.97)).toColor()),
        ),
      ],
    );
  }

  Widget _buildGradientStopChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? Colors.pinkAccent : Colors.grey.shade300,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black12),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildColorSliderRow({
    required String label,
    required double value,
    required double max,
    required List<Color> gradientColors,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Container(
            height: 28,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: gradientColors),
            ),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 28,
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbColor: Colors.white,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: value.clamp(0.0, max),
                min: 0.0,
                max: max,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoTab(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _isUploadingPhoto
                    ? null
                    : () => _pickAndUploadPhoto(ImageSource.gallery),
                icon: const Icon(
                  Icons.photo_library_outlined,
                  color: Colors.pinkAccent,
                ),
                label: const Text('Gallery'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _isUploadingPhoto
                    ? null
                    : () => _pickAndUploadPhoto(ImageSource.camera),
                icon: const Icon(
                  Icons.camera_alt_outlined,
                  color: Colors.pinkAccent,
                ),
                label: const Text('Camera'),
              ),
            ),
          ],
        ),
        if (_isUploadingPhoto) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(color: Colors.pinkAccent),
          const SizedBox(height: 6),
          const Text(
            'Uploading photo...',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
        const SizedBox(height: 14),
        TextField(
          controller: _urlController,
          decoration: InputDecoration(
            labelText: 'Or paste image URL',
            hintText: 'https://...',
            filled: true,
            fillColor: isDark ? Colors.white10 : Colors.grey.shade50,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            suffixIcon: IconButton(
              tooltip: 'Preview URL',
              icon: const Icon(Icons.visibility_outlined, color: Colors.pinkAccent),
              onPressed: () {
                final v = _urlController.text.trim();
                if (v.isEmpty) return;
                _syncPhotoDraft(v);
              },
            ),
          ),
          onSubmitted: (v) {
            final trimmed = v.trim();
            if (trimmed.isNotEmpty) {
              _syncPhotoDraft(trimmed);
            }
          },
        ),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Blur Photo (ព្រាលរូបភាព)',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            _photoBlur > 0.5
                ? 'Helps chat messages stay easy to read'
                : 'Original sharp photo',
            style: const TextStyle(fontSize: 11.5, color: Colors.grey),
          ),
          value: _photoBlur > 0.5,
          activeTrackColor: Colors.pinkAccent,
          onChanged: (enabled) {
            setState(() => _photoBlur = enabled ? 6.0 : 0.0);
            _syncPhotoDraft();
          },
        ),
        if (_photoBlur > 0.5)
          Row(
            children: [
              const Text(
                'Blur',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              Expanded(
                child: Slider(
                  value: _photoBlur.clamp(1.0, 20.0),
                  min: 1.0,
                  max: 20.0,
                  activeColor: Colors.pinkAccent,
                  onChanged: (v) {
                    setState(() => _photoBlur = v);
                    _syncPhotoDraft();
                  },
                ),
              ),
              Text(
                '${_photoBlur.round()}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
      ],
    );
  }
}
