import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/util/QrProfileLinkHelper.dart';

/// Fullscreen QR Code Camera Scanner & Image Gallery QR Analyzer Page.
/// Scans profile QR codes via live camera feed (Front/Back) or uploaded image from gallery.
/// Supports Screen Flash Light for devices without rear camera flash or when using front camera.
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage>
    with SingleTickerProviderStateMixin {
  final MobileScannerController _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    torchEnabled: false,
  );

  late final AnimationController _scanAnimController;
  late final Animation<double> _scanLineAnim;

  bool _isTorchOn = false;
  bool _isScreenFlashOn = false;
  bool _isFrontCamera = false;
  bool _hasScanned = false;
  bool _analyzingImage = false;

  @override
  void initState() {
    super.initState();
    _scanAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _scanLineAnim = CurvedAnimation(
      parent: _scanAnimController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _scanAnimController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasScanned) return;

    final List<Barcode> barcodes = capture.barcodes;
    for (final barcode in barcodes) {
      final rawValue = barcode.rawValue;
      if (rawValue == null || rawValue.isEmpty) continue;

      final username = QrProfileLinkHelper.extractUsername(rawValue);
      if (username != null && username.isNotEmpty) {
        setState(() => _hasScanned = true);
        Navigator.pop(context, username);
        break;
      }
    }
  }

  Future<void> _toggleCameraFacing() async {
    await _scannerController.switchCamera();
    setState(() {
      _isFrontCamera = !_isFrontCamera;
      if (_isFrontCamera && _isTorchOn) {
        _isTorchOn = false;
        _isScreenFlashOn = true;
      } else if (!_isFrontCamera) {
        _isScreenFlashOn = false;
      }
    });
  }

  Future<void> _toggleFlash() async {
    if (_isFrontCamera) {
      setState(() => _isScreenFlashOn = !_isScreenFlashOn);
    } else {
      try {
        await _scannerController.toggleTorch();
        setState(() => _isTorchOn = !_isTorchOn);
      } catch (_) {
        // Fallback to Screen Flash Light if hardware torch fails or unavailable
        setState(() => _isScreenFlashOn = !_isScreenFlashOn);
      }
    }
  }

  Future<void> _pickAndAnalyzeImage() async {
    if (_analyzingImage || _hasScanned) return;
    setState(() => _analyzingImage = true);

    try {
      final ImagePicker picker = ImagePicker();
      final XFile? file = await picker.pickImage(source: ImageSource.gallery);

      if (file == null) {
        setState(() => _analyzingImage = false);
        return;
      }

      final BarcodeCapture? capture =
          await _scannerController.analyzeImage(file.path);

      if (!mounted) return;

      if (capture != null && capture.barcodes.isNotEmpty) {
        for (final barcode in capture.barcodes) {
          final rawValue = barcode.rawValue;
          if (rawValue == null || rawValue.isEmpty) continue;

          final username = QrProfileLinkHelper.extractUsername(rawValue);
          if (username != null && username.isNotEmpty) {
            setState(() => _hasScanned = true);
            Navigator.pop(context, username);
            return;
          }
        }
      }

      if (!mounted) return;
      final lang = context.read<LanguageProvider>();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            lang.tr('qr_not_found'),
            style: const TextStyle(fontWeight: FontWeight.w500, height: 1.35),
          ),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } catch (e) {
      debugPrint('QrScannerPage: Error analyzing gallery image: $e');
    } finally {
      if (mounted) setState(() => _analyzingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final lang = context.watch<LanguageProvider>();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // ── 1. Camera View ──────────────────────────────────────────────
          MobileScanner(
            controller: _scannerController,
            onDetect: _onDetect,
            errorBuilder: (context, error, child) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.camera_alt_outlined,
                        size: 54,
                        color: Colors.white54,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        lang.tr('qr_camera_error'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.tonal(
                        onPressed: () => _scannerController.start(),
                        child: Text(lang.tr('try_again')),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // ── 2. Screen Flash Light Overlay (For Front Camera / Hardware Fallback) ──
          if (_isScreenFlashOn)
            IgnorePointer(
              child: Container(
                color: Colors.white.withValues(alpha: 0.88),
              ),
            ),

          // ── 3. Animated Scanner Frame & Laser Line ───────────────────────
          Center(
            child: AnimatedBuilder(
              animation: _scanLineAnim,
              builder: (context, _) {
                final accentColor =
                    _isScreenFlashOn ? Colors.pinkAccent : colors.primary;
                final pulseAlpha = 0.25 + (_scanLineAnim.value * 0.25);
                return Container(
                  width: 260,
                  height: 260,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: accentColor,
                      width: 3.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accentColor.withValues(alpha: pulseAlpha),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(25),
                    child: Stack(
                      children: [
                        Positioned(
                          left: 14,
                          right: 14,
                          top: 16 + (_scanLineAnim.value * (260 - 38)),
                          child: Container(
                            height: 3.5,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              gradient: LinearGradient(
                                colors: [
                                  accentColor.withValues(alpha: 0.0),
                                  accentColor,
                                  Colors.white,
                                  accentColor,
                                  accentColor.withValues(alpha: 0.0),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accentColor.withValues(alpha: 0.85),
                                  blurRadius: 12,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // ── 4. Top Header Bar ───────────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  // Back Button
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.4),
                        child: IconButton(
                          icon: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // AppBar Title
                  Expanded(
                    child: Text(
                      lang.tr('scan_qr_code'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        height: 1.35,
                        shadows: [
                          Shadow(
                            offset: Offset(0, 1),
                            blurRadius: 4,
                            color: Colors.black54,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Right Action Controls: Switch Camera + Gallery Upload + Flash Toggle
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Switch Camera (Front / Back)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.4),
                            child: IconButton(
                              tooltip: lang.tr('qr_switch_camera'),
                              icon: Icon(
                                Icons.cameraswitch_rounded,
                                color: _isFrontCamera
                                    ? Colors.pinkAccent
                                    : Colors.white,
                                size: 20,
                              ),
                              onPressed: _toggleCameraFacing,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Upload Image from Gallery
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.4),
                            child: IconButton(
                              tooltip: lang.tr('qr_upload_image'),
                              icon: _analyzingImage
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.photo_library_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                              onPressed: _pickAndAnalyzeImage,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Flash Light Toggle
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.4),
                            child: IconButton(
                              tooltip: _isFrontCamera
                                  ? lang.tr('qr_screen_flash')
                                  : lang.tr('qr_camera_flash'),
                              icon: Icon(
                                (_isTorchOn || _isScreenFlashOn)
                                    ? Icons.flash_on_rounded
                                    : Icons.flash_off_rounded,
                                color: (_isTorchOn || _isScreenFlashOn)
                                    ? Colors.amberAccent
                                    : Colors.white,
                                size: 20,
                              ),
                              onPressed: _toggleFlash,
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

          // ── 5. Bottom Hint & Quick Action Card ───────────────────────────
          Positioned(
            left: 24,
            right: 24,
            bottom: 48,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.qr_code_scanner_rounded,
                        color: colors.primary,
                        size: 26,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _isFrontCamera
                              ? lang.tr('qr_hint_front')
                              : lang.tr('qr_hint_back'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            height: 1.35,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Gallery Button
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _pickAndAnalyzeImage,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.photo_library_rounded,
                                color: Colors.white,
                                size: 15,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                lang.tr('qr_gallery'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
