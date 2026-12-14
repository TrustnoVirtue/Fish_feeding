import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';

enum CameraSource { thisPhone, otherPhone }

Future<CameraSource?> showCameraSourceSheet(BuildContext context) {
  return showModalBottomSheet<CameraSource>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _CameraSourceSheet(),
  );
}

class _CameraSourceSheet extends StatelessWidget {
  const _CameraSourceSheet();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 18),
            const Text('Open live camera', style: AppTheme.headline),
            const SizedBox(height: 4),
            Text(
              'Choose which camera you want to view.',
              style: AppTheme.subtitle,
            ),
            const SizedBox(height: 18),
            _option(
              icon: Symbols.videocam,
              accent: AppTheme.primary,
              accentBackground: AppTheme.primaryLight,
              title: 'This phone',
              subtitle: 'Use the live camera on this device.',
              onTap: () => Navigator.of(context).pop(CameraSource.thisPhone),
            ),
            const SizedBox(height: 10),
            _option(
              icon: Symbols.qr_code_scanner,
              accent: AppTheme.accent,
              accentBackground: AppTheme.accentLight,
              title: 'Remote camera',
              subtitle: 'Scan the QR code shown by the camera phone.',
              onTap: () => Navigator.of(context).pop(CameraSource.otherPhone),
            ),
            const SizedBox(height: 16),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Symbols.lock, size: 12, color: AppTheme.lightText),
                SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'Remote video stays between the two phones on your network.',
                    textAlign: TextAlign.center,
                    style: AppTheme.caption,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _option({
    required IconData icon,
    required Color accent,
    required Color accentBackground,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppTheme.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accentBackground,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTheme.title),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTheme.caption),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Symbols.chevron_right,
                size: 20,
                color: AppTheme.lightText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
