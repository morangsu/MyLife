part of 'attachment_section.dart';

/// 附件区：选择/打开/OCR 识别/字段应用/删除等状态动作（从页面拆出）。
extension AttachmentSectionActions on _AttachmentSectionState {
  Future<void> pickImpl() async {
    final s = _services;
    if (s == null || _busy) return;
    applyState(() => _busy = true);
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
      if (mounted) applyState(() => _busy = false);
    }
  }

  Future<void> openImpl(Attachment a) async {
    final s = _services;
    if (s == null || _busy) return;
    applyState(() => _busy = true);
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
      if (mounted) applyState(() => _busy = false);
    }
  }


  bool fieldsCompleteImpl(String ownerType, ExtractedDocFields f) {
    if (ownerType == 'invoice') {
      return f.invoiceNo != null && f.seller != null && f.buyer != null && f.taxAmountCents != null;
    }
    if (ownerType == 'insurance') {
      return f.policyNo != null && f.insurer != null && f.coverageAmountCents != null && f.coverageStart != null && f.coverageEnd != null;
    }
    return false;
  }

  Future<void> applyFieldsImpl(AppServices s, ExtractedDocFields fields) async {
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

  Future<void> deleteImpl(Attachment a) async {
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
    applyState(() => _busy = true);
    try {
      await s.attachments.softDelete(a.id);
      s.notifyChanged();
      await _load();
    } catch (e) {
      _snack('${AppStrings.of(context).tr('删除附件失败：')}$e');
    } finally {
      if (mounted) applyState(() => _busy = false);
    }
  }
}