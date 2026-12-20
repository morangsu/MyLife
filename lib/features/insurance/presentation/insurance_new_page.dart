import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// 新增保险：保费（expense/subtype=insurance）+ 保单号/保险公司/保额/保障起止/备注/分类。
class InsuranceNewPage extends StatefulWidget {
  const InsuranceNewPage({super.key});

  @override
  State<InsuranceNewPage> createState() => _InsuranceNewPageState();
}

class _InsuranceNewPageState extends State<InsuranceNewPage> {
  AppServices? _s;
  final _noteCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _insurerCtrl = TextEditingController();
  final _policyCtrl = TextEditingController();
  final _coverageCtrl = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  int? _categoryId;
  List<Category> _categories = const [];
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _loadCategories(s);
    }
  }

  Future<void> _loadCategories(AppServices s) async {
    final cats = await s.ledger.watchCategories().first;
    if (mounted) setState(() => _categories = cats);
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _amountCtrl.dispose();
    _insurerCtrl.dispose();
    _policyCtrl.dispose();
    _coverageCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final now = _s!.clock.now();
    final init = (start ? _start : _end) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _save() async {
    final s = _s!;
    Money premium;
    try {
      premium = Money.parse(_amountCtrl.text);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('保费无效：')}$e')));
      return;
    }
    int? coverage;
    if (_coverageCtrl.text.trim().isNotEmpty) {
      try {
        coverage = Money.parse(_coverageCtrl.text).cents;
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('保额无效：')}$e')));
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await s.insurances.create(
        amountCents: premium.cents,
        insurer: _insurerCtrl.text.trim().isEmpty ? null : _insurerCtrl.text.trim(),
        policyNo: _policyCtrl.text.trim().isEmpty ? null : _policyCtrl.text.trim(),
        coverageAmountCents: coverage,
        coverageStart: _start == null ? null : localDate(_start!),
        coverageEnd: _end == null ? null : localDate(_end!),
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        categoryId: _categoryId,
      );
      s.notifyChanged();
      if (mounted && context.canPop()) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('保存失败：')}$e')));
      }
    }
  }

  Widget _dateRow(PaperTheme t, String label, DateTime? value, VoidCallback onPick, VoidCallback? onClear) {
    return FormFieldBox(
      label: label,
      child: PaperCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: onPick,
        child: Row(
          children: [
            Icon(Icons.calendar_today_outlined, size: 16, color: t.colors.text3),
            const SizedBox(width: 8),
            Expanded(child: Text(value == null ? AppStrings.of(context).tr('未填写') : localDate(value), style: TextStyle(fontSize: 14, color: value == null ? t.colors.hint : t.colors.text))),
            if (value != null && onClear != null)
              InkWell(onTap: onClear, child: Icon(Icons.close, size: 18, color: t.colors.text3)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('新增保险'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  FormFieldBox(label: AppStrings.of(context).tr('名称 / 备注'), child: TextField(controller: _noteCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：百万医疗险')))),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('保费（计入支出）'),
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: '0.00', prefixText: '¥ '),
                    ),
                  ),
                  FormFieldBox(label: AppStrings.of(context).tr('保险公司'), child: TextField(controller: _insurerCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：某某保险')))),
                  FormFieldBox(label: AppStrings.of(context).tr('保单号'), child: TextField(controller: _policyCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('可空')))),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('保额（可选）'),
                    child: TextField(
                      controller: _coverageCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: '0.00', prefixText: '¥ '),
                    ),
                  ),
                  _dateRow(t, AppStrings.of(context).tr('保障开始日期（可选）'), _start, () => _pickDate(start: true), () => setState(() => _start = null)),
                  _dateRow(t, AppStrings.of(context).tr('保障结束日期（可选）'), _end, () => _pickDate(start: false), () => setState(() => _end = null)),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('分类（可选）'),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in _categories)
                          PaperPill(label: c.name, selected: _categoryId == c.id, onTap: () => setState(() => _categoryId = _categoryId == c.id ? null : c.id)),
                      ],
                    ),
                  ),
                  FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? AppStrings.of(context).tr('保存中…') : AppStrings.of(context).tr('保存保险'))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
