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
import '../../semantic/domain/embedder.dart';

/// L-03 账目详情 / 编辑：来源 / AI 标识只读；删除为软删；退款仅对 kind=expense 开放。
class TransactionDetailPage extends StatefulWidget {
  const TransactionDetailPage({super.key, required this.id});

  final int id;

  @override
  State<TransactionDetailPage> createState() => _TransactionDetailPageState();
}

class _TransactionDetailPageState extends State<TransactionDetailPage> {
  AppServices? _s;
  Future<_Detail?>? _future;
  Future<List<SemanticHit>>? _sim;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = _load(s);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _load(_s!);
      setState(() {
        _future = next;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<_Detail?> _load(AppServices s) async {
    final txn = await s.ledger.getById(widget.id);
    if (txn == null) return null;
    _sim = _loadSimilar(s, txn);
    String? catName;
    if (txn.categoryId != null) {
      final cat = await (s.db.select(s.db.categories)..where((c) => c.id.equals(txn.categoryId!))).getSingleOrNull();
      catName = cat?.name;
    }
    final refunded = txn.kind == 'expense' ? await s.ledger.refundedTotal(txn.id) : 0;
    Invoice? invoice;
    if (txn.subtype == 'invoice') {
      invoice = await (s.db.select(s.db.invoices)..where((i) => i.transactionId.equals(txn.id))).getSingleOrNull();
    }
    return _Detail(txn: txn, categoryName: catName, refundedCents: refunded, invoice: invoice);
  }

  Future<List<SemanticHit>> _loadSimilar(AppServices s, Transaction txn) async {
    try {
      final text = [
        if (txn.note?.isNotEmpty == true) txn.note!,
        Money.cents(txn.amountCents).format(),
        txn.localDate,
      ].join(' ');
      return await s.semantic.findSimilarText(
        text,
        entityTypes: {'transaction'},
        minScore: 0.45,
        limit: 3,
        excludeKey: 'transaction:${txn.id}',
      );
    } catch (_) {
      return const [];
    }
  }

  Future<void> _delete() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除这笔账目？')),
        content: Text(AppStrings.of(context).tr('删除后进入回收站，30 天后物理删除。')),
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
    await s.ledger.softDeleteTransaction(widget.id);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: FutureBuilder<_Detail?>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done && !snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snap.data;
            if (data == null) {
              return Column(
                children: [
                  PageHeader(title: AppStrings.of(context).tr('账目详情'), showBack: true),
                  Expanded(
                    child: EmptyState(
                      title: AppStrings.of(context).tr('账目不存在'),
                      icon: Icons.receipt_long_outlined,
                      action: FilledButton(onPressed: () => context.pop(), child: Text(AppStrings.of(context).tr('返回'))),
                    ),
                  ),
                ],
              );
            }
            final txn = data.txn;
            final isTransfer = txn.kind == 'transfer';
            final money = Money.cents(txn.amountCents);
            final sign = txn.kind == 'expense' ? '-' : (txn.kind == 'income' ? '+' : '');
            final amountColor = txn.kind == 'income' ? t.colors.success : (isTransfer ? t.colors.text3 : t.colors.text);
            final time = DateTime.fromMillisecondsSinceEpoch(txn.occurredAt);
            final tags = TagService.decode(txn.tagsJson);
            return Column(
              children: [
                PageHeader(
                  title: AppStrings.of(context).tr('账目详情'),
                  showBack: true,
                  actions: [
                    IconButton(
                      onPressed: () => context.push('/ledger/${txn.id}/edit'),
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: AppStrings.of(context).tr('编辑'),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        child: Column(
                          children: [
                            Wrap(
                              spacing: 6,
                              children: [
                                PaperBadge(label: _kindLabel(txn.kind), kind: isTransfer ? BadgeKind.neutral : BadgeKind.accent),
                                PaperBadge(label: _sourceLabel(txn.source), kind: txn.source == 'ai' ? BadgeKind.accent : BadgeKind.neutral),
                                if (txn.aiGenerated) PaperBadge(label: AppStrings.of(context).tr('AI 生成'), kind: BadgeKind.accent),
                              ],
                            ),
                            const SizedBox(height: 10),
                            MoneyText('$sign${money.format()}', size: 34, color: amountColor),
                            const SizedBox(height: 4),
                            Text(
                              '${data.categoryName ?? (isTransfer ? AppStrings.of(context).tr('信用卡还款') : AppStrings.of(context).tr('未分类'))} · ${localDate(time)} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                              style: TextStyle(fontSize: 12, color: t.colors.hint),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          children: [
                            _kv(t, AppStrings.of(context).tr('分类'), data.categoryName ?? (isTransfer ? '—' : AppStrings.of(context).tr('未分类'))),
                            _kv(t, AppStrings.of(context).tr('标签'), tags.isEmpty ? '—' : tags.map((e) => '#$e').join(' ')),
                            _kv(t, AppStrings.of(context).tr('备注'), txn.note ?? '—'),
                            _kv(t, AppStrings.of(context).tr('来源'), AppStrings.of(context).tr(_sourceLabel(txn.source))),
                            if (txn.kind == 'expense') _kv(t, AppStrings.of(context).tr('已退合计'), Money.cents(data.refundedCents).format(symbol: true)),
                            _kv(t, AppStrings.of(context).tr('记录时间'), '${localDate(DateTime.fromMillisecondsSinceEpoch(txn.createdAt))}'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (txn.subtype == 'repayable')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: OutlinedButton.icon(
                            onPressed: () => context.push('/repayment/${txn.id}'),
                            icon: const Icon(Icons.autorenew, size: 16),
                            label: Text(AppStrings.of(context).tr('查看回本进度')),
                          ),
                        ),
                      if (data.invoice != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(AppStrings.of(context).tr('发票信息'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const SizedBox(height: 6),
                                _kv(t, AppStrings.of(context).tr('发票号'), data.invoice!.invoiceNo ?? '—'),
                                _kv(t, AppStrings.of(context).tr('销售方'), data.invoice!.seller ?? '—'),
                                _kv(t, AppStrings.of(context).tr('图片'), data.invoice!.imagePath ?? '—'),
                              ],
                            ),
                          ),
                        ),
                      if (txn.kind != 'transfer')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: FutureBuilder<List<SemanticHit>>(
                            future: _sim,
                            builder: (context, ssnap) {
                              final hits = ssnap.data ?? const <SemanticHit>[];
                              if (hits.isEmpty) return const SizedBox.shrink();
                              return PaperCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(AppStrings.of(context).tr('相似流水推荐'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                    const SizedBox(height: 6),
                                    for (final h in hits)
                                      InkWell(
                                        onTap: () => context.push('/ledger/\${h.entityId}'),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                          child: Row(
                                            children: [
                                              Expanded(child: Text(h.chunkText.replaceAll('\n', ' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.text2))),
                                              const SizedBox(width: 8),
                                              Text('相似度 \${h.score.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      if (txn.kind == 'expense') ...[
                        FilledButton(
                          onPressed: () => context.push('/ledger/${txn.id}/refund'),
                          child: Text(AppStrings.of(context).tr('退款')),
                        ),
                        const SizedBox(height: 8),
                      ],
                      OutlinedButton(
                        onPressed: _delete,
                        style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                        child: Text(AppStrings.of(context).tr('删除（进回收站）')),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _kv(PaperTheme t, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 72, child: Text(k, style: TextStyle(fontSize: 13, color: t.colors.hint))),
          Expanded(child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colors.text))),
        ],
      ),
    );
  }

  static String _kindLabel(String kind) {
    switch (kind) {
      case 'income':
        return '收入';
      case 'expense':
        return '支出';
      case 'transfer':
        return '转账';
      default:
        return kind;
    }
  }

  static String _sourceLabel(String source) {
    switch (source) {
      case 'ocr':
        return '拍照';
      case 'ai':
        return 'AI';
      case 'import':
        return '导入';
      default:
        return '手动';
    }
  }
}

class _Detail {
  final Transaction txn;
  final String? categoryName;
  final int refundedCents;
  final Invoice? invoice;

  const _Detail({required this.txn, required this.categoryName, required this.refundedCents, this.invoice});
}
