import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/app_strings.dart';
import '../data/pdf_render_service.dart';

/// 应用内 PDF 预览（Android PdfRenderer 逐页渲染为内存图片，可缩放/翻页；无明文缓存文件）。
class PdfPreviewDialog extends StatefulWidget {
  final String pdfPath;
  final String fileName;
  final PdfRenderService renderer;
  const PdfPreviewDialog({super.key, required this.pdfPath, required this.fileName, this.renderer = const PdfRenderService()});

  @override
  State<PdfPreviewDialog> createState() => _PdfPreviewDialogState();
}

class _PdfPreviewDialogState extends State<PdfPreviewDialog> {
  int? _count;
  int _page = 0;
  bool _loading = true;
  String? _error;
  Uint8List? _bytes;
  final Map<int, Uint8List> _cache = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final count = await widget.renderer.pageCount(widget.pdfPath);
      if (!mounted) return;
      setState(() => _count = count);
      if (count <= 0) {
        setState(() { _loading = false; _error = AppStrings.of(context).tr('PDF 没有页面'); });
        return;
      }
      await _load(0);
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = '${AppStrings.of(context).tr('PDF 打开失败：')}$e'; });
    }
  }

  Future<void> _load(int page) async {
    if (_loading && page != _page) return;
    setState(() { _loading = true; _error = null; });
    try {
      final bytes = _cache[page] ?? await widget.renderer.renderPage(widget.pdfPath, page: page);
      _cache[page] = bytes;
      if (!mounted) return;
      setState(() { _bytes = bytes; _page = page; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = '${AppStrings.of(context).tr('第 ')}${page + 1}${AppStrings.of(context).tr(' 页渲染失败：')}$e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = _count ?? 0;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 6, 0),
            child: Row(
              children: [
                Expanded(child: Text(widget.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                if (total > 0) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('${_page + 1}/$total', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: AppStrings.of(context).tr('关闭')),
              ],
            ),
          ),
          SizedBox(
            width: double.maxFinite,
            height: MediaQuery.of(context).size.height * 0.62,
            child: _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: cs.error))))
                : _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _bytes == null
                        ? const Center(child: Icon(Icons.picture_as_pdf_outlined, size: 48))
                        : InteractiveViewer(
                            minScale: 0.5,
                            maxScale: 4,
                            child: Image.memory(_bytes!, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, size: 48))),
                          ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: (_loading || _page <= 0) ? null : () => _load(_page - 1),
                  icon: const Icon(Icons.chevron_left),
                  label: Text(AppStrings.of(context).tr('上一页')),
                ),
                TextButton.icon(
                  onPressed: (_loading || total <= 0 || _page + 1 >= total) ? null : () => _load(_page + 1),
                  icon: const Icon(Icons.chevron_right),
                  label: Text(AppStrings.of(context).tr('下一页')),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(AppStrings.of(context).tr('PDF 在应用内解密渲染，仅内存显示；关闭后不留明文预览。'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}
