import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// L-02 记一笔 / L-03 编辑 / L-04 退款录入。
/// 金额走 Money.parse（最多 2 位小数、上限 1×10^12 分）；方向不提供 transfer（还款走 C-05）。
class TransactionEditPage extends StatefulWidget {
  const TransactionEditPage({super.key, this.id, this.refundOfId});

  final int? id;
  final int? refundOfId;

  @override
  State<TransactionEditPage> createState() => _TransactionEditPageState();
}

class _TransactionEditPageState extends State<TransactionEditPage> {
  AppServices? _s;
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  String _kind = 'expense';
  int? _categoryId;
  DateTime? _date;
  bool _asRepayable = false;
  bool _loaded = false;
  bool _loading = false;
  Transaction? _original;
  Transaction? _existing;
  List<Category> _categories = const [];

  bool get _isRefund => widget.refundOfId != null;
  bool get _isEdit => widget.id != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _date ??= s.clock.now();
      if (!_loaded) {
        _loaded = true;
        _init(s);
      }
    }
  }

  Future<void> _init(AppServices s) async {
    setState(() => _loading = true);
    final cats = await s.ledger.watchCategories().first;
    Transaction? txn;
    if (_isEdit) {
      txn = await s.ledger.getById(widget.id!);
    } else if (_isRefund) {
      txn = await s.ledger.getById(widget.refundOfId!);
    }
    if (!mounted) return;
    setState(() {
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

  Future<void> _reloadCategories() async {
    final s = _s;
    if (s == null) return;
    final cats = await s.ledger.watchCategories().first;
    if (!mounted) return;
    setState(() {
      _categories = cats;
      if (_categoryId != null && !cats.any((c) => c.id == _categoryId)) _categoryId = null;
    });
  }

  Future<void> _openCategories() async {
    await context.push('/categories');
    if (mounted) await _reloadCategories();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? _s!.clock.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    final old = _date ?? _s!.clock.now();
    setState(() => _date = DateTime(picked.year, picked.month, picked.day, old.hour, old.minute));
  }

  Future<void> _save() async {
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

  Widget _quickExpenseAction(BuildContext context, {required IconData icon, required String label, required VoidCallback onTap}) {
    final t = PaperTheme.of(context);
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15, color: t.colors.accentStrong),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        backgroundColor: t.colors.surface,
        foregroundColor: t.colors.text,
        side: BorderSide(color: t.colors.border),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final title = _isRefund ? AppStrings.of(context).tr('退款录入') : (_isEdit ? AppStrings.of(context).tr('编辑账目') : AppStrings.of(context).tr('记一笔'));
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: title, showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      children: [
                        if (_isRefund && _original != null) ...[
                          PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(AppStrings.of(context).tr('原支出'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const SizedBox(height: 6),
                                Text('${_original!.note ?? AppStrings.of(context).tr('未分类')} · ${_original!.localDate}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                const SizedBox(height: 8),
                                MoneyText('-${Money.cents(_original!.amountCents).format()}', size: 20),
                                const Divider(height: 20),
                                Text(AppStrings.of(context).tr('退款将记为一条收入并关联原支出；原支出记录保留不变。报表提供净额视图，预算不冲减。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (!_isRefund && !_isEdit) ...[
                          FormFieldBox(
                            label: AppStrings.of(context).tr('方向'),
                            child: Wrap(
                              spacing: 8,
                              children: [
                                PaperPill(label: AppStrings.of(context).tr('支出'), selected: _kind == 'expense', onTap: () => setState(() => _kind = 'expense')),
                                PaperPill(label: AppStrings.of(context).tr('收入'), selected: _kind == 'income', onTap: () => setState(() => _kind = 'income')),
                              ],
                            ),
                          ),
                        ],
                        FormFieldBox(
                          label: _isRefund ? AppStrings.of(context).tr('退款金额') : AppStrings.of(context).tr('金额'),
                          child: TextField(
                            controller: _amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                            decoration: InputDecoration(hintText: '0.00', prefixText: '¥ ', helperText: AppStrings.of(context).tr('最多 2 位小数 · 上限 100 亿元')),
                          ),
                        ),
                        if (!_isRefund)
                          FormFieldBox(
                            label: AppStrings.of(context).tr('分类'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final c in _categories)
                                      PaperPill(
                                        label: c.name,
                                        selected: _categoryId == c.id,
                                        onTap: () => setState(() => _categoryId = _categoryId == c.id ? null : c.id),
                                      ),
                                    if (_categories.isEmpty)
                                      Text(AppStrings.of(context).tr('还没有分类，先新建一个吧'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                TextButton.icon(
                                  onPressed: _openCategories,
                                  icon: const Icon(Icons.add, size: 16),
                                  label: Text(_categories.isEmpty ? AppStrings.of(context).tr('新建分类') : AppStrings.of(context).tr('管理 / 新建分类')),
                                ),
                              ],
                            ),
                          ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('标签（逗号分隔）'),
                          child: TextField(controller: _tagsCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('日常, 午饭'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('日期'),
                          child: PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            onTap: _pickDate,
                            child: Row(
                              children: [
                                Icon(Icons.calendar_today_outlined, size: 16, color: t.colors.text3),
                                const SizedBox(width: 8),
                                Text(localDate(_date ?? _s!.clock.now()), style: TextStyle(fontSize: 14, color: t.colors.text)),
                              ],
                            ),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('备注'),
                          child: TextField(controller: _noteCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('添加备注（可空）'))),
                        ),
                        if (!_isEdit && !_isRefund && _kind == 'expense')
                          PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(AppStrings.of(context).tr('设为回本项'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                      Text(AppStrings.of(context).tr('保存后进入回本项参数设置'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                    ],
                                  ),
                                ),
                                Switch(value: _asRepayable, onChanged: (v) => setState(() => _asRepayable = v)),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        if (!_isEdit && !_isRefund && _kind == 'expense')
                          PaperCard(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                            color: t.colors.accentSoft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.add_circle_outline, size: 15, color: t.colors.accentStrong),
                                    const SizedBox(width: 6),
                                    Text(AppStrings.of(context).tr('其他支出新建'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.accentStrong)),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _quickExpenseAction(context, icon: Icons.restaurant_outlined, label: AppStrings.of(context).tr('饮食记录'), onTap: () => context.push('/health/diet/new')),
                                    _quickExpenseAction(context, icon: Icons.directions_run_outlined, label: AppStrings.of(context).tr('运动记录'), onTap: () => context.push('/health/exercise/new')),
                                    _quickExpenseAction(context, icon: Icons.camera_alt_outlined, label: AppStrings.of(context).tr('拍照记账'), onTap: () => context.push('/ocr')),
                                    _quickExpenseAction(context, icon: Icons.auto_awesome_outlined, label: AppStrings.of(context).tr('AI 记账'), onTap: () => context.push('/ai')),
                                    _quickExpenseAction(context, icon: Icons.subscriptions_outlined, label: AppStrings.of(context).tr('订阅'), onTap: () => context.push('/subscriptions/new')),
                                    _quickExpenseAction(context, icon: Icons.shield_outlined, label: AppStrings.of(context).tr('保险'), onTap: () => context.push('/insurance/new')),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _save, child: Text(_isRefund ? AppStrings.of(context).tr('确认退款') : AppStrings.of(context).tr('保存'))),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
