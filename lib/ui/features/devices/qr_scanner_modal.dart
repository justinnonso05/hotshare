import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/constants/network_constants.dart';
import '../../../core/engine/engine_api.dart';
import '../../../state/engine_provider.dart';
import '../../design_system/design_system.dart';

/// Opens the camera QR scanner modal on Android to connect & pair in one step.
void showQrScannerModal(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => const _QrScannerModal(),
  );
}

class _QrScannerModal extends ConsumerStatefulWidget {
  const _QrScannerModal();

  @override
  ConsumerState<_QrScannerModal> createState() => _QrScannerModalState();
}

class _QrScannerModalState extends ConsumerState<_QrScannerModal> {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  bool _processing = false;
  bool _hasPopped = false;
  String? _statusError;

  void _safePop() {
    if (!_hasPopped && mounted && Navigator.of(context).canPop()) {
      _hasPopped = true;
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _scannerCtrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_processing) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      final uri = Uri.tryParse(raw);
      if (uri == null || uri.scheme != 'hotshare' || uri.host != 'pair') {
        if (mounted) {
          setState(() => _statusError = 'Not a valid HotShare QR code');
        }
        continue;
      }

      final code = uri.queryParameters['code'] ?? '';
      if (code.length != 6) {
        if (mounted) {
          setState(() => _statusError = 'Invalid pairing code in QR');
        }
        continue;
      }

      final ip = uri.queryParameters['ip'] ?? '';
      final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? kPort;

      setState(() {
        _processing = true;
        _statusError = null;
      });
      _scannerCtrl.stop();

      ref.read(engineProvider).send(
            ConnectAndPairFromQrCommand(
              host: ip,
              port: port,
              code: code,
            ),
          );
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Auto-close immediately once paired or authenticated
    ref.listen<PeerConnectionState>(peerConnectionProvider, (prev, next) {
      if (next.isPaired || next.isAuthenticated) {
        _safePop();
      }
    });

    ref.listen<PairingUiState>(pairingUiStateProvider, (prev, next) {
      if (next.statusMessage != null && next.statusMessage!.startsWith('Successfully paired')) {
        _safePop();
      } else if (next.statusMessage != null && next.statusMessage!.startsWith('Pairing failed')) {
        if (mounted) {
          setState(() {
            _processing = false;
            _statusError = next.statusMessage;
          });
          _scannerCtrl.start();
        }
      }
    });

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: GlassSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: HsColors.glowMid.withAlpha(40),
                      shape: BoxShape.circle,
                      border: Border.all(color: HsColors.glowMid.withAlpha(80)),
                    ),
                    child: const Icon(
                      Icons.qr_code_scanner_rounded,
                      color: HsColors.glowHot,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Scan QR to Pair',
                          style: HsText.title.copyWith(fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Point camera at the QR code on the other device',
                          style: HsText.caption,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: HsColors.textTertiary, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: _safePop,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: HsColors.glassStroke),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 280,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: _scannerCtrl,
                        onDetect: _onDetect,
                      ),
                      Center(
                        child: Container(
                          width: 185,
                          height: 185,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: HsColors.glowHot.withAlpha(220),
                              width: 2.5,
                            ),
                          ),
                        ),
                      ),
                      if (_processing)
                        Container(
                          color: Colors.black.withAlpha(170),
                          child: const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(color: HsColors.glowHot),
                                SizedBox(height: 12),
                                Text(
                                  'Connecting & Pairing...',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_statusError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _statusError!,
                  style: HsText.caption.copyWith(color: HsColors.danger),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 16),
              GlassButton(
                label: 'Cancel',
                variant: GlassButtonVariant.ghost,
                height: 44,
                fontSize: 14,
                onPressed: _safePop,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
