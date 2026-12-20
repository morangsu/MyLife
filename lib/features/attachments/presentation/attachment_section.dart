import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/database/database.dart';
import '../../ocr/data/ocr_engine.dart';
import '../../ocr/data/ocr_result.dart';
import '../data/attachment_service.dart';
import '../data/pdf_render_service.dart';
import '../domain/document_field_parser.dart';
import 'pdf_preview_dialog.dart';

/// 可复用的重要附件区：发票/保单的图片或 PDF（仅这些附件会加密同步）。
class AttachmentSection extends StatefulWidget {
  final String ownerType; // invoice | insurance
  final int ownerId; // transaction_id
  final PdfRenderService? renderer;
  final Future<OcrResult> Function(String path)? recognizer;
  final Future<String> Function(String path)? textExtractor;
  final int maxRecognizePages;
  const AttachmentSection({super.key, required this.ownerType, required this.ownerId, this.renderer, this.recognizer, this.textExtractor, this.maxRecognizePages = 5});

  @override
  State<AttachmentSection> createState() => _AttachmentSectionState();
}

class _AttachmentSectionState extends State<AttachmentSection> {
  AppServices? _services;
  List<Attachment> _items = const [];
  bool _busy = false;
  String? _ocrProgress;
  bool _ocrCancel = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_services != s) {
      _services = s;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant AttachmentSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerId != widget.ownerId || oldWidget.ownerType != widget.ownerType) _load();
  }

  Future<void> _load() async {
    final s = _services;
    if (s == null) return;
    try {
      final items = await s.attachments.listFor(widget.ownerType, widget.ownerId);
      if (mounted) setState(() => _items = items);
    } catch (_) {}
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  String _sizeText(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)}KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)}MB';
  }

  Future<void> _pick() async {
    final s = _services;
    if (s == null || _busy) return;
    setState(() => _busy = true);
    try {
      final group = XTypeGroup(
        label: AppStrings.of(context).tr('图片或 PDF'),
        extensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
        mimeTypes: ['image/jpeg', 'image/png', 'image/webp', 'application/pdf'],
      );
      XFile? f;
      try {
        f = await openFile(acceptedTypeGroups: [group]);
      } catch (e) {
        _snack('${AppStrings.of(context).tr('无法打开文件选择器：')}$e');
        return;
      }
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > AttachmentService.largeFileWarningBytes) {
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(AppStrings.of(context).tr('文件较大')),
            content: Text('${AppStrings.of(context).tr('该文件约 ')}${(bytes.length / 1024 / 1024).toStringAsFixed(1)}${AppStrings.of(context).tr(' MB，加密同步与打开可能需要较长时间，仍要添加？')}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('仍要添加'))),
            ],
          ),
        );
        if (ok != true) return;
      }
      final mime = (f.mimeType != null && f.mimeType!.isNotEmpty) ? f.mimeType!.toLowerCase() : AttachmentService.mimeForFileName(f.name);
      if (!AttachmentService.allowedMimes.contains(mime)) {
        _snack(AppStrings.of(context).tr('仅支持图片（JPG/PNG/WebP）或 PDF 文件'));
        return;
      }
      await s.attachments.addBytes(ownerType: widget.ownerType, ownerId: widget.ownerId, bytes: bytes, fileName: f.name, mime: mime);
      s.notifyChanged();
      await _load();
      _snack(AppStrings.of(context).tr('已加密保存为重要附件，将在同步时上传'));
    } catch (e) {
      _snack('${AppStrings.of(context).tr('添加附件失败：')}$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Attachment a) async {
    final s = _services;
    if (s == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (a.mime.startsWith('image/')) {
        // 图片在应用内解密预览，不落明文临时文件、不调用系统查看器
        final bytes = await s.attachments.readBytes(a);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 6, 0),
                  child: Row(
                    children: [
                      Expanded(child: Text(a.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close), tooltip: AppStrings.of(context).tr('关闭')),
                    ],
                  ),
                ),
                SizedBox(
                  width: double.maxFinite,
                  height: MediaQuery.of(ctx).size.height * 0.65,
                  child: InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 4,
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, size: 48)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Text(AppStrings.of(context).tr('双指缩放/拖动查看；仅内存解密，不保存明文预览。'), style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
                ),
              ],
            ),
          ),
        );
      } else if (a.mime == 'application/pdf') {
        final path = await s.attachments.writePreview(a);
        if (!mounted) return;
        try {
          await showDialog<void>(context: context, builder: (_) => PdfPreviewDialog(pdfPath: path, fileName: a.fileName));
        } finally {
          try {
            final f = File(path);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      } else {
        _snack(AppStrings.of(context).tr('暂不支持打开该类型附件'));
      }
    } catch (e) {
      _snack('${AppStrings.of(context).tr('打开失败：')}$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recognize(Attachment a) async {
    final s = _services;
    if (s == null || _busy) return;
    setState(() {
      _busy = true;
      _ocrProgress = AppStrings.of(context).tr('准备识别…');
      _ocrCancel = false;
    });
    String? pdfPath;
    final tempFiles = <File>[];
    final renderer = widget.renderer ?? const PdfRenderService();
    final recognizeImage = widget.recognizer ?? OcrEngine.instance.recognize;
    final confidenceSamples = <double>[];
    void collectConfidence(OcrResult res) {
      for (final b in res.blocks) {
        if (b.text.trim().isNotEmpty) confidenceSamples.add(b.confidence);
      }
    }
    double? averageConfidence() => confidenceSamples.isEmpty ? null : confidenceSamples.reduce((a, b) => a + b) / confidenceSamples.length;
    try {
      if (a.mime.startsWith('image/')) {
        final imagePath = await s.attachments.writePreview(a);
        tempFiles.add(File(imagePath));
        if (mounted) setState(() => _ocrProgress = AppStrings.of(context).tr('正在识别图片…'));
        final res = await recognizeImage(imagePath);
        if (_ocrCancel) throw StateError(AppStrings.of(context).tr('已取消识别'));
        if (!res.ok) throw StateError(res.error ?? AppStrings.of(context).tr('未识别到有效文字'));
        collectConfidence(res);
        final text = res.text.trim();
        if (text.isEmpty) throw StateError(AppStrings.of(context).tr('未识别到有效文字'));
        final fields = DocumentFieldParser.parse(widget.ownerType, text);
        if (!mounted) return;
        final apply = await showDialog<bool>(
          context: context,
          builder: (_) => _OcrResultDialog(ownerType: widget.ownerType, fileName: a.fileName, text: text, fields: fields, confidence: averageConfidence()),
        );
        if (apply == true && !fields.isEmpty) {
          await _applyFields(s, fields);
        }
        return;
      }
      if (a.mime != 'application/pdf') throw StateError(AppStrings.of(context).tr('不支持识别该类型附件'));
      pdfPath = await s.attachments.writePreview(a);
      final extractText = widget.textExtractor ?? (p) => const PdfRenderService().extractText(p);
      final textLayer = (await extractText(pdfPath)).trim();
      if (textLayer.isNotEmpty) {
        final layerFields = DocumentFieldParser.parse(widget.ownerType, textLayer);
        if (_fieldsComplete(widget.ownerType, layerFields)) {
          if (!mounted) return;
          final applyLayer = await showDialog<bool>(
            context: context,
            builder: (_) => _OcrResultDialog(ownerType: widget.ownerType, fileName: a.fileName, text: textLayer, fields: layerFields),
          );
          if (applyLayer == true && !layerFields.isEmpty) {
            await _applyFields(s, layerFields);
          }
          return;
        }
      }
      var pageCount = 1;
      try {
        pageCount = await renderer.pageCount(pdfPath);
      } catch (_) {}
      final maxPages = widget.maxRecognizePages < 1 ? 1 : widget.maxRecognizePages;
      final limit = pageCount <= 0 ? 1 : (pageCount > maxPages ? maxPages : pageCount);
      final dir = await s.attachments.previewDirectory();
      final texts = <String>[];
      var rendered = 0;
      for (var page = 0; page < limit; page++) {
        if (_ocrCancel) throw StateError(AppStrings.of(context).tr('已取消识别'));
        if (mounted) setState(() => _ocrProgress = '${AppStrings.of(context).tr('正在识别第 ')}${page + 1}/$limit${AppStrings.of(context).tr(' 页…')}');
        final png = await renderer.renderPage(pdfPath, page: page, scale: 1.8);
        if (png.isEmpty) continue;
        rendered++;
        final pngFile = File('${dir.path}/ocr_${a.id}_${DateTime.now().microsecondsSinceEpoch}_p${page}.png');
        await pngFile.writeAsBytes(png, flush: true);
        tempFiles.add(pngFile);
        final res = await recognizeImage(pngFile.path);
        if (!res.ok) continue;
        collectConfidence(res);
        final pageText = res.text.trim();
        if (pageText.isNotEmpty) {
          texts.add(limit > 1 ? '${AppStrings.of(context).tr('—— 第 ')}${page + 1}${AppStrings.of(context).tr(' 页 ——')}\n$pageText' : pageText);
        }
        final partial = DocumentFieldParser.parse(widget.ownerType, texts.join('\n'));
        if (_fieldsComplete(widget.ownerType, partial)) break;
      }
      if (_ocrCancel) throw StateError(AppStrings.of(context).tr('已取消识别'));
      if (texts.isEmpty) {
        if (textLayer.isNotEmpty) {
          final layerFields = DocumentFieldParser.parse(widget.ownerType, textLayer);
          if (!mounted) return;
          final applyLayer = await showDialog<bool>(
            context: context,
            builder: (_) => _OcrResultDialog(ownerType: widget.ownerType, fileName: a.fileName, text: textLayer, fields: layerFields),
          );
          if (applyLayer == true && !layerFields.isEmpty) {
            await _applyFields(s, layerFields);
          }
          return;
        }
        throw StateError(rendered == 0 ? AppStrings.of(context).tr('PDF 页面渲染失败') : AppStrings.of(context).tr('未识别到有效文字'));
      }
      final text = texts.join('\n');
      final fields = DocumentFieldParser.parse(widget.ownerType, text);
      if (!mounted) return;
      final apply = await showDialog<bool>(
        context: context,
        builder: (_) => _OcrResultDialog(ownerType: widget.ownerType, fileName: a.fileName, text: text, fields: fields, confidence: averageConfidence()),
      );
      if (apply == true && !fields.isEmpty) {
        await _applyFields(s, fields);
      }
    } catch (e) {
      _snack(_ocrCancel ? AppStrings.of(context).tr('已取消识别') : '${AppStrings.of(context).tr('识别失败：')}$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _ocrProgress = null;
          _ocrCancel = false;
        });
      }
      for (final f in [if (pdfPath != null) File(pdfPath), ...tempFiles]) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
  }

  bool _fieldsComplete(String ownerType, ExtractedDocFields f) {
    if (ownerType == 'invoice') {
      return f.invoiceNo != null && f.seller != null && f.buyer != null && f.taxAmountCents != null;
    }
    if (ownerType == 'insurance') {
      return f.policyNo != null && f.insurer != null && f.coverageAmountCents != null && f.coverageStart != null && f.coverageEnd != null;
    }
    return false;
  }

  Future<void> _applyFields(AppServices s, ExtractedDocFields fields) async {
    if (widget.ownerType == 'invoice') {
      final cur = await s.invoices.getByTransaction(widget.ownerId);
      await s.invoices.update(
        widget.ownerId,
        invoiceNo: fields.invoiceNo ?? cur?.invoiceNo,
        seller: fields.seller ?? cur?.seller,
        buyer: fields.buyer ?? cur?.buyer,
        taxAmountCents: fields.taxAmountCents ?? cur?.taxAmountCents,
        imagePath: cur?.imagePath,
      );
    } else {
      await s.insurances.update(
        widget.ownerId,
        policyNo: fields.policyNo,
        insurer: fields.insurer,
        coverageAmountCents: fields.coverageAmountCents,
        coverageStart: fields.coverageStart,
        coverageEnd: fields.coverageEnd,
      );
    }
    s.notifyChanged();
    _snack('${AppStrings.of(context).tr('已将识别字段应用到')}${widget.ownerType == 'invoice' ? AppStrings.of(context).tr('发票') : AppStrings.of(context).tr('保单')}');
  }

  Future<void> _delete(Attachment a) async {
    final s = _services;
    if (s == null || _busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除附件？')),
        content: Text('${AppStrings.of(context).tr('将从本机移除「')}${a.fileName}${AppStrings.of(context).tr('」，并通过同步删除其它设备上的同一附件。')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('删除'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await s.attachments.softDelete(a.id);
      s.notifyChanged();
      await _load();
    } catch (e) {
      _snack('${AppStrings.of(context).tr('删除附件失败：')}$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hint = Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.attach_file, size: 15, color: cs.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(AppStrings.of(context).tr('重要附件（图片 / PDF）'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant)),
            const Spacer(),
            TextButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.add, size: 16),
              label: Text(AppStrings.of(context).tr('添加'), style: const TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ],
        ),
        if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 2),
            child: Text(AppStrings.of(context).tr('仅发票/保单的重要图片或 PDF 会加密同步；其它图片不会上传。'), style: hint),
          )
        else
          for (final a in _items)
            Row(
              children: [
                Icon(a.mime == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 17, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${a.fileName}${_sizeText(a.sizeBytes).isEmpty ? '' : ' · ${_sizeText(a.sizeBytes)}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(onPressed: _busy ? null : () => _open(a), style: TextButton.styleFrom(visualDensity: VisualDensity.compact), child: Text(AppStrings.of(context).tr('打开'), style: const TextStyle(fontSize: 12))),
                if (a.mime == 'application/pdf' || a.mime.startsWith('image/'))
                  TextButton(onPressed: _busy ? null : () => _recognize(a), style: TextButton.styleFrom(visualDensity: VisualDensity.compact), child: Text(AppStrings.of(context).tr('识别'), style: const TextStyle(fontSize: 12))),
                TextButton(onPressed: _busy ? null : () => _delete(a), style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: cs.error), child: Text(AppStrings.of(context).tr('删除'), style: const TextStyle(fontSize: 12))),
              ],
            ),
        if (_ocrProgress != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: Row(
              children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 8),
                Expanded(child: Text(_ocrProgress!, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant))),
                TextButton(
                  onPressed: _ocrCancel ? null : () => setState(() => _ocrCancel = true),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text(_ocrCancel ? AppStrings.of(context).tr('正在取消…') : AppStrings.of(context).tr('取消'), style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _OcrResultDialog extends StatelessWidget {
  final String ownerType;
  final String fileName;
  final String text;
  final ExtractedDocFields fields;
  final double? confidence;
  const _OcrResultDialog({required this.ownerType, required this.fileName, required this.text, required this.fields, this.confidence});

  @override
  Widget build(BuildContext context) {
    final lines = fields.linesFor(ownerType);
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('${AppStrings.of(context).tr('识别结果 · ')}$fileName', maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (lines.isNotEmpty) ...[
                Text(AppStrings.of(context).tr('可应用字段（确认后写入当前记录）'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text('• $l', style: const TextStyle(fontSize: 13))),
                const Divider(height: 18),
              ],
              if (confidence != null) ...[
                Text(
                  confidence! < 0.8 ? '${AppStrings.of(context).tr('识别置信度较低（')}${(confidence! * 100).round()}${AppStrings.of(context).tr('%），请重点核对字段')}' : '${AppStrings.of(context).tr('识别平均置信度：')}${(confidence! * 100).round()}%',
                  style: TextStyle(fontSize: 12, color: confidence! < 0.8 ? cs.error : cs.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
              ],
              Text(AppStrings.of(context).tr('OCR 文本'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              SelectableText(text.isEmpty ? AppStrings.of(context).tr('（空）') : text, style: const TextStyle(fontSize: 12, height: 1.5)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.of(context).tr('关闭'))),
        if (lines.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(AppStrings.of(context).tr('应用识别字段'))),
      ],
    );
  }
}
