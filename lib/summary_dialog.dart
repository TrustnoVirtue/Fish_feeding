import 'package:flutter/material.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import 'app_theme.dart';
import 'services/local_ai_service.dart';
import 'services/summary_data.dart';

class SummaryDialog extends StatefulWidget {
  const SummaryDialog({super.key, required this.uid});

  final String uid;

  @override
  State<SummaryDialog> createState() => _SummaryDialogState();
}

enum _SummaryState { checking, needsDownload, downloading, generating, done, error }

class _SummaryDialogState extends State<SummaryDialog> {
  final _collector = SummaryDataCollector();
  late final LocalAiService _ai;
  _SummaryState _state = _SummaryState.checking;
  int _progress = 0;
  String _text = '';
  String _error = '';
  CancelToken? _cancel;

  @override
  void initState() {
    super.initState();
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
    super.dispose();
  }

  Future<void> _prepare() async {
    if (!LocalAiService.initialized) {
      _fail(
        'AI runtime unavailable: '
        '${LocalAiService.initError ?? 'initialization failed'}.',
      );
      return;
    }
    try {
      final installed = await _ai.isModelInstalled();
      if (!mounted) return;
      if (installed) {
        await _generate();
      } else {
        setState(() => _state = _SummaryState.needsDownload);
      }
    } catch (error) {
      _fail('$error');
    }
  }

  Future<void> _download() async {
    final token = CancelToken();
    _cancel = token;
    setState(() {
      _state = _SummaryState.downloading;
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
        setState(() => _state = _SummaryState.needsDownload);
      } else {
        _fail('$error');
      }
    } finally {
      _cancel = null;
    }
  }

  Future<void> _generate() async {
    setState(() {
      _state = _SummaryState.generating;
      _text = '';
      _error = '';
    });
    try {
      final snapshot = await _collector.collect(widget.uid);
      final result = await _ai.summarize(
        snapshot.toPrompt(),
        onToken: (token) {
          if (mounted) setState(() => _text += token);
        },
      );
      if (!mounted) return;
      setState(() {
        _text = result.isEmpty ? 'The model returned no text.' : result;
        _state = _SummaryState.done;
      });
    } catch (error) {
      _fail('$error');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _state = _SummaryState.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded,
                      color: AppTheme.primary, size: 18),
                ),
                const SizedBox(width: 10),
                const Text('AI Summary', style: AppTheme.title),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ]),
              const Divider(height: 20),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: SingleChildScrollView(child: _buildBody()),
              ),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (_state == _SummaryState.needsDownload)
                  ElevatedButton.icon(
                    onPressed: _download,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Download model'),
                  ),
                if (_state == _SummaryState.downloading)
                  OutlinedButton(
                    onPressed: () => _cancel?.cancel(),
                    child: const Text('Cancel'),
                  ),
                if (_state == _SummaryState.error)
                  OutlinedButton.icon(
                    onPressed: _prepare,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_state) {
      case _SummaryState.checking:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: Column(children: [
              CircularProgressIndicator(color: AppTheme.primary),
              SizedBox(height: 14),
              Text('Checking on-device model...', style: AppTheme.caption),
            ]),
          ),
        );
      case _SummaryState.needsDownload:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.notWhite,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'The 345 MB Qwen3 0.6B model will be downloaded once, then '
                'summaries run fully offline on this phone.',
                style: AppTheme.body2.copyWith(fontSize: 13),
              ),
            ),
          ],
        );
      case _SummaryState.downloading:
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
      case _SummaryState.generating:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppTheme.primary),
              ),
              const SizedBox(width: 10),
              Text('Summarizing on device...', style: AppTheme.caption),
            ]),
            const SizedBox(height: 14),
            SelectableText(
              _text.isEmpty ? 'Reading tank history...' : _text,
              style: AppTheme.body2.copyWith(height: 1.45),
            ),
          ],
        );
      case _SummaryState.done:
        return SelectableText(
          _text,
          style: AppTheme.body2.copyWith(height: 1.45),
        );
      case _SummaryState.error:
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFDECEA),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            'Could not generate summary: $_error',
            style: AppTheme.body2.copyWith(
              color: const Color(0xFFD93025),
              fontSize: 13,
            ),
          ),
        );
    }
  }
}
