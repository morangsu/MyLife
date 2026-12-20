part of 'transaction_edit_page.dart';

/// 交易编辑页：初始化、分类刷新/管理、选日期与保存等状态动作（从页面拆出）。
extension TransactionEditPageActions on _TransactionEditPageState {
  Future<void> initImpl(AppServices s) async {
    applyState(() => _loading = true);
    final cats = await s.ledger.watchCategories().first;
    Transaction? txn;
    if (_isEdit) {
      txn = await s.ledger.getById(widget.id!);
    } else if (_isRefund) {
      txn = await s.ledger.getById(widget.refundOfId!);
    }
    if (!mounted) return;
    applyState(() {
      _loading = false;
      _categories = cats;
      if (_isEdit && txn != null) {
        _existing = txn;
        _kind = txn.kind == 'income' ? 'income' : 'expense';
        _amountCtrl.text = Money.cents(txn.amountCents).format();
        _noteCtrl.text = txn.note ?? '';
        _tagsCtrl.text = TagService.decode(txn.tagsJson).join(', ');
        _categoryId = txn.categoryId;
        _date = DateTime.fromMillisecondsSinceEpoch(txn.occurredAt);
      } else if (_isRefund && txn != null) {
        _original = txn;
      }
    });
  }

  Future<void> reloadCategoriesImpl() async {
    final s = _s;
    if (s == null) return;
    final cats = await s.ledger.watchCategories().first;
    if (!mounted) return;
    applyState(() {
      _categories = cats;
      if (_categoryId != null && !cats.any((c) => c.id == _categoryId)) _categoryId = null;
    });
  }

  Future<void> openCategoriesImpl() async {
    await context.push('/categories');
    if (mounted) await _reloadCategories();
  }

  Future<void> pickDateImpl() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? _s!.clock.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    final old = _date ?? _s!.clock.now();
    applyState(() => _date = DateTime(picked.year, picked.month, picked.day, old.hour, old.minute));
  }

  Future<void> saveImpl() async {
    final s = _s!;
    try {
      final money = Money.parse(_amountCtrl.text);
      final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
      final occurred = _date ?? s.clock.now();
      if (_isRefund) {
        await s.ledger.createRefund(originalId: widget.refundOfId!, amountCents: money.cents, occurredAt: occurred, note: note);
      } else if (_isEdit) {
        final existing = _existing;
        if (existing == null) throw StateError('账目不存在');
        if (existing.subtype == 'repayable' && money.cents != existing.amountCents) {
          await s.repayment.updateAmount(existing.id, money.cents);
          await s.ledger.updateTransaction(
            id: existing.id,
            categoryId: _categoryId,
            clearCategory: _categoryId == null,
            tags: tags,
            note: note ?? '',
            occurredAt: occurred,
          );
        } else {
          await s.ledger.updateTransaction(
            id: existing.id,
            amountCents: money.cents,
            categoryId: _categoryId,
            clearCategory: _categoryId == null,
            tags: tags,
            note: note ?? '',
            occurredAt: occurred,
          );
        }
      } else {
        await s.ledger.createTransaction(
          kind: _kind,
          amountCents: money.cents,
          occurredAt: occurred,
          categoryId: _categoryId,
          tags: tags,
          note: note,
        );
      }
      s.notifyChanged();
      if (!mounted) return;
      if (!_isEdit && !_isRefund && _asRepayable && _kind == 'expense') {
        context.pushReplacement('/repayment/new');
      } else if (context.canPop()) {
        context.pop();
      }
    } catch (e) {
      final msg = e is FormatException ? '${AppStrings.of(context).tr('金额或日期无效：')}${e.message}' : '$e';
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }
}
