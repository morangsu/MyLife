import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// C-02 新建/编辑卡片：发卡行、别名、后四位（可选）、账单日、还款日、额度（可选）、提前提醒天数。
class CreditCardEditPage extends StatefulWidget {
  const CreditCardEditPage({super.key, this.id});

  final int? id;

  @override
  State<CreditCardEditPage> createState() => _CreditCardEditPageState();
}

class _CreditCardEditPageState extends State<CreditCardEditPage> {
  AppServices? _s;
  final _bankCtrl = TextEditingController();
  final _nickCtrl = TextEditingController();
  final _last4Ctrl = TextEditingController();
  final _billingCtrl = TextEditingController(text: '5');
  final _dueCtrl = TextEditingController(text: '25');
  final _limitCtrl = TextEditingController();
  final _remindCtrl = TextEditingController(text: '3');
  bool _remindEnabled = true;
  bool _loaded = false;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      if (widget.id != null && !_loaded) {
        _loaded = true;
        _load(s, widget.id!);
      }
    }
  }

  Future<void> _load(AppServices s, int id) async {
    setState(() => _loading = true);
    final card = await s.credit.getCard(id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (card != null) {
        _bankCtrl.text = card.bankName;
        _nickCtrl.text = card.cardNickname ?? '';
        _last4Ctrl.text = card.last4 ?? '';
        _billingCtrl.text = '${card.billingDay}';
        _dueCtrl.text = '${card.dueDay}';
        _limitCtrl.text = card.creditLimitCents != null ? Money.cents(card.creditLimitCents!).format() : '';
        _remindCtrl.text = '${card.remindDays}';
        _remindEnabled = card.remindEnabled;
      }
    });
  }

  Future<void> _save() async {
    final s = _s!;
    try {
      final billing = int.tryParse(_billingCtrl.text.trim());
      final due = int.tryParse(_dueCtrl.text.trim());
      if (billing == null || due == null) throw FormatException(AppStrings.of(context).tr('账单日 / 还款日需为 1–31 的整数'));
      final limit = _limitCtrl.text.trim().isEmpty ? null : Money.parse(_limitCtrl.text).cents;
      final remind = int.tryParse(_remindCtrl.text.trim()) ?? 3;
      if (widget.id == null) {
        await s.credit.createCard(
          bankName: _bankCtrl.text,
          nickname: _nickCtrl.text.trim().isEmpty ? null : _nickCtrl.text.trim(),
          last4: _last4Ctrl.text.trim().isEmpty ? null : _last4Ctrl.text.trim(),
          billingDay: billing,
          dueDay: due,
          creditLimitCents: limit,
          remindDays: remind,
          remindEnabled: _remindEnabled,
        );
      } else {
        await s.credit.updateCard(
          id: widget.id!,
          bankName: _bankCtrl.text,
          nickname: _nickCtrl.text,
          last4: _last4Ctrl.text,
          billingDay: billing,
          dueDay: due,
          creditLimitCents: limit,
          clearLimit: limit == null,
          remindDays: remind,
          remindEnabled: _remindEnabled,
        );
      }
      s.notifyChanged();
      if (mounted && context.canPop()) context.pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _delete() async {
    final s = _s!;
    if (widget.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除卡片？')),
        content: Text(AppStrings.of(context).tr('卡片与账单将进入回收站（软删除），已有还款流水不会删除。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('删除')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.credit.softDeleteCard(widget.id!);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: widget.id == null ? AppStrings.of(context).tr('新建卡片') : AppStrings.of(context).tr('编辑卡片'), showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      children: [
                        FormFieldBox(label: AppStrings.of(context).tr('发卡行'), child: TextField(controller: _bankCtrl, decoration: const InputDecoration(hintText: '招商银行'))),
                        FormFieldBox(label: AppStrings.of(context).tr('别名'), child: TextField(controller: _nickCtrl, decoration: const InputDecoration(hintText: '招行信用卡'))),
                        FormFieldBox(label: AppStrings.of(context).tr('卡号后四位（可选）'), child: TextField(controller: _last4Ctrl, maxLength: 4, decoration: const InputDecoration(hintText: '3821'))),
                        Row(
                          children: [
                            Expanded(child: FormFieldBox(label: AppStrings.of(context).tr('账单日（1–31）'), child: TextField(controller: _billingCtrl, keyboardType: TextInputType.number))),
                            const SizedBox(width: 12),
                            Expanded(child: FormFieldBox(label: AppStrings.of(context).tr('还款日（1–31）'), child: TextField(controller: _dueCtrl, keyboardType: TextInputType.number))),
                          ],
                        ),
                        FormFieldBox(label: AppStrings.of(context).tr('额度（可选）'), child: TextField(controller: _limitCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: '50000.00'))),
                        FormFieldBox(label: AppStrings.of(context).tr('提前提醒天数'), child: TextField(controller: _remindCtrl, keyboardType: TextInputType.number)),
                        PaperCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(
                            children: [
                              Expanded(child: Text(AppStrings.of(context).tr('到期提醒'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                              Switch(value: _remindEnabled, onChanged: (v) => setState(() => _remindEnabled = v)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Text(AppStrings.of(context).tr('仅保存后四位用于识别，不存储完整卡号；每月第 N 日遇短月自动取月末。'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _save, child: Text(AppStrings.of(context).tr('保存卡片'))),
                        if (widget.id != null) ...[
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: _delete,
                            style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                            child: Text(AppStrings.of(context).tr('删除卡片')),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
