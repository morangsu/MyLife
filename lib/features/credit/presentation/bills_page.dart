import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// C-03 账单列表：按账期列出占位账单；应还额可空（显示“待填写”）。
class CreditBillsPage extends StatefulWidget {
  const CreditBillsPage({super.key, required this.cardId});

  final int cardId;

  @override
  State<CreditBillsPage> createState() => _CreditBillsPageState();
}

class _CreditBillsPageState extends State<CreditBillsPage> {
  AppServices? _s;
  Future<CreditCard?>? _cardFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _cardFuture = s.credit.getCard(widget.cardId);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _s!.credit.getCard(widget.cardId);
      setState(() {
        _cardFuture = next;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _ensureThisMonth() async {
    final s = _s!;
    try {
      final bill = await s.credit.ensureBillForMonth(widget.cardId, monthKey(s.clock.now()));
      s.notifyChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(bill == null ? '生成失败' : '本月占位账单已存在或已生成（应还额待填写）'),
        ));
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
        child: FutureBuilder<CreditCard?>(
          future: _cardFuture,
          builder: (context, cardSnap) {
            final card = cardSnap.data;
            final name = card == null ? '信用卡账单' : (card.cardNickname?.isNotEmpty == true ? card.cardNickname! : card.bankName);
            return Column(
              children: [
                PageHeader(
                  title: name,
                  subtitle: card?.last4 != null ? '···· ${card!.last4}' : '账单',
                  showBack: true,
                  actions: [
                    if (card != null)
                      IconButton(
                        onPressed: () => context.push('/credit/${card.id}/edit'),
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: '编辑卡片',
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _ensureThisMonth,
                          icon: const Icon(Icons.add_card, size: 16),
                          label: const Text('生成本月占位账单', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: StreamBuilder<List<CreditCardBill>>(
                    stream: s.credit.watchBills(widget.cardId),
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final bills = snap.data!;
                      if (bills.isEmpty) {
                        return EmptyState(
                          title: '暂无账单',
                          hint: '每账期自动建占位账单，应还额请按银行账单填写',
                          icon: Icons.receipt_long_outlined,
                          action: FilledButton(onPressed: _ensureThisMonth, child: const Text('生成本月占位账单')),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                        children: [
                          for (final b in bills)
                            PaperCard(
                              margin: const EdgeInsets.only(bottom: 12),
                              onTap: () => context.push('/credit/bill/${b.id}'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text('${b.statementMonth} 账期', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                      ),
                                      _StatusBadge(status: b.status),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text('到期 ${b.dueDate}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                  const Divider(height: 18),
                                  Row(
                                    children: [
                                      Text('应还额', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                      const Spacer(),
                                      Text(
                                        b.statementAmountCents != null ? Money.cents(b.statementAmountCents!).format(symbol: true, thousands: true) : '待填写',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: b.statementAmountCents != null ? t.colors.text : t.colors.accentStrong,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 4),
                          PaperCard(
                            color: t.colors.accentSoft,
                            child: Text('账单金额请按银行账单填写，App 不会自动汇总您的信用卡消费。', style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'paid':
        return const PaperBadge(label: '已还', kind: BadgeKind.ok);
      case 'partial':
        return const PaperBadge(label: '部分还款', kind: BadgeKind.warn);
      case 'overdue':
        return const PaperBadge(label: '已逾期', kind: BadgeKind.danger);
      default:
        return const PaperBadge(label: '待还', kind: BadgeKind.accent);
    }
  }
}
