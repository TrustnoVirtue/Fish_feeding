import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'services/notification_service.dart';

/// First-run permission prompt. Notifications are the only runtime permission
/// the app asks for up front; the live tank camera requests camera access when
/// the camera screen opens.
Future<void> showFirstRunPermissions(
  BuildContext context, {
  Future<bool> Function()? notificationsEnabled,
  Future<bool> Function()? requestNotifications,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FirstRunPermissionsSheet(
      notificationsEnabled: notificationsEnabled,
      requestNotifications: requestNotifications,
    ),
  );
}

class FirstRunPermissionsSheet extends StatefulWidget {
  const FirstRunPermissionsSheet({
    super.key,
    this.notificationsEnabled,
    this.requestNotifications,
  });

  final Future<bool> Function()? notificationsEnabled;
  final Future<bool> Function()? requestNotifications;

  @override
  State<FirstRunPermissionsSheet> createState() =>
      _FirstRunPermissionsSheetState();
}

class _FirstRunPermissionsSheetState extends State<FirstRunPermissionsSheet> {
  bool? _notificationsGranted;
  bool _requesting = false;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _checkNotifications();
  }

  Future<void> _checkNotifications() async {
    try {
      final enabled = await (widget.notificationsEnabled ??
          NotificationService.instance.notificationsEnabled)();
      if (mounted) setState(() => _notificationsGranted = enabled);
    } catch (_) {
      if (mounted) setState(() => _notificationsGranted = false);
    }
  }

  Future<void> _allowNotifications() async {
    setState(() => _requesting = true);
    try {
      final granted = await (widget.requestNotifications ??
          NotificationService.instance.requestPermission)();
      if (!mounted) return;
      setState(() {
        _notificationsGranted = granted;
        _requesting = false;
        _asked = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _notificationsGranted = false;
        _requesting = false;
        _asked = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final status = _notificationsGranted == null
        ? 'CHECKING'
        : _notificationsGranted!
            ? 'ENABLED'
            : _asked
                ? 'DENIED'
                : 'NEEDED';
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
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
                      Symbols.notifications_active,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Set up AquaSmart', style: AppTheme.title),
                        SizedBox(height: 2),
                        Text(
                          'Choose what the app may use.',
                          style: AppTheme.caption,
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
              const SizedBox(height: 14),
              _permissionCard(
                icon: Symbols.notifications,
                title: 'Notifications',
                status: status,
                statusColor: _notificationsGranted == true
                    ? AppTheme.success
                    : _notificationsGranted == false && _asked
                        ? AppTheme.danger
                        : AppTheme.warning,
                statusBackground: _notificationsGranted == true
                    ? AppTheme.successLight
                    : _notificationsGranted == false && _asked
                        ? AppTheme.dangerLight
                        : AppTheme.warningLight,
                description: _notificationsGranted == false && _asked
                    ? 'Tank alerts and AI summaries stay silent until you enable '
                        'notifications in Android Settings > Apps > AquaSmart.'
                    : 'Tank alerts and AI summaries. Background alerts cannot '
                        'notify you without this.',
                action: _notificationsGranted == true
                    ? null
                    : OutlinedButton.icon(
                        onPressed: _requesting ? null : _allowNotifications,
                        icon: _requesting
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Symbols.check, size: 18),
                        label: Text(_requesting ? 'Asking...' : 'Allow'),
                      ),
              ),
              const SizedBox(height: 10),
              _permissionCard(
                icon: Symbols.videocam,
                title: 'Tank camera',
                status: 'ON DEMAND',
                statusColor: AppTheme.primary,
                statusBackground: AppTheme.primaryLight,
                description: 'Opens a live camera only when you view the '
                    'tank, or connects to a paired camera phone. AI fish '
                    'analysis sends one camera frame or a gallery photo to '
                    'Gemini only when you analyze; photos you take are saved '
                    'to your gallery. Live video stays between the phones.',
              ),
              const SizedBox(height: 10),
              _permissionCard(
                icon: Symbols.sync,
                title: 'Background alerts',
                status: 'OPTIONAL',
                statusColor: AppTheme.lightText,
                statusBackground: AppTheme.notWhite,
                description: 'WorkManager checks the tank every 15 minutes. '
                    'It uses the notification permission above and needs no '
                    'extra access.',
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Continue'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Not now'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _permissionCard({
    required IconData icon,
    required String title,
    required String status,
    required Color statusColor,
    required Color statusBackground,
    required String description,
    Widget? action,
  }) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 18, color: statusColor),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: AppTheme.title)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            description,
            style: AppTheme.caption.copyWith(height: 1.4),
          ),
          if (action != null) ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: action),
          ],
        ],
      ),
    );
  }
}
