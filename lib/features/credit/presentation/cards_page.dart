import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// C-01 卡片列表：只存后四位，不存完整卡号；展示账单日/还款日。
class CreditCardsPage extends StatefulWidget {
  const CreditCardsPage({super.key});

  @override
  State<CreditCardsPage> createState() => _CreditCardsPageState();
}

class _CreditCardsPageState extends State<CreditCardsPage> {
  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/credit/new'),
        tooltip: '添加卡片',
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const PageHeader(title: '信用卡', subtitle: '卡片与账单', showBack: true),
            Expanded(
              child: StreamBuilder<List<CreditCard>>(
                stream: s.credit.watchCards(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final cards = snap.data!;
                  if (cards.isEmpty) {
                    return EmptyState(
                      title: '还没有信用卡',
                      hint: '添加一张卡，按账期生成占位账单并到期提醒',
                      icon: Icons.credit_card,
                      action: FilledButton(
                        onPressed: () => context.push('/credit/new'),
                        child: const Text('添加卡片'),
                      ),
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      for (final c in cards)
                        PaperCard(
                          margin: const EdgeInsets.only(bottom: 12),
                          onTap: () => context.push('/credit/${c.id}'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      c.cardNickname?.isNotEmpty == true ? c.cardNickname! : c.bankName,
                                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colors.text),
                                    ),
                                  ),
                                  const PaperBadge(label: '生效中', kind: BadgeKind.accent),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${c.bankName}${c.last4 != null && c.last4!.isNotEmpty ? ' · ···· ${c.last4}' : ''}',
                                style: TextStyle(fontSize: 12, color: t.colors.hint),
                              ),
                              const Divider(height: 20),
                              Row(
                                children: [
                                  Expanded(child: _kv(t, '额度', c.creditLimitCents != null ? Money.cents(c.creditLimitCents!).format(symbol: true, thousands: true) : '未设置')),
                                  Expanded(child: _kv(t, '账单日 / 还款日', '每月 ${c.billingDay} 日 / ${c.dueDay} 日')),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(PaperTheme t, String k, String v) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k, style: TextStyle(fontSize: 12, color: t.colors.hint)),
        const SizedBox(height: 2),
        Text(v, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colors.text)),
      ],
    );
  }
}
