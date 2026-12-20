import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/subscription_repository.dart';
import 'subscription_list_page.dart';

/// 新增订阅：登记名称/金额/周期/下次扣费日/分类；保存为 expense/subtype=subscription 流水 + 订阅附属行。
class SubscriptionNewPage extends StatefulWidget {
  const SubscriptionNewPage({super.key});

  @override
  State<SubscriptionNewPage> createState() => _SubscriptionNewPageState();
}

class _SubscriptionNewPageState extends State<SubscriptionNewPage> {
  AppServices? _s;
  final _nameCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  String _cycle = 'monthly';
  DateTime? _next;
  bool _autoRenew = true;
  int? _categoryId;
  List<Category> _categories = const [];
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _next ??= s.clock.now();
      _loadCategories(s);
    }
  }

  Future<void> _loadCategories(AppServices s) async {
    final cats = await s.ledger.watchCategories().first;
    if (mounted) setState(() => _categories = cats);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = _s!;
    Money money;
    try {
      money = Money.parse(_amountCtrl.text);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('金额无效：')}$e')));
      return;
    }
    setState(() => _busy = true);
    try {
      final d = _next ?? s.clock.now();
      await s.subscriptions.create(
        amountCents: money.cents,
        billingCycle: _cycle,
        nextBillingAt: DateTime(d.year, d.month, d.day, 9),
        note: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
        categoryId: _categoryId,
        autoRenew: _autoRenew,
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

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('新增订阅'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  FormFieldBox(
                    label: AppStrings.of(context).tr('名称 / 备注'),
                    child: TextField(controller: _nameCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：音乐订阅'))),
                  ),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('金额'),
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: '0.00', prefixText: '¥ '),
                    ),
                  ),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('周期'),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in SubscriptionRepository.cycles)
                          PaperPill(label: cycleLabel(c), selected: _cycle == c, onTap: () => setState(() => _cycle = c)),
                      ],
                    ),
                  ),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('下次扣费日'),
                    child: PaperCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _next ?? s.clock.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => _next = picked);
                      },
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today_outlined, size: 16, color: t.colors.text3),
                          const SizedBox(width: 8),
                          Text(localDate(_next ?? s.clock.now()), style: TextStyle(fontSize: 14, color: t.colors.text)),
                        ],
                      ),
                    ),
                  ),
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
                  PaperCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(AppStrings.of(context).tr('自动续费标记'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              Text(AppStrings.of(context).tr('仅用于文案提示，不会触发后台自动扣账'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            ],
                          ),
                        ),
                        Switch(value: _autoRenew, onChanged: (v) => setState(() => _autoRenew = v)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    color: t.colors.accentSoft,
                    child: Text(AppStrings.of(context).tr('订阅到期只会发本地通知“本期续费，请确认”，绝不自动生成流水；需要你在订阅页点“确认续费”。'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? AppStrings.of(context).tr('保存中…') : AppStrings.of(context).tr('保存订阅'))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
