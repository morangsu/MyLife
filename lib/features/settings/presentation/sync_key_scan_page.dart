import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_strings.dart';
import '../data/sync_key_codec.dart';

/// 扫描另一台设备展示的同步密钥二维码（仅接受 mylife-sync-key:v1:… 内容）。
class SyncKeyScanPage extends StatefulWidget {
  const SyncKeyScanPage({super.key});

  @override
  State<SyncKeyScanPage> createState() => _SyncKeyScanPageState();
}

class _SyncKeyScanPageState extends State<SyncKeyScanPage> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || !mounted) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final canonical = SyncKeyCodec.tryDecode(raw);
      if (canonical == null) continue;
      _handled = true;
      Navigator.of(context).pop(canonical);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    tooltip: AppStrings.of(context).tr('返回'),
                  ),
                  Expanded(
                    child: Text(AppStrings.of(context).tr('扫描同步密钥二维码'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                    errorBuilder: (context, error) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.no_photography_outlined, size: 44, color: Colors.white70),
                            const SizedBox(height: 12),
                            Text(AppStrings.of(context).tr('无法打开相机或相机权限被拒绝'), style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            Text('请在系统设置中允许本应用使用相机；也可以返回后改用「复制密钥 / 粘贴导入」。\n（${error.errorCode.name}）', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.6)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 230,
                        height: 230,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
              child: Text(
                AppStrings.of(context).tr('对准另一台设备上「云同步 → 显示二维码」页面只接受本应用的同步密钥二维码，不会打开外部链接'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
