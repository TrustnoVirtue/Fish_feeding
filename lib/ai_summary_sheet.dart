import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'services/ai_summary_service.dart';
import 'services/local_ai_service.dart';
import 'services/summary_data.dart';
import 'services/tank_status.dart';
import 'settings_page.dart';
import 'widgets/status_visuals.dart';

Future<void> showAiSummarySheet(BuildContext context, {required String uid}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AiSummarySheet(uid: uid),
  );
}

class AiSummarySheet extends StatefulWidget {
  const AiSummarySheet({super.key, required this.uid, this.service});

  final String uid;
  final AiSummaryService? service;

  @override
  State<AiSummarySheet> createState() => _AiSummarySheetState();
}

enum _AiState {
  checking,
  needsDownload,
  needsKey,
  downloading,
  generating,
  done,
  error,
}

class _AiSummarySheetState extends State<AiSummarySheet> {
  SummaryDataCollector? _collector;
  late final LocalAiService _ai;
  late final AiSummaryService _service;
  late final bool _ownsService;

  _AiState _state = _AiState.checking;
  int _progress = 0;
  String _text = '';
  String _error = '';
  TankStatus? _status;
  CancelToken? _cancel;
  AiProvider _provider = AiProvider.qwen;
  bool _fellBack = false;
  bool _openSettingsOnError = false;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service = widget.service ?? AiSummaryService();
    _ai = LocalAiService(
      onProgress: (progress) {
        if (mounted) setState(() => _progress = progress);
      },
    );
    _prepare();
  }

  @override
  void dispose() {
    _cancel?.cancel();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    setState(() {
      _state = _AiState.checking;
      _error = '';
      _openSettingsOnError = false;
    });
    try {
      final readiness = await _service.checkReadiness();
      if (!mounted) return;
      setState(() => _provider = readiness.provider);
      switch (readiness.readiness) {
        case AiReadiness.ready:
          await _generate();
        case AiReadiness.needsQwenDownload:
          setState(() => _state = _AiState.needsDownload);
        case AiReadiness.needsGeminiKey:
          setState(() => _state = _AiState.needsKey);
        case AiReadiness.qwenUnavailable:
          _fail(
            'AI runtime unavailable: '
            '${readiness.message ?? 'initialization failed'}.',
          );
      }
    } catch (error) {
      _fail('$error');
    }
  }

  Future<void> _download() async {
    final token = CancelToken();
    _cancel = token;
    setState(() {
      _state = _AiState.downloading;
      _progress = 0;
      _error = '';
    });
    try {
      await _ai.installModel(cancelToken: token);
      if (!mounted) return;
      await _generate();
    } catch (error) {
      if (!mounted) return;
      if (CancelToken.isCancel(error)) {
        setState(() => _state = _AiState.needsDownload);
      } else {
        _fail('$error');
      }
    } finally {
      _cancel = null;
    }
  }

  Future<void> _generate() async {
    setState(() {
      _state = _AiState.generating;
      _text = '';
      _error = '';
      _status = null;
      _fellBack = false;
      _openSettingsOnError = false;
    });
    try {
      final collector = _collector ??= SummaryDataCollector();
      final snapshot = await collector.collect(widget.uid);
      if (!mounted) return;
      setState(() => _status = snapshot.status);
      final result = await _service.summarize(
        snapshot.toPrompt(),
        onToken: (token) {
          if (mounted) setState(() => _text += token);
        },
        onRestart: () {
          if (mounted) setState(() => _text = '');
        },
      );
      if (!mounted) return;
      setState(() {
        _text = result.text.isEmpty ? 'The model returned no text.' : result.text;
        _provider = result.provider;
        _fellBack = result.fellBack;
        _state = _AiState.done;
      });
    } on AiSummaryException catch (error) {
      _openSettingsOnError = error.openSettings;
      _fail(error.message);
    } catch (error) {
      _fail('$error');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _state = _AiState.error;
    });
  }

  void _openSettings() {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(uid: widget.uid),
      ),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Summary copied.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.84;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(context),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: _body(),
            ),
          ),
          _footer(context),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppTheme.primary, AppTheme.accent],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Symbols.auto_awesome,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tank insight', style: AppTheme.title),
                const SizedBox(height: 2),
                Text(
                  _provider == AiProvider.qwen
                      ? 'Qwen runs on this phone'
                      : 'Gemini cloud - needs internet',
                  style: AppTheme.caption.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            tooltip: 'Close',
            icon: const Icon(Symbols.close, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final children = <Widget>[
      if (_state == _AiState.needsDownload)
        ElevatedButton.icon(
          onPressed: _download,
          icon: const Icon(Symbols.download, size: 18),
          label: const Text('Download model'),
        ),
      if (_state == _AiState.downloading)
        OutlinedButton(
          onPressed: () => _cancel?.cancel(),
          child: const Text('Cancel'),
        ),
      if (_state == _AiState.error)
        OutlinedButton.icon(
          onPressed: _prepare,
          icon: const Icon(Symbols.refresh, size: 18),
          label: const Text('Retry'),
        ),
      if (_state == _AiState.error && _openSettingsOnError)
        OutlinedButton.icon(
          onPressed: _openSettings,
          icon: const Icon(Symbols.settings, size: 18),
          label: const Text('Open Settings'),
        ),
      if (_state == _AiState.done) ...[
        OutlinedButton.icon(
          onPressed: _generate,
          icon: const Icon(Symbols.refresh, size: 18),
          label: const Text('Again'),
        ),
        OutlinedButton.icon(
          onPressed: _copy,
          icon: const Icon(Symbols.content_copy, size: 18),
          label: const Text('Copy'),
        ),
      ],
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: children,
        ),
      ),
    );
  }

  Widget _body() {
    switch (_state) {
      case _AiState.checking:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 44),
          child: Column(
            children: [
              const CircularProgressIndicator(color: AppTheme.primary),
              const SizedBox(height: 14),
              Text('Starting on-device AI...', style: AppTheme.caption),
            ],
          ),
        );
      case _AiState.needsDownload:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppCard(
              color: AppTheme.primaryLight,
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Symbols.auto_awesome,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Download the 345 MB Qwen3 0.6B model once. After that, '
                      'summaries run fully offline on this phone.',
                      style: AppTheme.body2.copyWith(
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      case _AiState.needsKey:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppCard(
              color: AppTheme.warningLight,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Symbols.key,
                        color: AppTheme.warning,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Gemini is selected but no API key is saved. Add one '
                          'in Settings, or switch back to the on-device model.',
                          style: AppTheme.body2.copyWith(
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _openSettings,
                    icon: const Icon(Symbols.settings, size: 18),
                    label: const Text('Open Settings'),
                  ),
                ],
              ),
            ),
          ],
        );
      case _AiState.downloading:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(
              value: _progress / 100,
              color: AppTheme.primary,
              backgroundColor: AppTheme.notWhite,
              minHeight: 8,
            ),
            const SizedBox(height: 12),
            Text('Downloading model: $_progress%', style: AppTheme.body2),
          ],
        );
      case _AiState.generating:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_status != null) ...[
              _statusChip(_status!),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Analyzing tank data...',
                  style: AppTheme.caption,
                ),
              ],
            ),
            const SizedBox(height: 14),
            SelectableText(
              _text.isEmpty ? 'Reading the tank...' : _text,
              style: AppTheme.body2.copyWith(height: 1.45),
            ),
          ],
        );
      case _AiState.done:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_status != null) ...[
              _statusChip(_status!),
              const SizedBox(height: 12),
            ],
            SelectableText(
              _text,
              style: AppTheme.body2.copyWith(height: 1.5),
            ),
            if (_fellBack) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Symbols.cloud_off,
                    size: 14,
                    color: AppTheme.warning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Gemini was unavailable, so Qwen answered on this phone.',
                      style: AppTheme.caption.copyWith(
                        color: AppTheme.warning,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      case _AiState.error:
        return AppCard(
          color: AppTheme.dangerLight,
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Symbols.warning,
                color: AppTheme.danger,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Could not generate a summary: $_error',
                  style: AppTheme.body2.copyWith(
                    color: AppTheme.danger,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _statusChip(TankStatus status) {
    final color = StatusVisuals.color(status.level);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: StatusVisuals.background(status.level),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(StatusVisuals.icon(status.level), size: 13, color: color),
            const SizedBox(width: 5),
            Text(
              status.headline,
              style: AppTheme.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
