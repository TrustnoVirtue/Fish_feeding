import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app_theme.dart';
import 'pairing_payload.dart';
import 'remote_camera_page.dart';

class RemoteCameraScanPage extends StatefulWidget {
  const RemoteCameraScanPage({super.key});

  @override
  State<RemoteCameraScanPage> createState() => _RemoteCameraScanPageState();
}

class _RemoteCameraScanPageState extends State<RemoteCameraScanPage> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    String? raw;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.isNotEmpty) {
        raw = value;
        break;
      }
    }
    if (raw == null) return;

    final PairingPayload payload;
    try {
      payload = PairingPayload.decode(raw);
    } catch (_) {
      _handled = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That is not a camera pairing code.')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      _handled = false;
      return;
    }

    _handled = true;
    try {
      await _controller.stop();
    } catch (_) {
      // The scanner may already be stopping.
    }
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RemoteCameraPage(payload: payload),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: _scannerError,
          ),
          IgnorePointer(
            child: CustomPaint(painter: _ScannerOverlayPainter()),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Back',
                      color: Colors.white,
                      icon: const Icon(Symbols.arrow_back),
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'Scan camera code',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.only(bottom: 22),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Row(
                  children: [
                    Icon(Symbols.qr_code_2, color: AppTheme.accent, size: 26),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Point at the camera phone',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Open AquaCam on the other phone and choose '
                            'Share this phone.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scannerError(BuildContext context, MobileScannerException error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Symbols.no_photography,
              color: Colors.white70,
              size: 42,
            ),
            const SizedBox(height: 14),
            const Text(
              'Camera unavailable',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error.errorDetails?.message ??
                  'Allow camera access to scan the pairing code.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => _controller.start(),
              icon: const Icon(Symbols.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScannerOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width * 0.72, 280.0);
    final window = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.44),
      width: side,
      height: side,
    );
    final path = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(
        RRect.fromRectAndRadius(window, const Radius.circular(28)),
      )
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.5));

    final cornerPaint = Paint()
      ..color = AppTheme.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const length = 30.0;
    final left = window.left;
    final right = window.right;
    final top = window.top;
    final bottom = window.bottom;
    final corner = Path()
      ..moveTo(left, top + length)
      ..lineTo(left, top + 10)
      ..quadraticBezierTo(left, top, left + 10, top)
      ..lineTo(left + length, top)
      ..moveTo(right - length, top)
      ..lineTo(right - 10, top)
      ..quadraticBezierTo(right, top, right, top + 10)
      ..lineTo(right, top + length)
      ..moveTo(right, bottom - length)
      ..lineTo(right, bottom - 10)
      ..quadraticBezierTo(right, bottom, right - 10, bottom)
      ..lineTo(right - length, bottom)
      ..moveTo(left + length, bottom)
      ..lineTo(left + 10, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - 10)
      ..lineTo(left, bottom - length);
    canvas.drawPath(corner, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
