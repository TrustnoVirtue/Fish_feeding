import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'models/cloud_models.dart';
import 'services/ai_summary_service.dart';
import 'services/api_key_store.dart';
import 'services/app_preferences.dart';
import 'services/auth_service.dart';
import 'services/background_tasks.dart';
import 'services/camera_service.dart';
import 'services/gemini_service.dart';
import 'services/local_ai_service.dart';
import 'services/mock_sensor_service.dart';
import 'services/notification_service.dart';
import 'services/rtdb_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.uid, this.keyStore});

  /// Tank owner UID, passed from the dashboard so Settings never has to
  /// resolve auth on its own.
  final String? uid;

  /// Injectable for widget tests; defaults to Android secure storage.
  final ApiKeyStore? keyStore;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

enum _ModelState { checking, installed, missing, downloading, error }

class _SettingsPageState extends State<SettingsPage> {
  static const List<int> _intervalOptions = [
    0,
    15,
    30,
    60,
    180,
    360,
    720,
  ];

  late final LocalAiService _ai;
  late final ApiKeyStore _keyStore;
  late final GeminiService _gemini;
  _ModelState _state = _ModelState.checking;
  int _progress = 0;
  String _error = '';
  CancelToken? _cancel;

  int _aiInterval = 0;
  bool _backgroundAlerts = false;
  bool _prefsLoading = true;
  String? _uid;
  final TextEditingController _cameraController = TextEditingController();
  bool _testingCamera = false;
  String? _cameraTestMessage;
  bool _cameraTestOk = false;

  AiProvider _provider = AiProvider.qwen;
  bool _hasGeminiKey = false;
  bool _showGeminiKey = false;
  bool _testingGemini = false;
  String? _geminiTestMessage;
  bool _geminiTestOk = false;
  final TextEditingController _geminiKeyController = TextEditingController();
  final TextEditingController _geminiModelController = TextEditingController();

  bool get _modelReady => _provider == AiProvider.qwen
      ? _state == _ModelState.installed
      : _hasGeminiKey;

  @override
  void initState() {
    super.initState();
    _uid = widget.uid;
    if (_uid == null) unawaited(_ensureUid());
    _keyStore = widget.keyStore ?? SecureApiKeyStore();
    _gemini = GeminiService(keyStore: _keyStore);
    _ai = LocalAiService(
      onProgress: (progress) {
        if (mounted) setState(() => _progress = progress);
      },
    );
    _check();
    _loadPreferences();
  }

  Future<String?> _ensureUid() async {
    if (_uid != null) return _uid;
    try {
      final user = await AuthService().ensureSignedIn();
      if (mounted) setState(() => _uid = user.uid);
      return user.uid;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _cameraController.dispose();
    _geminiKeyController.dispose();
    _geminiModelController.dispose();
    _gemini.dispose();
    super.dispose();
  }

  Future<void> _loadPreferences() async {
    try {
      final interval = await AppPreferences.aiIntervalMinutes();
      final background = await AppPreferences.backgroundAlertsEnabled();
      final cameraUrl = await AppPreferences.cameraUrl();
      final provider = AiProvider.fromId(await AppPreferences.aiProvider());
      final model = await AppPreferences.geminiModel();
      var hasKey = false;
      try {
        hasKey = await _gemini.hasKey();
      } catch (_) {
        hasKey = false;
      }
      if (!mounted) return;
      _cameraController.text = cameraUrl;
      _geminiModelController.text = model;
      setState(() {
        _aiInterval = interval;
        _backgroundAlerts = background;
        _provider = provider;
        _hasGeminiKey = hasKey;
        _prefsLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _prefsLoading = false);
    }
  }

  Future<void> _check() async {
    await LocalAiService.ensureInitialized();
    if (!mounted) return;
    if (!LocalAiService.initialized) {
      setState(() {
        _error = LocalAiService.initError ?? 'AI runtime failed to start.';
        _state = _ModelState.error;
      });
      return;
    }
    try {
      final installed = await _ai.isModelInstalled();
      if (!mounted) return;
      setState(
        () => _state =
            installed ? _ModelState.installed : _ModelState.missing,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _state = _ModelState.error;
      });
    }
  }

  Future<void> _download() async {
    await LocalAiService.ensureInitialized();
    if (!LocalAiService.initialized) {
      if (!mounted) return;
      setState(() {
        _error = LocalAiService.initError ?? 'AI runtime failed to start.';
        _state = _ModelState.error;
      });
      return;
    }
    final token = CancelToken();
    _cancel = token;
    setState(() {
      _state = _ModelState.downloading;
      _progress = 0;
      _error = '';
    });
    try {
      await _ai.installModel(cancelToken: token);
      if (!mounted) return;
      setState(() => _state = _ModelState.installed);
      _snack('Qwen model ready - summaries work offline.');
    } catch (error) {
      if (!mounted) return;
      if (CancelToken.isCancel(error)) {
        setState(() => _state = _ModelState.missing);
      } else {
        setState(() {
          _error = '$error';
          _state = _ModelState.error;
        });
      }
    } finally {
      _cancel = null;
    }
  }

  Future<bool> _ensurePermission() async {
    try {
      return await NotificationService.instance.requestPermission();
    } catch (_) {
      return false;
    }
  }

  Future<void> _selectProvider(AiProvider provider) async {
    if (provider == _provider) return;
    setState(() => _provider = provider);
    try {
      await AppPreferences.setAiProvider(provider.id);
    } catch (_) {
      // The selection still applies for this session.
    }
  }

  Future<void> _saveGemini() async {
    final key = _geminiKeyController.text.trim();
    final model = _geminiModelController.text.trim();
    if (key.isEmpty && !_hasGeminiKey) {
      _snack('Enter a Gemini API key first.');
      return;
    }
    try {
      if (key.isNotEmpty) await _keyStore.writeGeminiKey(key);
      await AppPreferences.setGeminiModel(model);
      final hasKey = await _gemini.hasKey();
      if (!mounted) return;
      setState(() {
        _hasGeminiKey = hasKey;
        _geminiKeyController.clear();
        _geminiTestMessage = null;
      });
      _snack(
        hasKey
            ? 'Gemini settings saved.'
            : 'Model saved. Add an API key to use Gemini.',
      );
    } catch (error) {
      _snack('Could not save Gemini settings: $error');
    }
  }

  Future<void> _clearGeminiKey() async {
    try {
      await _keyStore.deleteGeminiKey();
      if (!mounted) return;
      setState(() {
        _hasGeminiKey = false;
        _geminiKeyController.clear();
        _geminiTestMessage = null;
      });
      _snack('Gemini key removed.');
    } catch (error) {
      _snack('Could not remove the key: $error');
    }
  }

  Future<void> _testGemini() async {
    setState(() {
      _testingGemini = true;
      _geminiTestMessage = null;
    });
    try {
      final key = _geminiKeyController.text.trim();
      if (key.isNotEmpty) await _keyStore.writeGeminiKey(key);
      final model = _geminiModelController.text.trim();
      await AppPreferences.setGeminiModel(model);
      final hasKey = await _gemini.hasKey();
      if (!mounted) return;
      setState(() {
        _hasGeminiKey = hasKey;
        _geminiKeyController.clear();
      });
      if (!hasKey) {
        setState(() {
          _testingGemini = false;
          _geminiTestOk = false;
          _geminiTestMessage = 'Add a Gemini API key first.';
        });
        return;
      }
      final reply = await _gemini.testConnection(model: model);
      if (!mounted) return;
      setState(() {
        _testingGemini = false;
        _geminiTestOk = true;
        _geminiTestMessage = 'Connected to $model. Gemini replied: "$reply"';
      });
    } on GeminiException catch (error) {
      if (!mounted) return;
      setState(() {
        _testingGemini = false;
        _geminiTestOk = false;
        _geminiTestMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testingGemini = false;
        _geminiTestOk = false;
        _geminiTestMessage = 'Could not test Gemini: $error';
      });
    }
  }

  Future<void> _setAiInterval(int? minutes) async {
    if (minutes == null) return;
    if (minutes > 0 && !await _ensurePermission()) {
      _snack('Notifications are blocked. Enable them in Android settings.');
      return;
    }
    await AppPreferences.setAiIntervalMinutes(minutes);
    if (!mounted) return;
    setState(() => _aiInterval = minutes);
    _snack(
      minutes == 0
          ? 'AI updates off.'
          : 'AI updates ${_intervalLabel(minutes).toLowerCase()} while the '
              'app is open.',
    );
  }

  Future<void> _toggleBackground(bool value) async {
    if (value && !await _ensurePermission()) {
      _snack('Notifications are blocked. Enable them in Android settings.');
      return;
    }
    try {
      await BackgroundAlerts.sync(value);
      await AppPreferences.setBackgroundAlertsEnabled(value);
      if (value) await AppPreferences.resetBackgroundState();
      if (!mounted) return;
      setState(() => _backgroundAlerts = value);
    } catch (error) {
      _snack('Could not update tank alerts: $error');
    }
  }

  Future<void> _toggleMock(bool value) async {
    final uid = await _ensureUid();
    if (uid == null) {
      _snack('Tank is still opening. Try again in a moment.');
      return;
    }
    if (value) {
      try {
        final reading = await RtdbService()
            .currentSensor(uid, SensorKind.temperature);
        if (reading != null && !reading.isStale && mounted) {
          final proceed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Real sensor active'),
              content: Text(
                'Live reading ${reading.value.toStringAsFixed(1)} °C updated '
                'just now. Demo data will overwrite it. Continue?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Use demo data'),
                ),
              ],
            ),
          );
          if (proceed != true) return;
        }
      } catch (_) {}
      MockSensorService.instance.start(uid);
      _snack('Demo sensors ON - writing to Firebase.');
    } else {
      MockSensorService.instance.stop();
      _snack('Demo sensors OFF.');
    }
  }

  Future<void> _copyUid() async {
    final uid = await _ensureUid();
    if (uid == null) return;
    await Clipboard.setData(ClipboardData(text: uid));
    _snack('Tank ID copied.');
  }

  bool _isValidCameraUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _saveCameraUrl() async {
    final value = _cameraController.text.trim();
    if (value.isNotEmpty && !_isValidCameraUrl(value)) {
      _snack('Enter a full camera URL, e.g. http://192.168.1.50/capture');
      return;
    }
    await AppPreferences.setCameraUrl(value);
    if (!mounted) return;
    setState(() {
      _cameraTestMessage =
          value.isEmpty ? 'Camera disabled.' : 'Camera URL saved.';
      _cameraTestOk = true;
    });
    _snack(value.isEmpty ? 'Camera disabled.' : 'Camera URL saved.');
  }

  Future<void> _testCamera() async {
    final value = _cameraController.text.trim();
    if (!_isValidCameraUrl(value)) {
      _snack('Enter a full camera URL, e.g. http://192.168.1.50/capture');
      return;
    }
    setState(() {
      _testingCamera = true;
      _cameraTestMessage = null;
    });
    final service = CameraService();
    late String message;
    var ok = false;
    try {
      final snapshot = await service.fetch(
        value,
        timeout: const Duration(seconds: 8),
      );
      final f = snapshot.features;
      message = 'Connected: ${f.width}x${f.height}, '
          'brightness ${f.meanBrightness.toStringAsFixed(0)}/255 '
          '(${f.brightnessLabel}).';
      ok = true;
    } catch (error) {
      message = cameraErrorMessage(error);
    } finally {
      service.dispose();
    }
    if (!mounted) return;
    setState(() {
      _testingCamera = false;
      _cameraTestMessage = message;
      _cameraTestOk = ok;
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _intervalLabel(int minutes) {
    if (minutes <= 0) return 'Off';
    if (minutes < 60) return 'Every $minutes minutes';
    if (minutes == 60) return 'Every hour';
    return 'Every ${minutes ~/ 60} hours';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Settings'),
            Text(
              'App, alerts and devices',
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const _SectionLabel('AI assistant'),
          _providerCard(),
          const SizedBox(height: 12),
          if (_provider == AiProvider.qwen) ...[
            _modelCard(),
            const SizedBox(height: 12),
          ] else ...[
            _geminiCard(),
            const SizedBox(height: 12),
          ],
          _aiIntervalCard(),
          const SizedBox(height: 18),
          const _SectionLabel('Notifications'),
          _backgroundAlertsCard(),
          const SizedBox(height: 18),
          const _SectionLabel('Devices'),
          _cameraCard(),
          const SizedBox(height: 12),
          _feederCard(),
          const SizedBox(height: 12),
          _tankIdCard(),
          const SizedBox(height: 18),
          const _SectionLabel('Developer'),
          _demoSensorsCard(),
          const SizedBox(height: 18),
          Center(
            child: Text(
              'AquaSmart - Qwen on-device or Gemini cloud',
              style: AppTheme.caption.copyWith(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _providerCard() {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(
                Symbols.auto_awesome,
                color: AppTheme.primary,
                background: AppTheme.accentLight,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI PROVIDER', style: AppTheme.label),
                    SizedBox(height: 2),
                    Text('Choose where summaries run', style: AppTheme.title),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<AiProvider>(
              segments: const [
                ButtonSegment<AiProvider>(
                  value: AiProvider.qwen,
                  label: Text('On-device'),
                  icon: Icon(Symbols.phone_android, size: 16),
                ),
                ButtonSegment<AiProvider>(
                  value: AiProvider.gemini,
                  label: Text('Gemini'),
                  icon: Icon(Symbols.cloud, size: 16),
                ),
              ],
              selected: {_provider},
              showSelectedIcon: false,
              onSelectionChanged: _prefsLoading
                  ? null
                  : (selection) => _selectProvider(selection.first),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _provider == AiProvider.qwen
                ? 'Private and offline once the Qwen model is downloaded.'
                : 'Cloud summaries from Google Gemini. Needs internet and an '
                    'API key.',
            style: AppTheme.caption.copyWith(height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _geminiCard() {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(
                Symbols.cloud,
                color: AppTheme.primary,
                background: AppTheme.primaryLight,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('GEMINI API', style: AppTheme.label),
                    SizedBox(height: 2),
                    Text('Gemini cloud', style: AppTheme.title),
                  ],
                ),
              ),
              _geminiStatusChip(),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Summaries are generated by Google Gemini. The prompt contains '
            'tank readings and camera indicators, never the camera image.',
            style: AppTheme.body2.copyWith(fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _geminiKeyController,
            obscureText: !_showGeminiKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Gemini API key',
              hintText: _hasGeminiKey
                  ? 'Key saved - enter a new one to replace'
                  : 'AIza...',
              prefixIcon: const Icon(Symbols.key, size: 18),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _showGeminiKey = !_showGeminiKey),
                tooltip: _showGeminiKey ? 'Hide key' : 'Show key',
                icon: Icon(
                  _showGeminiKey ? Symbols.visibility_off : Symbols.visibility,
                  size: 18,
                ),
              ),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _geminiModelController,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Model ID',
              hintText: AppPreferences.defaultGeminiModel,
              prefixIcon: Icon(Symbols.memory, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _saveGemini,
                  icon: const Icon(Symbols.save, size: 18),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testingGemini ? null : _testGemini,
                  icon: _testingGemini
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.wifi, size: 18),
                  label: Text(_testingGemini ? 'Testing...' : 'Test'),
                ),
              ),
            ],
          ),
          if (_hasGeminiKey) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _clearGeminiKey,
                icon: const Icon(Symbols.delete, size: 16),
                label: const Text('Remove saved key'),
              ),
            ),
          ],
          if (_geminiTestMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _geminiTestOk
                    ? AppTheme.successLight
                    : AppTheme.dangerLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _geminiTestMessage!,
                style: AppTheme.caption.copyWith(
                  color:
                      _geminiTestOk ? AppTheme.success : AppTheme.danger,
                  height: 1.35,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Symbols.info,
                size: 13,
                color: AppTheme.lightText,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Needs internet. The key is stored in Android secure '
                  'storage and sent only to Google. Free-tier limits apply.',
                  style: AppTheme.caption.copyWith(fontSize: 11, height: 1.35),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _geminiStatusChip() {
    final ready = _hasGeminiKey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: ready ? AppTheme.successLight : AppTheme.warningLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        ready ? 'READY' : 'NO KEY',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          color: ready ? AppTheme.success : AppTheme.warning,
        ),
      ),
    );
  }

  Widget _modelCard() {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(
                Symbols.auto_awesome,
                color: AppTheme.primary,
                background: AppTheme.accentLight,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('LOCAL AI MODEL', style: AppTheme.label),
                    SizedBox(height: 2),
                    Text('Qwen3 0.6B', style: AppTheme.title),
                  ],
                ),
              ),
              _modelStatusChip(),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Downloads once (345 MB), then summarizes tank data fully on this '
            'device with no cloud API.',
            style: AppTheme.body2.copyWith(fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 16),
          if (_state == _ModelState.downloading) ...[
            LinearProgressIndicator(
              value: _progress / 100,
              color: AppTheme.primary,
              backgroundColor: AppTheme.notWhite,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text('Downloading: $_progress%', style: AppTheme.caption),
                const Spacer(),
                OutlinedButton(
                  onPressed: () => _cancel?.cancel(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ] else
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _state == _ModelState.installed ||
                        _state == _ModelState.checking
                    ? null
                    : _download,
                icon: Icon(
                  _state == _ModelState.installed
                      ? Symbols.check_circle
                      : Symbols.download,
                  size: 18,
                ),
                label: Text(
                  switch (_state) {
                    _ModelState.installed => 'Qwen downloaded',
                    _ModelState.checking => 'Checking...',
                    _ModelState.error => 'Retry download',
                    _ => 'Download Qwen',
                  },
                ),
              ),
            ),
          if (_state == _ModelState.error) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.dangerLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Could not prepare model: $_error',
                style: AppTheme.body2.copyWith(
                  color: AppTheme.danger,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _aiIntervalCard() {
    final value = _modelReady && _intervalOptions.contains(_aiInterval)
        ? _aiInterval
        : 0;
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(
                Symbols.notifications,
                color: AppTheme.primary,
                background: AppTheme.primaryLight,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('AI status updates', style: AppTheme.title),
                    const SizedBox(height: 2),
                    Text(
                      _provider == AiProvider.qwen
                          ? 'On-device summary notifications'
                          : 'Gemini cloud summary notifications',
                      style: AppTheme.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Choose how often the AI sends a tank summary. Summaries run '
            'while the app is open.',
            style: AppTheme.body2.copyWith(fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: AppTheme.notWhite,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: value,
                isExpanded: true,
                borderRadius: BorderRadius.circular(14),
                icon: const Icon(Symbols.arrow_drop_down, size: 16),
                items: _intervalOptions
                    .map(
                      (minutes) => DropdownMenuItem<int>(
                        value: minutes,
                        child: Text(_intervalLabel(minutes)),
                      ),
                    )
                    .toList(),
                onChanged: _modelReady ? _setAiInterval : null,
              ),
            ),
          ),
          if (!_modelReady) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Symbols.info,
                  size: 13,
                  color: AppTheme.lightText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _provider == AiProvider.qwen
                        ? 'Download the model to enable AI updates.'
                        : 'Add a Gemini API key to enable AI updates.',
                    style: AppTheme.caption.copyWith(fontSize: 11),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _backgroundAlertsCard() {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        title: const Text('Tank alerts', style: AppTheme.title),
        subtitle: Text(
          'Checks every 15 minutes in the background and notifies only when '
          'the status changes.',
          style: AppTheme.caption.copyWith(height: 1.35),
        ),
        secondary: _iconBox(
          Symbols.warning,
          color: _backgroundAlerts ? AppTheme.warning : AppTheme.grey,
          background: _backgroundAlerts
              ? AppTheme.warningLight
              : AppTheme.notWhite,
        ),
        value: _backgroundAlerts,
        onChanged: _prefsLoading ? null : _toggleBackground,
      ),
    );
  }

  Widget _cameraCard() {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(
                Symbols.photo_camera,
                color: AppTheme.primary,
                background: AppTheme.primaryLight,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Tank camera', style: AppTheme.title),
                    const SizedBox(height: 2),
                    Text(
                      'ESP32 JPEG snapshot URL',
                      style: AppTheme.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Use the /capture URL from the ESP32 camera. The phone and camera '
            'must be on the same Wi-Fi.',
            style: AppTheme.caption.copyWith(height: 1.35),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _cameraController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'http://192.168.1.50/capture',
              prefixIcon: const Icon(Symbols.link, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _saveCameraUrl,
                  icon: const Icon(Symbols.save, size: 18),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testingCamera ? null : _testCamera,
                  icon: _testingCamera
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.wifi, size: 18),
                  label: Text(_testingCamera ? 'Testing...' : 'Test'),
                ),
              ),
            ],
          ),
          if (_cameraTestMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _cameraTestOk
                    ? AppTheme.successLight
                    : AppTheme.dangerLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _cameraTestMessage!,
                style: AppTheme.caption.copyWith(
                  color: _cameraTestOk ? AppTheme.success : AppTheme.danger,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _feederCard() {
    return Semantics(
      enabled: false,
      child: AppCard(
        color: AppTheme.notWhite.withValues(alpha: 0.55),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            _iconBox(
              Symbols.electrical_services,
              color: AppTheme.deactivatedText,
              background: AppTheme.white,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Connect to Fish Feeder',
                    style: AppTheme.title.copyWith(
                      color: AppTheme.deactivatedText,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Feeder controls will appear here once the hardware is '
                    'ready.',
                    style: AppTheme.caption.copyWith(
                      color: AppTheme.deactivatedText,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Soon to be added',
                      style: AppTheme.caption.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.deactivatedText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Symbols.lock,
              size: 18,
              color: AppTheme.deactivatedText,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tankIdCard() {
    final uid = _uid;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _iconBox(
            Symbols.content_copy,
            color: AppTheme.primary,
            background: AppTheme.primaryLight,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tank ID', style: AppTheme.title),
                const SizedBox(height: 3),
                SelectableText(
                  uid ?? 'Connecting...',
                  style: AppTheme.caption.copyWith(
                    color: AppTheme.darkText,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Use this UID in the ESP32 Firebase paths.',
                  style: AppTheme.caption.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: uid == null ? null : _copyUid,
            tooltip: 'Copy Tank ID',
            icon: const Icon(Symbols.content_copy, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _demoSensorsCard() {
    return ValueListenableBuilder<bool>(
      valueListenable: MockSensorService.instance.running,
      builder: (context, running, _) {
        return AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: const Text('Demo sensors', style: AppTheme.title),
            subtitle: Text(
              'Writes simulated temperature, pH and turbidity to Firebase. '
              'Turn off when the ESP32 is live.',
              style: AppTheme.caption.copyWith(height: 1.35),
            ),
            secondary: _iconBox(
              Symbols.thermostat,
              color: running ? AppTheme.accent : AppTheme.grey,
              background: running ? AppTheme.accentLight : AppTheme.notWhite,
            ),
            value: running,
            onChanged: _toggleMock,
          ),
        );
      },
    );
  }

  Widget _iconBox(
    IconData icon, {
    required Color color,
    required Color background,
  }) {
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }

  Widget _modelStatusChip() {
    final (label, color, background) = switch (_state) {
      _ModelState.installed => (
          'READY',
          AppTheme.success,
          AppTheme.successLight
        ),
      _ModelState.downloading => (
          'DOWNLOADING',
          AppTheme.primary,
          AppTheme.primaryLight
        ),
      _ModelState.error => (
          'ERROR',
          AppTheme.danger,
          AppTheme.dangerLight
        ),
      _ModelState.checking => (
          'CHECKING',
          AppTheme.lightText,
          AppTheme.notWhite
        ),
      _ModelState.missing => (
          'NOT DOWNLOADED',
          AppTheme.warning,
          AppTheme.warningLight
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
      child: Text(text.toUpperCase(), style: AppTheme.label),
    );
  }
}
