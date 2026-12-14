import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'models/fish_analysis.dart';
import 'services/app_preferences.dart';
import 'services/fish_analysis_service.dart';
import 'services/gemini_service.dart';
import 'services/live_camera_service.dart';
import 'services/photo_library.dart';
import 'settings_page.dart';

class TankCameraPage extends StatefulWidget {
  const TankCameraPage({
    super.key,
    this.camera,
    this.analyzer,
    this.photoLibrary,
    this.modelLoader,
  });

  /// Injectable for tests; production creates a phone camera.
  final LiveCamera? camera;

  /// Injectable for tests; production uses Gemini multimodal.
  final FishAnalyzer? analyzer;

  /// Injectable for tests; production saves to the phone gallery.
  final PhotoLibrary? photoLibrary;

  /// Injectable for tests; defaults to the saved Gemini model.
  final Future<String> Function()? modelLoader;

  @override
  State<TankCameraPage> createState() => _TankCameraPageState();
}

enum _CameraPhase { starting, ready, error }

class _TankCameraPageState extends State<TankCameraPage>
    with WidgetsBindingObserver {
  late final LiveCamera _camera;
  late final FishAnalyzer _analyzer;
  late final PhotoLibrary _photoLibrary;
  _CameraPhase _phase = _CameraPhase.starting;
  String? _cameraError;
  FishAnalysis? _analysis;
  String? _analysisError;
  String? _photoError;
  bool _analyzing = false;
  bool _savingPhoto = false;
  bool _hasKey = false;
  bool _keyChecked = false;
  String _model = AppPreferences.defaultGeminiModel;

  bool get _canAnalyze =>
      _phase == _CameraPhase.ready &&
      _keyChecked &&
      !_analyzing &&
      !_savingPhoto;

  bool get _canTakePhoto =>
      _phase == _CameraPhase.ready && !_analyzing && !_savingPhoto;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera = widget.camera ?? PhoneLiveCamera();
    _analyzer = widget.analyzer ?? GeminiFishAnalyzer();
    _photoLibrary = widget.photoLibrary ?? const GalleryPhotoLibrary();
    unawaited(_startCamera());
    unawaited(_loadState());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_camera.pausePreview());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_camera.resumePreview());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _analyzer.dispose();
    unawaited(_camera.dispose());
    super.dispose();
  }

  Future<void> _startCamera() async {
    if (mounted) {
      setState(() {
        _phase = _CameraPhase.starting;
        _cameraError = null;
      });
    }
    try {
      await _camera.initialize();
      if (!mounted) return;
      setState(() => _phase = _CameraPhase.ready);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _CameraPhase.error;
        _cameraError = liveCameraErrorMessage(error);
      });
    }
  }

  Future<void> _loadState() async {
    FishAnalysis? saved;
    try {
      saved = await AppPreferences.lastFishAnalysis();
    } catch (_) {
      saved = null;
    }

    var model = AppPreferences.defaultGeminiModel;
    try {
      model = await (widget.modelLoader ?? AppPreferences.geminiModel)();
    } catch (_) {
      // Keep the default model.
    }

    var hasKey = false;
    try {
      hasKey = await _analyzer.hasKey();
    } catch (_) {
      hasKey = false;
    }
    if (!mounted) return;
    setState(() {
      _analysis = saved;
      _model = model;
      _hasKey = hasKey;
      _keyChecked = true;
    });
  }

  Future<void> _refreshKey() async {
    var hasKey = false;
    try {
      hasKey = await _analyzer.hasKey();
    } catch (_) {
      hasKey = false;
    }
    if (!mounted) return;
    setState(() => _hasKey = hasKey);
  }

  Future<void> _openSettings() async {
    await _camera.pausePreview();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
    if (!mounted) return;
    await _camera.resumePreview();
    await _refreshKey();
  }

  Future<void> _analyze() async {
    if (!_canAnalyze) return;
    if (!_hasKey) {
      await _openSettings();
      return;
    }

    setState(() {
      _analyzing = true;
      _analysisError = null;
      _photoError = null;
    });

    CameraFrame frame;
    try {
      frame = await _camera.capture();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _analysisError = liveCameraErrorMessage(error);
      });
      return;
    }

    try {
      final analysis = await _analyzer.analyze(
        frame.bytes,
        mimeType: frame.mimeType,
        model: _model,
      );
      try {
        await AppPreferences.setLastFishAnalysis(analysis);
      } catch (_) {
        // The analysis still renders for this session.
      }
      if (!mounted) return;
      setState(() {
        _analysis = analysis;
        _analyzing = false;
      });
    } on GeminiException catch (error) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _analysisError = error.message;
        if (error.kind == GeminiErrorKind.missingKey ||
            error.kind == GeminiErrorKind.auth) {
          _hasKey = false;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _analysisError = 'Fish analysis failed. Try again.';
      });
    }
  }

  Future<void> _takePhoto() async {
    if (!_canTakePhoto) return;
    setState(() {
      _savingPhoto = true;
      _photoError = null;
      _analysisError = null;
    });

    CameraFrame frame;
    try {
      frame = await _camera.capture();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savingPhoto = false;
        _photoError = liveCameraErrorMessage(error);
      });
      return;
    }

    try {
      await _photoLibrary.save(frame);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savingPhoto = false;
        _photoError = photoSaveErrorMessage(error);
      });
      return;
    }

    if (!mounted) return;
    setState(() => _savingPhoto = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Photo saved to your gallery.')),
    );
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
              'Live video - Gemini fish analysis',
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
          _previewCard(),
          const SizedBox(height: 12),
          _cameraActions(),
          if (_keyChecked && !_hasKey) ...[
            const SizedBox(height: 12),
            _keyCard(),
          ],
          if (_photoError != null) ...[
            const SizedBox(height: 12),
            _errorCard(_photoError!),
          ],
          if (_analysisError != null) ...[
            const SizedBox(height: 12),
            _errorCard(_analysisError!),
          ],
          if (_analysis != null) ...[
            const SizedBox(height: 12),
            _analysisCard(_analysis!),
          ],
          const SizedBox(height: 12),
          _privacyCard(),
        ],
      ),
    );
  }

  Widget _previewCard() {
    return AppCard(
      padding: const EdgeInsets.all(10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio:
              _phase == _CameraPhase.ready ? _camera.previewAspectRatio : 4 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_phase == _CameraPhase.ready)
                _camera.buildPreview()
              else
                _cameraPlaceholder(),
              if (_phase == _CameraPhase.ready) ...[
                Positioned(top: 10, left: 10, child: _liveChip()),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _previewHint(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _cameraPlaceholder() {
    if (_phase == _CameraPhase.starting) {
      return const ColoredBox(
        color: AppTheme.darkerText,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 10),
              Text(
                'Starting live camera...',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    return ColoredBox(
      color: AppTheme.darkerText,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Symbols.no_photography,
              color: Colors.white70,
              size: 30,
            ),
            const SizedBox(height: 8),
            const Text(
              'Camera unavailable',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _cameraError ?? 'The live camera could not start.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _startCamera,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _liveChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 7,
            height: 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFFFF5252),
                shape: BoxShape.circle,
              ),
            ),
          ),
          SizedBox(width: 5),
          Text(
            'LIVE',
            style: TextStyle(
              color: Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewHint() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 26, 12, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.65),
          ],
        ),
      ),
      child: const Text(
        'Point at the fish, then analyze or take a photo.',
        style: TextStyle(color: Colors.white, fontSize: 11),
      ),
    );
  }

  Widget _cameraActions() {
    final photoLabel = _savingPhoto ? 'Saving photo...' : 'Take photo';
    return Column(
      children: [
        _analyzeButton(),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _canTakePhoto ? _takePhoto : null,
            icon: _savingPhoto
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.photo_camera, size: 19),
            label: Text(photoLabel),
          ),
        ),
      ],
    );
  }

  Widget _analyzeButton() {
    final label = _analyzing
        ? 'Analyzing frame...'
        : !_keyChecked
            ? 'Checking Gemini...'
            : !_hasKey
                ? 'Add Gemini key to analyze'
                : 'Analyze fish';
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _canAnalyze ? _analyze : null,
        icon: _analyzing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Symbols.center_focus_strong, size: 19),
        label: Text(label),
      ),
    );
  }

  Widget _keyCard() {
    return AppCard(
      color: AppTheme.warningLight,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Symbols.key, size: 18, color: AppTheme.warning),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Fish analysis uses Gemini multimodal. Add an API key in '
              'Settings; the live video never leaves this phone.',
              style: AppTheme.caption,
            ),
          ),
          TextButton(
            onPressed: _openSettings,
            child: const Text('Settings'),
          ),
        ],
      ),
    );
  }

  Widget _errorCard(String message) {
    return AppCard(
      color: AppTheme.dangerLight,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Symbols.error, size: 18, color: AppTheme.danger),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTheme.caption.copyWith(color: AppTheme.darkText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _analysisCard(FishAnalysis analysis) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Symbols.auto_awesome,
                size: 18,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 8),
              const Text('Fish analysis', style: AppTheme.title),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primaryLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'GEMINI',
                  style: AppTheme.caption.copyWith(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${_ago(analysis.analyzedAt)}'
            '${analysis.model.isEmpty ? '' : ' - ${analysis.model}'}',
            style: AppTheme.caption.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 12),
          Text(
            analysis.text,
            style: AppTheme.body2.copyWith(height: 1.5),
          ),
          const SizedBox(height: 12),
          Text(
            'Only this frame was sent to Gemini. The live video stays on '
            'this phone.',
            style: AppTheme.caption.copyWith(fontSize: 10.5),
          ),
        ],
      ),
    );
  }

  Widget _privacyCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Symbols.lock, size: 17, color: AppTheme.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'The live preview stays on this phone. Taking a photo saves it '
              'to your gallery. One frame is sent to Gemini only when you tap '
              'Analyze fish.',
              style: AppTheme.caption.copyWith(height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  String _ago(DateTime at) {
    final diff = DateTime.now().difference(at);
    if (diff.isNegative || diff.inSeconds < 5) return 'Just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}
