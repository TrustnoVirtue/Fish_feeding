import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_theme.dart';
import '../models/fish_analysis.dart';
import '../services/app_preferences.dart';
import '../services/auth_service.dart';
import '../services/fish_analysis_service.dart';
import '../services/gemini_service.dart';
import '../services/live_camera_service.dart';
import '../services/photo_library.dart';
import '../settings_page.dart';
import 'captured_frame.dart';
import 'cloud/camera_access.dart';
import 'cloud/camera_key_store.dart';
import 'cloud/cloud_camera_room.dart';
import 'ice.dart';
import 'remote_camera_scan_page.dart';
import 'remote_frame.dart';

class CloudRemoteCameraPage extends StatefulWidget {
  const CloudRemoteCameraPage({super.key});

  @override
  State<CloudRemoteCameraPage> createState() => _CloudRemoteCameraPageState();
}

class _CloudRemoteCameraPageState extends State<CloudRemoteCameraPage> {
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  final CameraKeyStore _keyStore = CameraKeyStore();
  final FishAnalyzer _analyzer = GeminiFishAnalyzer();
  final PhotoLibrary _photoLibrary = const GalleryPhotoLibrary();
  CloudCameraRoom? _room;
  StreamSubscription<CloudCameraSession?>? _subscription;
  CloudCameraSession? _session;
  RTCPeerConnection? _peer;
  MediaStream? _remoteStream;
  String? _uid;
  String? _cameraKey;
  CameraRelay _relay = const CameraRelay();
  String? _error;
  String? _answeredSessionId;
  FishAnalysis? _lastAnalysis;
  String _model = AppPreferences.defaultGeminiModel;
  bool _loading = true;
  bool _rendererReady = false;
  bool _connected = false;
  bool _connectingOffer = false;
  bool _busy = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadModel());
    unawaited(_initialize());
  }

  Future<void> _loadModel() async {
    try {
      final model = await AppPreferences.geminiModel();
      if (mounted) setState(() => _model = model);
    } catch (_) {
      // Keep the default model.
    }
  }

  Future<void> _initialize() async {
    try {
      final user = await AuthService().ensureSignedIn();
      final key = await _keyStore.read();
      final relay = await _keyStore.readRelay();
      if (!mounted) return;
      setState(() {
        _uid = user.uid;
        _cameraKey = key;
        _relay = relay;
        _loading = false;
      });
      if (key != null) await _openRoom(user.uid, key);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _setupError(error);
      });
    }
  }

  String _setupError(Object error) {
    if (error is FirebaseAuthException) return AuthService.messageFor(error);
    return 'Could not open the remote camera. Try again.';
  }

  Future<void> _openRoom(String uid, String cameraKey) async {
    await _subscription?.cancel();
    _subscription = null;
    await _disconnectPeer();
    final access = CameraAccess(tankId: uid, cameraKey: cameraKey);
    final room = CloudCameraRoom(roomId: access.roomId);
    _room = room;
    _subscription = room.watchActive().listen(
      _onActive,
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _error = error is FirebaseException &&
                  error.code == 'permission-denied'
              ? 'Firebase denied the camera room. Add the cameraRooms rules in '
                  'the Firebase console.'
              : 'Could not watch the remote camera.';
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _session = null;
      _answeredSessionId = null;
      _error = null;
    });
  }

  void _onActive(CloudCameraSession? active) {
    if (_disposed) return;
    if (active != null && !active.isFresh()) active = null;
    if (active == null) {
      final hadSession = _session != null;
      _session = null;
      _answeredSessionId = null;
      unawaited(_disconnectPeer());
      if (hadSession && mounted) setState(() {});
      return;
    }

    final changed = _session?.sessionId != active.sessionId;
    _session = active;
    if (changed) {
      _answeredSessionId = null;
      unawaited(_disconnectPeer());
      if (mounted) setState(() {});
      if (active.offer != null) unawaited(_connectToSession(active));
      return;
    }

    if (active.offer != null &&
        _answeredSessionId != active.sessionId &&
        !_connectingOffer) {
      unawaited(_connectToSession(active));
    }
    if (mounted) setState(() {});
  }

  Future<void> _connectToSession(CloudCameraSession session) async {
    final offer = session.offer;
    if (offer == null ||
        _connectingOffer ||
        _answeredSessionId == session.sessionId) {
      return;
    }
    _connectingOffer = true;
    try {
      if (!_rendererReady) {
        await _renderer.initialize();
        _rendererReady = true;
      }
      final peer = await createPeerConnection(
        peerConfigurationWith(_relay.iceServers),
      );
      if (_disposed || _session?.sessionId != session.sessionId) {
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
          setState(() => _connected = false);
        }
      };
      await peer.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
      final answer = await peer.createAnswer();
      await peer.setLocalDescription(answer);
      final complete = await waitForIce(peer);
      if (_session?.sessionId != session.sessionId) return;
      final published =
          await _room!.publishAnswer(session.sessionId, complete.sdp!);
      if (!published) {
        throw StateError('This camera session changed.');
      }
      _answeredSessionId = session.sessionId;
      if (mounted) setState(() => _error = null);
    } catch (_) {
      await _disconnectPeer();
      if (mounted) {
        setState(() {
          _error = 'Could not start the video. Ask the camera phone to start '
              'the livestream again.';
        });
      }
    } finally {
      _connectingOffer = false;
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

  Future<void> _disconnectPeer() async {
    final peer = _peer;
    _peer = null;
    _remoteStream = null;
    _connected = false;
    if (_rendererReady) {
      try {
        _renderer.srcObject = null;
      } catch (_) {
        // The renderer may already be disposed.
      }
    }
    if (peer == null) return;
    try {
      await peer.close();
    } catch (_) {}
    try {
      await peer.dispose();
    } catch (_) {}
  }

  Future<void> _retryRoom() async {
    final uid = _uid;
    final key = _cameraKey;
    if (uid == null || key == null) return;
    setState(() => _error = null);
    await _openRoom(uid, key);
  }

  Future<void> _createKey() async {
    final uid = _uid;
    if (uid == null) return;
    final key = await _keyStore.replace();
    if (!mounted) return;
    setState(() => _cameraKey = key);
    await _openRoom(uid, key);
    if (mounted) await _showSetupSheet();
  }

  Future<void> _replaceKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Replace camera key?'),
        content: const Text(
          'The camera phone will disconnect until you enter the new setup '
          'code in AquaCam.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final uid = _uid;
    if (uid == null) return;
    final key = await _keyStore.replace();
    if (!mounted) return;
    setState(() {
      _cameraKey = key;
      _session = null;
      _answeredSessionId = null;
    });
    await _openRoom(uid, key);
    if (mounted) await _showSetupSheet();
  }

  Future<void> _configureRelay() async {
    final urlController = TextEditingController(text: _relay.url);
    final userController = TextEditingController(text: _relay.username);
    final passController = TextEditingController(text: _relay.credential);
    String? error;
    final saved = await showDialog<CameraRelay>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('TURN relay'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'A relay is only needed when the two networks cannot '
                    'connect directly. Leave it empty to use STUN only.',
                    style: TextStyle(fontSize: 12.5, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: urlController,
                    decoration: const InputDecoration(
                      labelText: 'TURN URL',
                      hintText: 'turn:host:3478',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: userController,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Credential',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: AppTheme.danger,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final url = urlController.text.trim();
                  final username = userController.text.trim();
                  final credential = passController.text.trim();
                  if (url.isNotEmpty &&
                      !url.startsWith('turn:') &&
                      !url.startsWith('turns:')) {
                    setDialogState(
                      () => error = 'The relay URL must start with turn:.',
                    );
                    return;
                  }
                  if ((username.isEmpty) != (credential.isEmpty)) {
                    setDialogState(
                      () => error = 'Enter both the username and credential, '
                          'or leave both empty.',
                    );
                    return;
                  }
                  Navigator.of(dialogContext).pop(
                    CameraRelay(
                      url: url,
                      username: username,
                      credential: credential,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );
    urlController.dispose();
    userController.dispose();
    passController.dispose();
    if (saved == null || !mounted) return;
    await _keyStore.writeRelay(saved);
    if (!mounted) return;
    setState(() => _relay = saved);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Relay saved. Restart the livestream on AquaCam.'),
      ),
    );
    await _showSetupSheet();
  }

  Future<void> _copySetupCode() async {
    final uid = _uid;
    final key = _cameraKey;
    if (uid == null || key == null) return;
    final access = CameraAccess(
      tankId: uid,
      cameraKey: key,
      relay: _relay,
    );
    await Clipboard.setData(ClipboardData(text: access.setupCode));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Camera setup code copied.')),
    );
  }

  Future<void> _showSetupSheet() async {
    final uid = _uid;
    final key = _cameraKey;
    if (uid == null || key == null) return;
    await showModalBottomSheet<void>(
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
                const Text('Camera setup', style: AppTheme.headline),
                const SizedBox(height: 4),
                Text(
                  'Enter this code once in AquaCam on the camera phone.',
                  style: AppTheme.subtitle,
                ),
                const SizedBox(height: 16),
                const Text('Tank ID', style: AppTheme.label),
                const SizedBox(height: 3),
                SelectableText(
                  uid,
                  style: AppTheme.body2.copyWith(fontFamily: 'monospace'),
                ),
                const SizedBox(height: 12),
                const Text('Camera key', style: AppTheme.label),
                const SizedBox(height: 3),
                SelectableText(
                  key,
                  style: AppTheme.body2.copyWith(fontFamily: 'monospace'),
                ),
                const SizedBox(height: 6),
                Text(
                  'Room fingerprint: '
                  '${CameraAccess(tankId: uid, cameraKey: key).fingerprint}',
                  style: AppTheme.caption.copyWith(fontFamily: 'monospace'),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Symbols.vpn_lock,
                        size: 20,
                        color: _relay.isConfigured
                            ? AppTheme.success
                            : AppTheme.lightText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Relay (TURN)',
                              style: AppTheme.title.copyWith(fontSize: 13),
                            ),
                            Text(
                              _relay.isConfigured
                                  ? 'Configured - helps on strict networks'
                                  : 'Not set - STUN only',
                              style: AppTheme.caption.copyWith(fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_configureRelay());
                        },
                        child: Text(_relay.isConfigured ? 'Change' : 'Add'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _copySetupCode,
                    icon: const Icon(Symbols.content_copy, size: 18),
                    label: const Text('Copy setup code'),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_replaceKey());
                    },
                    icon: const Icon(Symbols.key, size: 18),
                    label: const Text('Replace camera key'),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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

  Future<void> _exit() async {
    await _subscription?.cancel();
    _subscription = null;
    await _disconnectPeer();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    final peer = _peer;
    if (peer != null) unawaited(peer.dispose());
    if (_rendererReady) unawaited(_renderer.dispose());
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
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.accent),
      );
    }
    if (_cameraKey == null) return _keySetup();
    final error = _error;
    if (error != null && _session == null) {
      return _messageCard(
        icon: Symbols.no_photography,
        title: 'Camera unavailable',
        message: error,
        action: FilledButton.icon(
          onPressed: _retryRoom,
          icon: const Icon(Symbols.refresh),
          label: const Text('Try again'),
        ),
      );
    }
    final session = _session;
    if (session == null) {
      return _messageCard(
        icon: Symbols.videocam_off,
        title: 'Camera offline',
        message:
            'Start the livestream in AquaCam on the camera phone. This phone '
            'will connect automatically.',
        action: OutlinedButton.icon(
          onPressed: _showSetupSheet,
          icon: const Icon(Symbols.key),
          label: const Text('Camera setup'),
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
            session.offer == null
                ? 'Camera is starting...'
                : 'Connecting video...',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _keySetup() {
    final uid = _uid;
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
                Symbols.key,
                color: AppTheme.accent,
                size: 38,
              ),
              const SizedBox(height: 12),
              const Text(
                'Set up remote camera',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Create a private camera key. Then enter the setup code in '
                'AquaCam on the camera phone.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              if (uid != null) ...[
                const SizedBox(height: 12),
                SelectableText(
                  'Tank ID: $uid',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: uid == null ? null : _createKey,
                icon: const Icon(Symbols.key),
                label: const Text('Create camera key'),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const RemoteCameraScanPage(),
                  ),
                ),
                style: TextButton.styleFrom(foregroundColor: Colors.white54),
                icon: const Icon(Symbols.qr_code_scanner, size: 17),
                label: const Text('Use the same Wi-Fi QR instead'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _messageCard({
    required IconData icon,
    required String title,
    required String message,
    Widget? action,
  }) {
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
              Icon(icon, color: Colors.white70, size: 38),
              const SizedBox(height: 12),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: 18),
                action,
              ],
            ],
          ),
        ),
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
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 28),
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
              IconButton(
                onPressed: _cameraKey == null ? null : _showSetupSheet,
                tooltip: 'Camera setup',
                color: Colors.white,
                icon: const Icon(Symbols.key, size: 22),
              ),
              const SizedBox(width: 4),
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
                label: Text(
                  'Last analysis - ${_ago(_lastAnalysis!.analyzedAt)}',
                ),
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
