import 'package:drift/drift.dart' hide Column;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// R-03 新建回本项：关联一笔已有 expense（1:1），不复制金额；模式 by_uses / by_time，N/M≥1。
class RepaymentNewPage extends StatefulWidget {
  const RepaymentNewPage({super.key});

  @override
  State<RepaymentNewPage> createState() => _RepaymentNewPageState();
}

class _RepaymentNewPageState extends State<RepaymentNewPage> {
  AppServices? _s;
  Future<List<Transaction>>? _future;
  Transaction? _selected;
  String _mode = 'by_uses';
  final _nCtrl = TextEditingController(text: '10');
  final _mCtrl = TextEditingController(text: '12');
  DateTime? _start;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _start ??= s.clock.now();
      _future = _load(s);
    }
  }

  Future<List<Transaction>> _load(AppServices s) async {
    final rows = await (s.db.select(s.db.transactions)
          ..where((t) => t.deletedAt.isNull() & t.kind.equals('expense') & t.subtype.isNotValue('repayable'))
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
        .get();
    final repayable = await s.db.select(s.db.repayableItems).get();
    final ids = {for (final r in repayable) r.transactionId};
    return rows.where((t) => !ids.contains(t.id)).toList();
  }

  Future<void> _save() async {
    final s = _s!;
    final txn = _selected;
    if (txn == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('请先选择关联支出'))));
      return;
    }
    try {
      final uses = int.tryParse(_nCtrl.text.trim());
      final months = int.tryParse(_mCtrl.text.trim());
      await s.repayment.create(
        transactionId: txn.id,
        mode: _mode,
        expectedUses: _mode == 'by_uses' ? uses : null,
        expectedMonths: _mode == 'by_time' ? months : null,
        startDate: localDate(_start!),
      );
      s.notifyChanged();
      if (mounted) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/repayment');
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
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
            PageHeader(title: AppStrings.of(context).tr('新建回本项'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  FormFieldBox(
                    label: AppStrings.of(context).tr('关联支出（必选）'),
                    child: FutureBuilder<List<Transaction>>(
                      future: _future,
                      builder: (context, snap) {
                        if (!snap.hasData) {
                          return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                        }
                        final list = snap.data!;
                        if (list.isEmpty) {
                          return PaperCard(
                            child: Text(AppStrings.of(context).tr('暂无可关联的支出（回本项必须关联一笔未设为回本的支出）'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          );
                        }
                        return Column(
                          children: [
                            for (final x in list)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: PaperCard(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  color: _selected?.id == x.id ? t.colors.accentSoft : null,
                                  onTap: () => setState(() => _selected = x),
                                  child: Row(
                                    children: [
                                      Icon(_selected?.id == x.id ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: _selected?.id == x.id ? t.colors.accentStrong : t.colors.text3),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(x.note != null && x.note!.isNotEmpty ? x.note! : AppStrings.of(context).tr('支出'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colors.text)),
                                            Text('${x.localDate} · ${Money.cents(x.amountCents).format(symbol: true)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('摊薄模式'),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        PaperPill(label: AppStrings.of(context).tr('按次数'), selected: _mode == 'by_uses', onTap: () => setState(() => _mode = 'by_uses')),
                        PaperPill(label: AppStrings.of(context).tr('按时间'), selected: _mode == 'by_time', onTap: () => setState(() => _mode = 'by_time')),
                      ],
                    ),
                  ),
                  if (_mode == 'by_uses')
                    FormFieldBox(
                      label: AppStrings.of(context).tr('预计使用次数 N'),
                      child: TextField(controller: _nCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'N ≥ 1')),
                    )
                  else
                    FormFieldBox(
                      label: AppStrings.of(context).tr('预计使用月份 M'),
                      child: TextField(controller: _mCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'M ≥ 1')),
                    ),
                  FormFieldBox(
                    label: AppStrings.of(context).tr('开始日期'),
                    child: PaperCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _start ?? s.clock.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => _start = picked);
                      },
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today_outlined, size: 16, color: t.colors.text3),
                          const SizedBox(width: 8),
                          Text(localDate(_start ?? s.clock.now()), style: TextStyle(fontSize: 14, color: t.colors.text)),
                        ],
                      ),
                    ),
                  ),
                  PaperCard(
                    color: t.colors.accentSoft,
                    child: Text(AppStrings.of(context).tr('回本项不改变记账金额，只跟踪使用进度；预计次数 / 月数需 ≥1。'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _save, child: Text(AppStrings.of(context).tr('创建回本项'))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
