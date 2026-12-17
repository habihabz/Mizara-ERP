import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/services/barcode_photo.dart';
import '../../core/theme/app_theme.dart';

/// Full-screen camera barcode scanner. Returns the first code read (Navigator.pop(code)), or null when closed.
/// Phones decode on the device; the browser version (/m/) uses the browser's BarcodeDetector or, where there is none
/// (e.g. Safari), zxing-wasm loaded by mobile_scanner from cdn.jsdelivr.net. The camera needs HTTPS in a browser.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  /// Reads a barcode; the text, or null. iPhone browser (Safari / home-screen app): the iPhone camera takes a photo
  /// that is decoded here, because Safari often shows a blank live preview. Everywhere else: live camera.
  static Future<String?> open(BuildContext context) {
    if (kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && canDecodeBarcodePhotos) {
      return scanPhoto(context);
    }
    return Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanScreen(), fullscreenDialog: true));
  }

  /// Takes a photo with the phone camera and reads the barcode in it (browser version).
  static Future<String?> scanPhoto(BuildContext context) async {
    while (true) {
      final XFile? shot;
      try {
        shot = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 92);
      } catch (_) {
        if (context.mounted) _toast(context, 'The camera could not open.');
        return null;
      }
      if (shot == null || !context.mounted) return null;

      String? code;
      String? problem;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(children: [
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Text('Reading the barcode…'),
          ]),
        ),
      );
      try {
        code = await decodeBarcodePhoto(await shot.readAsBytes());
      } on BarcodeReaderUnavailable catch (e) {
        problem = 'The barcode reader could not start ($e). Close the app completely, open it again and retry.';
      } catch (e) {
        problem = 'The photo could not be read ($e). Try again, or type the number.';
      }
      if (!context.mounted) return null;
      Navigator.of(context, rootNavigator: true).pop(); // progress
      if (code != null) {
        HapticFeedback.mediumImpact();
        return code;
      }

      final next = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No barcode found'),
          content: Text(problem ??
              'Hold the phone 10–15 cm away so the barcode fills most of the photo, keep it straight and sharp, and avoid glare.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, 'type'), child: const Text('Type number')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'retry'), child: const Text('Try again')),
          ],
        ),
      );
      if (!context.mounted) return null;
      if (next == 'type') return typeCode(context);
      if (next != 'retry') return null;
    }
  }

  /// Asks for the barcode number.
  static Future<String?> typeCode(BuildContext context) async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Barcode number'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: 'e.g. 8901030865274'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Find')),
        ],
      ),
    );
    return (code == null || code.isEmpty) ? null : code;
  }

  static void _toast(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    // shop labels: EAN / UPC on products, Code 128 / 39 on printed shelf labels, QR just in case
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.code93,
      BarcodeFormat.itf2of5,
      BarcodeFormat.qrCode,
    ],
  );
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // browser without BarcodeDetector (e.g. Safari): use our own copy of zxing-wasm, not the CDN
    if (kIsWeb && barcodeLibraryUrl.isNotEmpty) MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl(barcodeLibraryUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final code = (b.rawValue ?? b.displayValue ?? '').trim();
      if (code.isEmpty) continue;
      _done = true;
      HapticFeedback.mediumImpact();
      Navigator.pop(context, code);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final boxW = (size.width * 0.78).clamp(220.0, 420.0);
    final window = Rect.fromCenter(center: Offset(size.width / 2, size.height * 0.42), width: boxW, height: boxW * 0.62);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (ctx, error) => _CameraError(error),
          ),
          // dim everything outside the scan window
          IgnorePointer(child: CustomPaint(painter: _WindowPainter(window))),
          Positioned(
            left: 24,
            right: 24,
            top: window.bottom + 20,
            child: const Text(
              'Point the camera at the barcode',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  _RoundButton(icon: Icons.close_rounded, tooltip: 'Close', onTap: () => Navigator.pop(context)),
                  const Spacer(),
                  // torch: not offered by every browser
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _controller,
                    builder: (ctx, state, _) {
                      if (state.torchState == TorchState.unavailable) return const SizedBox();
                      final on = state.torchState == TorchState.on;
                      return _RoundButton(
                        icon: on ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                        tooltip: on ? 'Light off' : 'Light on',
                        onTap: () => _controller.toggleTorch(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    // browser: when the live preview stays blank, a photo from the phone camera still works
                    if (canDecodeBarcodePhotos)
                      TextButton.icon(
                        onPressed: () => _finishWith(ScanScreen.scanPhoto(context)),
                        icon: const Icon(Icons.photo_camera_rounded, color: Colors.white70),
                        label: const Text('Take a photo instead', style: TextStyle(color: Colors.white70)),
                      ),
                    TextButton.icon(
                      onPressed: () => _finishWith(ScanScreen.typeCode(context)),
                      icon: const Icon(Icons.keyboard_rounded, color: Colors.white70),
                      label: const Text('Type the number', style: TextStyle(color: Colors.white70)),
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

  /// Closes the scanner with the code from the photo / typed number (stays open when there is none).
  Future<void> _finishWith(Future<String?> pending) async {
    await _controller.stop(); // free the camera for the photo
    final code = await pending;
    if (!mounted) return;
    if (code == null || code.isEmpty) {
      await _controller.start();
      return;
    }
    _done = true;
    Navigator.pop(context, code);
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        child: IconButton(icon: Icon(icon, color: Colors.white), tooltip: tooltip, onPressed: onTap),
      );
}

class _WindowPainter extends CustomPainter {
  final Rect window;
  _WindowPainter(this.window);

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(window, const Radius.circular(16));
    final shade = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(r)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(shade, Paint()..color = Colors.black.withValues(alpha: 0.55));
    canvas.drawRRect(
      r,
      Paint()
        ..color = AppTheme.primaryLight
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_WindowPainter old) => old.window != window;
}

class _CameraError extends StatelessWidget {
  final MobileScannerException error;
  const _CameraError(this.error);

  @override
  Widget build(BuildContext context) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    final text = denied
        ? (kIsWeb
            ? 'Camera access was blocked. On iPhone: Settings › Apps › Safari › Camera › Allow '
                '(or tap "aA" in the address bar › Website Settings › Camera), then open the scanner again.'
            : 'Camera access was blocked. Allow the camera for Mizara ERP in the phone settings, then try again.')
        : (error.errorCode == MobileScannerErrorCode.unsupported
            ? 'This device or browser cannot use the camera for scanning. Type the number instead.'
            : 'The camera could not start (${error.errorDetails?.message ?? error.errorCode.name}).');
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 44),
        const SizedBox(height: 14),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
      ]),
    );
  }
}
