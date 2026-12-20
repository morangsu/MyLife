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
part 'attachment_section_actions.dart';
part 'attachment_section_recognition.dart';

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

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _pick() => AttachmentSectionActions(this).pickImpl();
  Future<void> _open(Attachment a) => AttachmentSectionActions(this).openImpl(a);
  Future<void> _recognize(Attachment a) => AttachmentSectionRecognition(this).recognizeImpl(a);
  bool _fieldsComplete(String ownerType, ExtractedDocFields f) => AttachmentSectionActions(this).fieldsCompleteImpl(ownerType, f);
  Future<void> _applyFields(AppServices s, ExtractedDocFields fields) => AttachmentSectionActions(this).applyFieldsImpl(s, fields);
  Future<void> _delete(Attachment a) => AttachmentSectionActions(this).deleteImpl(a);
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
