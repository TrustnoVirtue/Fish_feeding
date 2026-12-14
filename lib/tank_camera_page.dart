import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'models/fish_analysis.dart';
import 'services/app_preferences.dart';
import 'services/fish_analysis_service.dart';
import 'services/gallery_picker.dart';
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
    this.galleryPicker,
    this.modelLoader,
  });

  /// Injectable for tests; production creates a phone camera.
  final LiveCamera? camera;

  /// Injectable for tests; production uses Gemini multimodal.
  final FishAnalyzer? analyzer;

  /// Injectable for tests; production saves to the phone gallery.
  final PhotoLibrary? photoLibrary;

  /// Injectable for tests; production opens the phone gallery.
  final GalleryPicker? galleryPicker;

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
  late final GalleryPicker _galleryPicker;
  _CameraPhase _phase = _CameraPhase.starting;
  String? _cameraError;
  FishAnalysis? _analysis;
  String? _analysisError;
  String? _photoError;
  bool _analyzing = false;
  bool _savingPhoto = false;
  bool _openingGallery = false;
  bool _hasKey = false;
  bool _keyChecked = false;
  String _model = AppPreferences.defaultGeminiModel;

  bool get _canAnalyze =>
      _phase == _CameraPhase.ready &&
      _keyChecked &&
      !_analyzing &&
      !_savingPhoto &&
      !_openingGallery;

  bool get _canTakePhoto =>
      _phase == _CameraPhase.ready &&
      !_analyzing &&
      !_savingPhoto &&
      !_openingGallery;

  bool get _canPickFromGallery =>
      _keyChecked && !_analyzing && !_savingPhoto && !_openingGallery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera = widget.camera ?? PhoneLiveCamera();
    _analyzer = widget.analyzer ?? GeminiFishAnalyzer();
    _photoLibrary = widget.photoLibrary ?? const GalleryPhotoLibrary();
    _galleryPicker = widget.galleryPicker ?? DeviceGalleryPicker();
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

    await _analyzeFrame(frame);
  }

  Future<void> _analyzeFromGallery() async {
    if (!_canPickFromGallery) return;
    if (!_hasKey) {
      await _openSettings();
      return;
    }

    setState(() {
      _openingGallery = true;
      _analysisError = null;
      _photoError = null;
    });

    GalleryPhoto? photo;
    Object? pickError;
    await _camera.pausePreview();
    try {
      photo = await _galleryPicker.pickPhoto();
    } catch (error) {
      pickError = error;
    }
    await _camera.resumePreview();

    if (!mounted) return;
    if (pickError != null) {
      setState(() {
        _openingGallery = false;
        _analysisError = galleryPhotoErrorMessage(pickError!);
      });
      return;
    }
    if (photo == null) {
      setState(() => _openingGallery = false);
      return;
    }

    setState(() {
      _openingGallery = false;
      _analyzing = true;
    });
    await _analyzeFrame(
      CameraFrame(bytes: photo.bytes, mimeType: photo.mimeType),
    );
  }

  Future<void> _analyzeFrame(CameraFrame frame) async {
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
      await _openAnalysis(analysis);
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

  Future<void> _openAnalysis(FishAnalysis analysis) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (context) => _analysisSheet(analysis),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _previewSurface(),
            Positioned(top: 0, left: 0, right: 0, child: _topBar()),
            Positioned(left: 0, right: 0, bottom: 0, child: _bottomPanel()),
          ],
        ),
      ),
    );
  }

  Widget _previewSurface() {
    if (_phase != _CameraPhase.ready) return _cameraPlaceholder();
    final cameraRatio = _camera.previewAspectRatio;
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final displayRatio = portrait ? 1 / cameraRatio : cameraRatio;
    return SizedBox.expand(
      key: const Key('live-camera-preview'),
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            key: const Key('live-camera-frame'),
            width: displayRatio * 1000,
            height: 1000,
            child: _camera.buildPreview(),
          ),
        ),
      ),
    );
  }

  Widget _cameraPlaceholder() {
    if (_phase == _CameraPhase.starting) {
      return const ColoredBox(
        color: Color(0xFF0B1418),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 12),
              Text(
                'Starting live camera...',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    return ColoredBox(
      color: const Color(0xFF0B1418),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Symbols.no_photography,
                color: Colors.white70,
                size: 34,
              ),
              const SizedBox(height: 10),
              const Text(
                'Camera unavailable',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                _cameraError ?? 'The live camera could not start.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _startCamera,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final ready = _phase == _CameraPhase.ready;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.62),
            Colors.transparent,
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 28),
          child: Row(
            children: [
              Material(
                color: Colors.black.withValues(alpha: 0.4),
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  tooltip: 'Back',
                  color: Colors.white,
                  icon: const Icon(Symbols.arrow_back),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tank camera',
                      style: AppTheme.title.copyWith(
                        color: Colors.white,
                        fontSize: 19,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Live video - AI fish analysis',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white70,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (ready) _liveChip(),
            ],
          ),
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
        border: Border.all(color: Colors.white24),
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

  Widget _bottomPanel() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.88),
          ],
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 48, 16, 8),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_keyChecked && !_hasKey) ...[
                  _keyBanner(),
                  const SizedBox(height: 10),
                ],
                if (_analysis != null) ...[
                  _lastAnalysisButton(),
                  const SizedBox(height: 10),
                ],
                if (_photoError != null) ...[
                  _errorBanner(_photoError!),
                  const SizedBox(height: 10),
                ],
                if (_analysisError != null) ...[
                  _errorBanner(_analysisError!),
                  const SizedBox(height: 10),
                ],
                const Text(
                  'Point at a fish, or analyze one from your gallery.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 11),
                ),
                const SizedBox(height: 10),
                _cameraActions(),
                const SizedBox(height: 10),
                _privacyLine(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _keyBanner() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        children: [
          const Icon(Symbols.key, size: 18, color: Color(0xFFFFCC80)),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Fish analysis needs a Gemini key.',
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: _openSettings,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Settings'),
          ),
        ],
      ),
    );
  }

  Widget _errorBanner(String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.danger.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Symbols.error, size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lastAnalysisButton() {
    return OutlinedButton.icon(
      onPressed: () => _openAnalysis(_analysis!),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
        backgroundColor: Colors.black.withValues(alpha: 0.4),
      ),
      icon: const Icon(Symbols.auto_awesome, size: 18),
      label: Text('Last analysis - ${_ago(_analysis!.analyzedAt)}'),
    );
  }

  Widget _cameraActions() {
    return Column(
      children: [
        _analyzeButton(),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _takePhotoButton()),
            const SizedBox(width: 8),
            Expanded(child: _galleryButton()),
          ],
        ),
      ],
    );
  }

  Widget _takePhotoButton() {
    final label = _savingPhoto ? 'Saving...' : 'Take photo';
    return OutlinedButton.icon(
      onPressed: _canTakePhoto ? _takePhoto : null,
      style: _secondaryActionStyle(),
      icon: _savingPhoto
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Symbols.photo_camera, size: 19),
      label: Text(label),
    );
  }

  Widget _galleryButton() {
    final label = _openingGallery ? 'Opening...' : 'Gallery';
    return OutlinedButton.icon(
      onPressed: _canPickFromGallery ? _analyzeFromGallery : null,
      style: _secondaryActionStyle(),
      icon: _openingGallery
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Symbols.photo_library, size: 19),
      label: Text(label),
    );
  }

  ButtonStyle _secondaryActionStyle() {
    return OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white38,
      side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
      backgroundColor: Colors.black.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(vertical: 14),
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
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 15),
        ),
        icon: _analyzing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Symbols.center_focus_strong, size: 19),
        label: Text(label),
      ),
    );
  }

  Widget _privacyLine() {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Symbols.lock, size: 12, color: Colors.white60),
        SizedBox(width: 5),
        Flexible(
          child: Text(
            'Live video stays on this phone. Only analyzed images are sent.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60, fontSize: 10.5),
          ),
        ),
      ],
    );
  }

  Widget _analysisSheet(FishAnalysis analysis) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(
                    Symbols.auto_awesome,
                    size: 19,
                    color: AppTheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Text('Fish analysis', style: AppTheme.title),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
              const SizedBox(height: 14),
              Text(
                analysis.text,
                style: AppTheme.body2.copyWith(height: 1.5),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Symbols.lock,
                    size: 14,
                    color: AppTheme.success,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Only the analyzed image was sent to Gemini. The live '
                      'video stays on this phone.',
                      style: AppTheme.caption.copyWith(fontSize: 10.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Back to camera'),
                ),
              ),
            ],
          ),
        ),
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
