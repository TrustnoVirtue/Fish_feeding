import 'package:flutter/material.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import 'app_theme.dart';
import 'services/local_ai_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

enum _ModelState { checking, installed, missing, downloading, error }

class _SettingsPageState extends State<SettingsPage> {
  late final LocalAiService _ai;
  _ModelState _state = _ModelState.checking;
  int _progress = 0;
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
    _check();
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (!LocalAiService.initialized) {
      if (!mounted) return;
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
        () => _state = installed
            ? _ModelState.installed
            : _ModelState.missing,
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Qwen model ready — summaries work offline.')),
      );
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.primaryLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.settings_outlined,
                color: AppTheme.primary, size: 18),
          ),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Settings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text('App and model options',
                style: TextStyle(fontSize: 11, color: AppTheme.lightText, fontWeight: FontWeight.w500)),
          ]),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accentLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.memory_rounded,
                      size: 18, color: AppTheme.primary),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('LOCAL AI MODEL', style: AppTheme.caption),
                    SizedBox(height: 2),
                    Text('Qwen3 0.6B', style: AppTheme.title),
                  ]),
                ),
                _buildStatusChip(),
              ]),
              const SizedBox(height: 12),
              Text(
                'Downloads once (345 MB), then summarizes tank data fully on '
                'this device with no internet or cloud API.',
                style: AppTheme.body2.copyWith(fontSize: 13, height: 1.35),
              ),
              const SizedBox(height: 16),
              if (_state == _ModelState.downloading) ...[
                LinearProgressIndicator(
                  value: _progress / 100,
                  color: AppTheme.primary,
                  backgroundColor: AppTheme.notWhite,
                  minHeight: 8,
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Text('Downloading: $_progress%', style: AppTheme.caption),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: () => _cancel?.cancel(),
                    child: const Text('Cancel'),
                  ),
                ]),
              ] else ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _state == _ModelState.installed ||
                            _state == _ModelState.checking
                        ? null
                        : _download,
                    icon: Icon(
                      _state == _ModelState.installed
                          ? Icons.check_circle_outline_rounded
                          : Icons.download_rounded,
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
              ],
              if (_state == _ModelState.error) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDECEA),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Could not prepare model: $_error',
                    style: AppTheme.body2.copyWith(
                      color: const Color(0xFFD93025),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 14),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.notWhite,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.info_outline_rounded,
                    size: 16, color: AppTheme.grey),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Use the AI Summary card on the dashboard to generate a '
                  'report once the model is downloaded.',
                  style: AppTheme.caption,
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip() {
    final (label, color, background) = switch (_state) {
      _ModelState.installed => ('READY', const Color(0xFF2E7D32), const Color(0xFFE8F5E9)),
      _ModelState.downloading => ('DOWNLOADING', AppTheme.primary, AppTheme.primaryLight),
      _ModelState.error => ('ERROR', const Color(0xFFD93025), const Color(0xFFFDECEA)),
      _ModelState.checking => ('CHECKING', AppTheme.lightText, AppTheme.notWhite),
      _ModelState.missing => ('NOT DOWNLOADED', const Color(0xFFEF6C00), const Color(0xFFFFF3E0)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }
}
