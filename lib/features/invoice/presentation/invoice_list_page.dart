import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/money/money.dart';
import '../../attachments/presentation/attachment_section.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/invoice_repository.dart';

/// 发票管理：列出 OCR 写入/关联账目的发票，支持关键词过滤、查看流水、删除（进回收站）。
class InvoiceListPage extends StatefulWidget {
  const InvoiceListPage({super.key});

  @override
  State<InvoiceListPage> createState() => _InvoiceListPageState();
}

class _InvoiceListPageState extends State<InvoiceListPage> {
  AppServices? _s;
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _edit(InvoiceView v) async {
    final s = _s!;
    final noCtrl = TextEditingController(text: v.invoiceNo ?? '');
    final sellerCtrl = TextEditingController(text: v.seller ?? '');
    final buyerCtrl = TextEditingController(text: v.buyer ?? '');
    final taxCtrl = TextEditingController(text: v.taxAmountCents != null ? Money.cents(v.taxAmountCents!).format() : '');
    final imgCtrl = TextEditingController(text: v.imagePath ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('编辑发票信息')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: noCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('发票号'))),
              const SizedBox(height: 8),
              TextField(controller: sellerCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('销售方'))),
              const SizedBox(height: 8),
              TextField(controller: buyerCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('购买方'))),
              const SizedBox(height: 8),
              TextField(controller: taxCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppStrings.of(context).tr('税额（可留空）'), prefixText: '¥ ')),
              const SizedBox(height: 8),
              TextField(controller: imgCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('图片路径（可留空）'))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('保存'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final taxText = taxCtrl.text.trim();
      final int? tax = taxText.isEmpty ? null : Money.parse(taxText).cents;
      await s.invoices.update(
        v.transactionId,
        invoiceNo: noCtrl.text,
        seller: sellerCtrl.text,
        buyer: buyerCtrl.text,
        taxAmountCents: tax,
        clearTax: taxText.isEmpty,
        imagePath: imgCtrl.text,
      );
      s.notifyChanged();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('发票信息已更新'))));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is FormatException ? '${AppStrings.of(context).tr('税额无效：')}${e.message}' : '$e')));
    }
  }

  Future<void> _remove(InvoiceView v) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除这张发票？')),
        content: Text(AppStrings.of(context).tr('对应账目流水将进入回收站（30 天内可恢复），不会物理删除。')),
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
    await s.invoices.remove(v.transactionId);
    s.notifyChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final q = _query.trim().toLowerCase();
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('发票'), subtitle: AppStrings.of(context).tr('OCR 识别的发票与账目关联')),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(hintText: AppStrings.of(context).tr('搜索发票号 / 销售方 / 备注'), prefixIcon: Icon(Icons.search, size: 18)),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<InvoiceView>>(
                stream: s.invoices.watchAll(),
                builder: (context, snap) {
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final all = snap.data!;
                  final list = q.isEmpty
                      ? all
                      : all
                          .where((v) =>
                              (v.invoiceNo ?? '').toLowerCase().contains(q) ||
                              (v.seller ?? '').toLowerCase().contains(q) ||
                              (v.note ?? '').toLowerCase().contains(q))
                          .toList();
                  if (all.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有发票'),
                      hint: AppStrings.of(context).tr('在“拍照记账”识别到发票号后会自动登记；也可在账目详情查看发票信息'),
                      icon: Icons.receipt_long_outlined,
                    );
                  }
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('没有匹配的发票'),
                      hint: AppStrings.of(context).tr('换个关键词试试'),
                      icon: Icons.search_off,
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      final v = list[i];
                      return PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colors.text)),
                                ),
                                if (v.invoiceNo != null) PaperBadge(label: v.invoiceNo!),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text('${Money.cents(v.amountCents).format(symbol: true)} · ${v.localDate}', style: TextStyle(fontSize: 13, color: t.colors.text2)),
                            if (v.buyer != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text('${AppStrings.of(context).tr('购买方：')}${v.buyer}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ),
                            if (v.taxAmountCents != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text('${AppStrings.of(context).tr('税额：')}${Money.cents(v.taxAmountCents!).format(symbol: true)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ),
                            if (v.note != null && v.note!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(v.note!, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ),
                            const SizedBox(height: 4),
                            AttachmentSection(ownerType: 'invoice', ownerId: v.transactionId),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                TextButton(
                                  onPressed: () => _edit(v),
                                  child: Text(AppStrings.of(context).tr('编辑'), style: const TextStyle(fontSize: 12)),
                                ),
                                TextButton(
                                  onPressed: () => context.push('/ledger/${v.transactionId}'),
                                  child: Text(AppStrings.of(context).tr('查看流水'), style: const TextStyle(fontSize: 12)),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => _remove(v),
                                  style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                  child: Text(AppStrings.of(context).tr('删除'), style: const TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
