import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:autopharma/core/theme/app_tokens.dart';

/// Normalises a scanned payload to a medicine barcode candidate: uses the
/// raw value as-is, or the last URL path segment for http(s) payloads.
String normalizeScannedCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    final uri = Uri.tryParse(trimmed);
    final segments = uri?.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments != null && segments.isNotEmpty) return segments.last;
  }
  return trimmed;
}

/// Pushes the scanner screen and returns the scanned/entered code, or
/// null when cancelled (plan: QR add to inventory & cart).
Future<String?> scanBarcodeCode(BuildContext context, {String? title}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => QrScannerScreen(title: title)),
  );
}

/// Camera QR/barcode scanner with a manual-entry fallback (desktop and
/// unsupported cameras). Pops with the normalised code on success.
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key, this.title});

  final String? title;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  final _manualCtrl = TextEditingController();
  bool _handled = false;
  bool _cameraFailed = false;

  @override
  void dispose() {
    _manualCtrl.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _accept(String? raw) {
    if (_handled || raw == null) return;
    final code = normalizeScannedCode(raw);
    if (code.isEmpty) return;
    _handled = true;
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title ?? 'Scan QR / barcode')),
      body: Column(
        children: [
          Expanded(
            child: _cameraFailed
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Camera scanning is not available on this device. '
                        'Type or paste the code below instead.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  )
                : MobileScanner(
                    controller: _controller,
                    onDetect: (capture) {
                      for (final barcode in capture.barcodes) {
                        _accept(barcode.rawValue);
                        if (_handled) break;
                      }
                    },
                    onDetectError: (error, _) {
                      if (mounted) setState(() => _cameraFailed = true);
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manualCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Type barcode manually',
                    ),
                    onSubmitted: (v) => _accept(v),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () => _accept(_manualCtrl.text),
                  child: const Text('Use code'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
