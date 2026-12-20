part of 'attachment_section.dart';

/// 附件区：OCR 识别流程（从 actions 拆出）。
extension AttachmentSectionRecognition on _AttachmentSectionState {
  Future<void> recognizeImpl(Attachment a) async {
    final s = _services;
    if (s == null || _busy) return;
    applyState(() {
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
        if (mounted) applyState(() => _ocrProgress = AppStrings.of(context).tr('正在识别图片…'));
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
        if (mounted) applyState(() => _ocrProgress = '${AppStrings.of(context).tr('正在识别第 ')}${page + 1}/$limit${AppStrings.of(context).tr(' 页…')}');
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
        applyState(() {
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
}
