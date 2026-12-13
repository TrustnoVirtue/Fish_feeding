import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'services/app_preferences.dart';
import 'services/camera_analysis.dart';
import 'services/phone_camera_service.dart';

class TankCameraPage extends StatefulWidget {
  const TankCameraPage({super.key, this.cameraService});

  /// Injectable for tests; production creates its own service.
  final PhoneCameraService? cameraService;

  @override
  State<TankCameraPage> createState() => _TankCameraPageState();
}

class _TankCameraPageState extends State<TankCameraPage> {
  late final PhoneCameraService _camera;
  PhoneCameraSnapshot? _snapshot;
  String? _error;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    _camera = widget.cameraService ?? PhoneCameraService();
  }

  Future<void> _capture() async {
    if (_capturing) return;
    setState(() {
      _capturing = true;
      _error = null;
    });
    try {
      final snapshot = await _camera.capture();
      if (snapshot == null) {
        if (mounted) setState(() => _capturing = false);
        return;
      }
      try {
        await AppPreferences.setLastCameraFeatures(snapshot.features);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _capturing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = phoneCameraErrorMessage(error);
        _capturing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tank camera'),
            Text(
              'Phone camera - stays on this device',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.lightText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_snapshot == null)
            if (_error == null) _introCard() else _errorCard()
          else ...[
            _photoCard(_snapshot!),
            if (_error != null) ...[
              const SizedBox(height: 10),
              _banner(_error!),
            ],
            const SizedBox(height: 12),
            _featuresCard(_snapshot!.features),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _capturing ? null : _capture,
                icon: _capturing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Symbols.photo_camera, size: 18),
                label: Text(
                  _capturing ? 'Opening camera...' : 'Take another photo',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _introCard() {
    return Column(
      children: [
        AppCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: AppTheme.primaryLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Symbols.photo_camera,
                  size: 30,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              const Text('Take a tank photo', style: AppTheme.title),
              const SizedBox(height: 6),
              Text(
                'Open your phone camera and take a clear photo of the water. '
                'The photo stays on this phone and is reduced to simple '
                'visual indicators for the AI.',
                textAlign: TextAlign.center,
                style: AppTheme.caption.copyWith(height: 1.4),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _capturing ? null : _capture,
                  icon: _capturing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.photo_camera, size: 18),
                  label: Text(
                    _capturing ? 'Opening camera...' : 'Open camera',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Symbols.lock,
                    size: 17,
                    color: AppTheme.success,
                  ),
                  const SizedBox(width: 8),
                  const Text('Private by default', style: AppTheme.title),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Only brightness, contrast, sharpness and color balance are '
                'kept for summaries. The photo is never uploaded and the AI '
                'does not recognize fish or objects.',
                style: AppTheme.caption.copyWith(height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorCard() {
    return AppCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: AppTheme.warningLight,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Symbols.no_photography,
              color: AppTheme.warning,
              size: 28,
            ),
          ),
          const SizedBox(height: 12),
          const Text('Camera unavailable', style: AppTheme.title),
          const SizedBox(height: 6),
          Text(
            _error ?? 'No photo was taken.',
            textAlign: TextAlign.center,
            style: AppTheme.caption.copyWith(height: 1.4),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _capturing ? null : _capture,
              icon: const Icon(Symbols.refresh, size: 18),
              label: const Text('Try again'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoCard(PhoneCameraSnapshot snapshot) {
    final features = snapshot.features;
    final aspect = features.height == 0
        ? 4 / 3
        : (features.width / features.height).clamp(0.75, 1.8);
    return AppCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: aspect.toDouble(),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image.memory(
                  snapshot.bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stack) => Container(
                    color: AppTheme.notWhite,
                    alignment: Alignment.center,
                    child: Text(
                      'Could not render the photo',
                      style: AppTheme.caption,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.successLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: AppTheme.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'PHONE PHOTO',
                      style: AppTheme.caption.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.success,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                '${features.width}x${features.height} • '
                '${_ago(features.capturedAt)}',
                style: AppTheme.caption.copyWith(fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _banner(String message) {
    return AppCard(
      color: AppTheme.warningLight,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Symbols.info, size: 16, color: AppTheme.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Keeping the last photo. $message',
              style: AppTheme.caption.copyWith(color: AppTheme.darkText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _featuresCard(CameraFeatures features) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Symbols.auto_awesome,
                size: 17,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 8),
              const Text('What the AI sees', style: AppTheme.title),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primaryLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'INDICATORS',
                  style: AppTheme.caption.copyWith(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'The photo is decoded on this phone into simple visual indicators. '
            'Qwen uses them as hints alongside the sensors; it does not '
            'recognize objects or fish.',
            style: AppTheme.caption.copyWith(height: 1.4),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _featureChip(
                Symbols.brightness_6,
                'Brightness',
                '${features.meanBrightness.toStringAsFixed(0)} '
                    '(${features.brightnessLabel})',
              ),
              _featureChip(
                Symbols.contrast,
                'Contrast',
                '${features.contrast.toStringAsFixed(0)} '
                    '(${features.contrastLabel})',
              ),
              _featureChip(
                Symbols.blur_on,
                'Sharpness',
                '${features.sharpness.toStringAsFixed(1)} '
                    '(${features.sharpnessLabel})',
              ),
              _featureChip(Symbols.palette, 'Color', features.colorLabel),
            ],
          ),
        ],
      ),
    );
  }

  Widget _featureChip(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.notWhite,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.grey),
          const SizedBox(width: 6),
          Text(
            '$label ',
            style: AppTheme.caption.copyWith(
              fontSize: 10.5,
              color: AppTheme.lightText,
            ),
          ),
          Text(
            value,
            style: AppTheme.caption.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.darkText,
            ),
          ),
        ],
      ),
    );
  }

  String _ago(DateTime at) {
    final diff = DateTime.now().difference(at);
    if (diff.isNegative || diff.inSeconds < 5) return 'just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    return '${diff.inMinutes}m ago';
  }
}
