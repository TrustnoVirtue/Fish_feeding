import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_theme.dart';
import '../models/fish_analysis.dart';
import '../services/app_preferences.dart';
import '../services/fish_analysis_service.dart';
import '../services/gemini_service.dart';
import '../services/live_camera_service.dart';
import '../services/photo_library.dart';
import '../settings_page.dart';
import 'captured_frame.dart';
import 'ice.dart';
import 'pairing_payload.dart';
import 'remote_frame.dart';
import 'signal_message.dart';

class RemoteCameraPage extends StatefulWidget {
  const RemoteCameraPage({super.key, required this.payload});

  final PairingPayload payload;

  @override
  State<RemoteCameraPage> createState() => _RemoteCameraPageState();
}

class _RemoteCameraPageState extends State<RemoteCameraPage> {
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  final FishAnalyzer _analyzer = GeminiFishAnalyzer();
  final PhotoLibrary _photoLibrary = const GalleryPhotoLibrary();
  MediaStream? _remoteStream;
  RTCPeerConnection? _peer;
  WebSocket? _socket;
  String _model = AppPreferences.defaultGeminiModel;
  String? _error;
  FishAnalysis? _lastAnalysis;
  bool _rendererReady = false;
  bool _connected = false;
  bool _busy = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadModel());
    unawaited(_connect());
  }

  Future<void> _loadModel() async {
    try {
      final model = await AppPreferences.geminiModel();
      if (mounted) setState(() => _model = model);
    } catch (_) {
      // Keep the default model.
    }
  }

  Future<void> _connect() async {
    if (mounted) setState(() => _error = null);
    try {
      if (!_rendererReady) {
        await _renderer.initialize();
        _rendererReady = true;
      }
      final socket = await WebSocket.connect(widget.payload.endpoint.toString())
          .timeout(const Duration(seconds: 8));
      if (_disposed) {
        await _bestEffort(socket.close());
        return;
      }
      _socket = socket;
      socket.listen(
        (data) => unawaited(_onSignal(data)),
        onDone: () => _onSocketDone(socket),
        onError: (_) => _onSocketDone(socket),
        cancelOnError: true,
      );
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _connectionErrorMessage(error));
    }
  }

  String _connectionErrorMessage(Object error) {
    if (error is TimeoutException) {
      return 'Timed out connecting to the camera phone.';
    }
    if (error is SocketException || error is WebSocketException) {
      return 'Could not reach the camera phone. Check that both phones are '
          'on the same Wi-Fi and the camera phone is still sharing.';
    }
    return 'Could not connect to the camera phone. Scan the code again.';
  }

  Future<void> _onSignal(dynamic data) async {
    if (data is! String) return;
    final message = SignalMessage.tryDecode(data);
    if (message == null) return;
    if (message.type == SignalType.offer && message.sdp != null) {
      await _handleOffer(message.sdp!);
    } else if (message.type == SignalType.bye) {
      final socket = _socket;
      _socket = null;
      await _bestEffort(socket?.close());
      _clearRemoteVideo();
      if (mounted) {
        setState(() {
          _connected = false;
          _error = 'The camera phone stopped sharing.';
        });
      }
    }
  }

  Future<void> _handleOffer(String sdp) async {
    if (_peer != null) return;
    try {
      final peer = await createPeerConnection(peerConfiguration);
      if (_disposed) {
        await peer.dispose();
        return;
      }
      _peer = peer;
      peer.onTrack = (event) => unawaited(_attachTrack(event));
      peer.onConnectionState = (state) {
        if (!mounted) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          setState(() {
            _connected = true;
            _error = null;
          });
        } else if (state ==
                RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state ==
                RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          final failed =
              state == RTCPeerConnectionState.RTCPeerConnectionStateFailed;
          if (failed) _clearRemoteVideo();
          setState(() {
            _connected = false;
            if (failed) _error = 'The video connection was lost.';
          });
          if (failed) unawaited(_bestEffort(_socket?.close()));
        }
      };
      await peer.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      final answer = await peer.createAnswer();
      await peer.setLocalDescription(answer);
      final complete = await waitForIce(peer);
      _socket?.add(SignalMessage.answer(complete.sdp!).encode());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not start the video. Ask the camera phone to show '
            'the pairing code again.';
      });
    }
  }

  Future<void> _attachTrack(RTCTrackEvent event) async {
    MediaStream? stream = event.streams.isEmpty ? null : event.streams.first;
    if (stream == null) {
      stream = await createLocalMediaStream('remote-camera');
      await stream.addTrack(event.track);
    }
    if (_disposed) return;
    _remoteStream = stream;
    _renderer.srcObject = stream;
    if (mounted) setState(() {});
  }

  void _onSocketDone(WebSocket socket) {
    if (_socket != socket) return;
    _socket = null;
    unawaited(_closePeer());
    _clearRemoteVideo();
    if (mounted && !_disposed) {
      setState(() {
        _connected = false;
        _error ??= 'The camera phone disconnected.';
      });
    }
  }

  void _clearRemoteVideo() {
    _remoteStream = null;
    if (!_rendererReady) return;
    try {
      _renderer.srcObject = null;
    } catch (_) {
      // The renderer may already be disposed.
    }
  }

  Future<void> _closePeer() async {
    final peer = _peer;
    _peer = null;
    if (peer == null) return;
    await _bestEffort(peer.close());
    await _bestEffort(peer.dispose());
  }

  Future<void> _closeConnection() async {
    final socket = _socket;
    _socket = null;
    await _bestEffort(socket?.close());
    await _closePeer();
    _clearRemoteVideo();
  }

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _connected = false;
      _error = null;
    });
    await _closeConnection();
    await _connect();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _exit() async {
    await _closeConnection();
    if (mounted) Navigator.of(context).pop();
  }

  Future<CapturedFrame> _capture() => captureRemoteFrame(_remoteStream);

  String _frameErrorMessage(Object error) {
    if (error is CapturedFrameException) return error.message;
    return 'Could not capture the remote camera. Try again.';
  }

  Future<void> _takePhoto() async {
    if (_busy || !_connected) return;
    setState(() => _busy = true);
    try {
      final CapturedFrame frame;
      try {
        frame = await _capture();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_frameErrorMessage(error))),
        );
        return;
      }
      await _photoLibrary.save(
        CameraFrame(bytes: frame.bytes, mimeType: frame.mimeType),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Photo saved to your gallery.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(photoSaveErrorMessage(error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyze() async {
    if (_busy || !_connected) return;
    setState(() => _busy = true);
    try {
      if (!await _analyzer.hasKey()) {
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
        );
        if (!mounted) return;
        await _loadModel();
        if (!mounted) return;
        if (!await _analyzer.hasKey()) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Add a Gemini API key in Settings to analyze.'),
            ),
          );
          return;
        }
      }
      final CapturedFrame frame;
      try {
        frame = await _capture();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_frameErrorMessage(error))),
        );
        return;
      }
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
      setState(() => _lastAnalysis = analysis);
      await _showAnalysis(analysis);
    } on GeminiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fish analysis failed. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showAnalysis(FishAnalysis analysis) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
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
                        'Only the analyzed photo was sent to Gemini. The live '
                        'video stays between the two phones.',
                        style: AppTheme.caption.copyWith(fontSize: 10.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('Back to camera'),
                  ),
                ),
              ],
            ),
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

  Future<void> _bestEffort(Future<void>? work) async {
    if (work == null) return;
    try {
      await work;
    } catch (_) {
      // Cleanup is best effort.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final socket = _socket;
    _socket = null;
    unawaited(_bestEffort(socket?.close()));
    final peer = _peer;
    _peer = null;
    unawaited(_bestEffort(peer?.dispose()));
    if (_rendererReady) unawaited(_bestEffort(_renderer.dispose()));
    _analyzer.dispose();
    super.dispose();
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
            if (_remoteStream != null)
              RTCVideoView(
                _renderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              _placeholder(),
            Positioned(top: 0, left: 0, right: 0, child: _topBar()),
            if (_connected)
              Positioned(left: 0, right: 0, bottom: 0, child: _controls()),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() {
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Symbols.no_photography,
                  color: Colors.white70,
                  size: 38,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Camera offline',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Symbols.refresh),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 30,
            height: 30,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: AppTheme.accent,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _socket == null ? 'Connecting to camera...' : 'Starting video...',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 28),
          child: Row(
            children: [
              IconButton(
                onPressed: _exit,
                tooltip: 'Back',
                color: Colors.white,
                icon: const Icon(Symbols.arrow_back),
              ),
              const SizedBox(width: 4),
              const Expanded(
                child: Text(
                  'Remote camera',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _statusChip(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusChip() {
    final (label, color) = _connected
        ? ('LIVE', AppTheme.success)
        : _error != null
            ? ('OFFLINE', AppTheme.danger)
            : ('CONNECTING', AppTheme.accent);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.9)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_lastAnalysis != null) ...[
              OutlinedButton.icon(
                onPressed: () => _showAnalysis(_lastAnalysis!),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white38),
                  backgroundColor: Colors.black.withValues(alpha: 0.35),
                ),
                icon: const Icon(Symbols.auto_awesome, size: 18),
                label:
                    Text('Last analysis - ${_ago(_lastAnalysis!.analyzedAt)}'),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _takePhoto,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      disabledForegroundColor: Colors.white38,
                      side: const BorderSide(color: Colors.white54),
                      backgroundColor: Colors.black.withValues(alpha: 0.4),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Symbols.photo_camera, size: 19),
                    label: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _analyze,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Symbols.auto_awesome, size: 18),
                    label: Text(_busy ? 'Working...' : 'Analyze fish'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Symbols.lock, size: 12, color: Colors.white54),
                SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'Video is peer-to-peer. Analyze sends one photo to Gemini.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 10.5),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
