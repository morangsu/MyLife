part of 'receipt_scan_page.dart';

/// OCR 扫描页：分类加载、选图、识别、确认落库等状态动作（从页面拆出）。
extension ReceiptScanPageActions on _ReceiptScanPageState {
  Future<void> loadCategoriesImpl(AppServices s) async {
    final cats = await s.ledger.watchCategories().first;
    if (mounted) applyState(() => _categories = cats);
  }

  Future<void> openCategoriesImpl() async {
    await context.push('/categories');
    final s = _s;
    if (s == null) return;
    final cats = await s.ledger.watchCategories().first;
    if (!mounted) return;
    applyState(() {
      _categories = cats;
      if (_categoryId != null && !cats.any((c) => c.id == _categoryId)) _categoryId = null;
    });
  }

  void snackImpl(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> pickImpl(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(source: source, maxWidth: 1600);
      if (picked == null) return;
      await _recognize(picked.path);
    } catch (e) {
      if (mounted) {
        applyState(() {
          _stage = _Stage.failed;
          _error = '${AppStrings.of(context).tr('无法打开图片：')}$e';
        });
      }
    }
  }

  Future<void> recognizeImpl(String path) async {
    final s = _s!;
    applyState(() {
      _stage = _Stage.recognizing;
      _imagePath = path;
      _error = null;
    });
    final res = await OcrEngine.instance.recognize(path);
    if (!mounted) return;
    if (res.outcome == OcrOutcome.failed || res.outcome == OcrOutcome.noText) {
      applyState(() {
        _stage = _Stage.failed;
        _result = res;
        _error = res.outcome == OcrOutcome.noText ? AppStrings.of(context).tr('没识别到有效内容（没有发现文字）') : (res.error ?? AppStrings.of(context).tr('识别失败'));
      });
      return;
    }
    final fields = ReceiptParser.parse(res.text);
    _amountCtrl.text = fields.amountCents != null ? Money.cents(fields.amountCents!).format() : '';
    _dateCtrl.text = fields.localDate ?? localDate(s.clock.now());
    _merchantCtrl.text = fields.merchant ?? '';
    _invoiceCtrl.text = fields.invoiceNo ?? '';
    _textCtrl.text = res.text;
    applyState(() {
      _stage = _Stage.confirm;
      _result = res;
      _fields = fields;
    });
  }

  Future<void> confirmImpl() async {
    final s = _s!;
    Money money;
    try {
      money = Money.parse(_amountCtrl.text);
    } catch (e) {
      _snack('${AppStrings.of(context).tr('金额无效：')}$e');
      return;
    }
    final dateText = _dateCtrl.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateText)) {
      _snack(AppStrings.of(context).tr('日期格式应为 YYYY-MM-DD'));
      return;
    }
    try {
      final d = parseLocalDate(dateText);
      if (d.year < 2000 || d.year > 2100 || d.month < 1 || d.month > 12 || d.day < 1) throw ArgumentError();
    } catch (_) {
      _snack(AppStrings.of(context).tr('日期无效'));
      return;
    }

    // 重复票据提示（O-04 / 优化 1）：图片 SHA-256 → 发票号 → 商户归一化 + 金额 + 日期
    final merchantText = _merchantCtrl.text.trim();
    final invoiceText = _invoiceCtrl.text.trim();
    final dups = await s.ocr.findDuplicates(
      amountCents: money.cents,
      localDate: dateText,
      merchant: merchantText.isEmpty ? null : merchantText,
      invoiceNo: invoiceText.isEmpty ? null : invoiceText,
      imagePath: _imagePath,
    );
    // 语义查重（优化 5）：用 OCR 商户 + 金额 + 日期找相似流水；无模型/失败自动忽略
    try {
      final probe = [if (merchantText.isNotEmpty) merchantText, Money.cents(money.cents).format(), dateText].join(' ');
      final hits = await s.semantic.findSimilarText(probe, entityTypes: {'transaction'}, minScore: 0.62, limit: 3);
      for (final h in hits) {
        if (dups.any((d) => d.id == h.entityId)) continue;
        final t = await s.ledger.getById(h.entityId);
        if (t == null || t.deletedAt != null || t.kind != 'expense') continue;
        dups.add(DuplicateCandidate(
          id: h.entityId,
          title: t.note?.isNotEmpty == true ? t.note! : AppStrings.of(context).tr('支出'),
          amountCents: t.amountCents,
          localDate: t.localDate,
          reason: '语义相似（${h.score.toStringAsFixed(2)}）',
        ));
      }
    } catch (_) {}
    var proceed = true;
    if (dups.isNotEmpty) {
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(AppStrings.of(context).tr('可能重复录入')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppStrings.of(context).tr('发现一条相似记录：'), style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              for (final d in dups) ...[
                Text('${d.title} · ${Money.cents(d.amountCents).format(symbol: true)} · ${d.localDate}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text('命中：${d.reason}', style: const TextStyle(fontSize: 11)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, 'view'), child: Text(AppStrings.of(context).tr('查看已有'))),
            TextButton(onPressed: () => Navigator.pop(ctx, 'ignore'), child: Text(AppStrings.of(context).tr('取消'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'keep'), child: Text(AppStrings.of(context).tr('仍然记一笔'))),
          ],
        ),
      );
      if (choice == 'view') {
        if (mounted) context.push('/ledger/${dups.first.id}');
        return;
      }
      proceed = choice == 'keep';
    }
    if (!proceed) return;

    applyState(() => _busy = true);
    try {
      final id = await s.ocr.saveReceipt(
        amountCents: money.cents,
        localDate: dateText,
        merchant: _merchantCtrl.text.trim().isEmpty ? null : _merchantCtrl.text.trim(),
        invoiceNo: _invoiceCtrl.text.trim().isEmpty ? null : _invoiceCtrl.text.trim(),
        imageSourcePath: _imagePath,
        categoryId: _categoryId,
      );
      s.notifyChanged();
      if (mounted) {
        applyState(() => _busy = false);
        context.pushReplacement('/ledger/$id');
      }
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('${AppStrings.of(context).tr('成账失败：')}$e');
    }
  }
}
