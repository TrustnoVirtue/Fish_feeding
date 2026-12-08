import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'services/app_preferences.dart';
import 'services/camera_service.dart';
import 'settings_page.dart';

class TankCameraPage extends StatefulWidget {
  const TankCameraPage({super.key, this.uid, this.cameraService});

  final String? uid;

  /// Injectable for tests; production creates its own service.
  final CameraService? cameraService;

  @override
  State<TankCameraPage> createState() => _TankCameraPageState();
}

class _TankCameraPageState extends State<TankCameraPage>
    with WidgetsBindingObserver {
  late final CameraService _camera;
  late final bool _ownsCamera;
  Timer? _timer;
  String _url = '';
  CameraSnapshot? _snapshot;
  String? _error;
  bool _loading = true;
  bool _fetching = false;

  @override
  void initState() {
    super.initState();
    _ownsCamera = widget.cameraService == null;
    _camera = widget.cameraService ?? CameraService();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    if (_ownsCamera) _camera.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startTimer();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> _load() async {
    var url = '';
    try {
      url = await AppPreferences.cameraUrl();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _url = url;
      _loading = url.isNotEmpty;
    });
    if (url.isNotEmpty) {
      await _refresh();
      if (!mounted) return;
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (!mounted || _url.isEmpty) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_fetching || _url.isEmpty) return;
    _fetching = true;
    try {
      final snapshot = await _camera.fetch(_url);
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = cameraErrorMessage(error);
        _loading = false;
      });
    } finally {
      _fetching = false;
    }
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => SettingsPage(uid: widget.uid)),
    );
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final host = Uri.tryParse(_url)?.host ?? '';
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tank camera'),
            Text(
              _url.isEmpty ? 'ESP32 snapshot' : (host.isEmpty ? 'ESP32 snapshot' : host),
              style: const TextStyle(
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
          if (_url.isEmpty)
            _emptyState()
          else ...[
            if (_loading && _snapshot == null)
              _loadingCard()
            else if (_snapshot == null)
              _errorCard()
            else
              _imageCard(_snapshot!),
            if (_snapshot != null && _error != null) ...[
              const SizedBox(height: 10),
              _reconnectBanner(),
            ],
            if (_snapshot != null) ...[
              const SizedBox(height: 12),
              _featuresCard(_snapshot!.features),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _fetching ? null : _refresh,
                    icon: const Icon(Symbols.refresh, size: 18),
                    label: Text(_fetching ? 'Refreshing...' : 'Refresh now'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _openSettings,
                    icon: const Icon(Symbols.settings, size: 18),
                    label: const Text('Camera URL'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyState() {
    return AppCard(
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
          const Text('No camera yet', style: AppTheme.title),
          const SizedBox(height: 6),
          Text(
            'Add the ESP32 snapshot URL in Settings, then come back here.',
            textAlign: TextAlign.center,
            style: AppTheme.caption.copyWith(height: 1.4),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _openSettings,
              icon: const Icon(Symbols.settings, size: 18),
              label: const Text('Open Settings'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadingCard() {
    return AppCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.notWhite,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Center(
                child: CircularProgressIndicator(color: AppTheme.primary),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text('Connecting to the camera...', style: AppTheme.caption),
          const SizedBox(height: 6),
        ],
      ),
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
              Symbols.wifi_off,
              color: AppTheme.warning,
              size: 28,
            ),
          ),
          const SizedBox(height: 12),
          const Text('Camera offline', style: AppTheme.title),
          const SizedBox(height: 6),
          Text(
            _error ?? 'No snapshot received.',
            textAlign: TextAlign.center,
            style: AppTheme.caption.copyWith(height: 1.4),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _refresh,
                  child: const Text('Retry'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: _openSettings,
                  child: const Text('Settings'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _imageCard(CameraSnapshot snapshot) {
    final features = snapshot.features;
    final aspect = features.height == 0
        ? 4 / 3
        : (features.width / features.height).clamp(0.75, 1.8);
    final live = _error == null;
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
                    child: Text('Could not render the snapshot',
                        style: AppTheme.caption),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: live ? AppTheme.successLight : AppTheme.warningLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: live ? AppTheme.success : AppTheme.warning,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      live ? 'LIVE' : 'RECONNECTING',
                      style: AppTheme.caption.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: live ? AppTheme.success : AppTheme.warning,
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
              const SizedBox(width: 4),
              IconButton(
                onPressed: _fetching ? null : _refresh,
                tooltip: 'Refresh snapshot',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Symbols.refresh, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _reconnectBanner() {
    return AppCard(
      color: AppTheme.warningLight,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Symbols.wifi_off, size: 16, color: AppTheme.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${_error ?? 'Reconnecting...'} Showing the last snapshot.',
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
            'The snapshot is decoded on this phone into simple visual indicators. '
            'Qwen uses them as hints alongside the sensors; it does not recognize '
            'objects or fish.',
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
                '${features.meanBrightness.toStringAsFixed(0)} (${features.brightnessLabel})',
              ),
              _featureChip(
                Symbols.contrast,
                'Contrast',
                '${features.contrast.toStringAsFixed(0)} (${features.contrastLabel})',
              ),
              _featureChip(
                Symbols.blur_on,
                'Sharpness',
                '${features.sharpness.toStringAsFixed(1)} (${features.sharpnessLabel})',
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
