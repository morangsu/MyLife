import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/clock/clock.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/recycle_bin_repository.dart';

/// G-03 回收站：全局统一；软删除保留 30 天，支持恢复 / 彻底删除（二次确认）。
class RecycleBinPage extends StatefulWidget {
  const RecycleBinPage({super.key});

  @override
  State<RecycleBinPage> createState() => _RecycleBinPageState();
}

class _RecycleBinPageState extends State<RecycleBinPage> {
  AppServices? _s;
  Future<List<RecycleEntry>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = s.recycleBin.listAll();
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _s!.recycleBin.listAll();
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

  Future<void> _restore(RecycleEntry e) async {
    final s = _s!;
    try {
      await s.recycleBin.restore(e.type, e.id);
      s.notifyChanged();
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err')));
    }
  }

  Future<void> _purge(RecycleEntry e) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('彻底删除？'),
        content: Text('“${e.title}”将被物理移除，不可恢复；附属数据与审计一并清理。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('彻底删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.recycleBin.purge(e.type, e.id);
    s.notifyChanged();
  }

  Future<void> _purgeAll() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站？'),
        content: const Text('回收站内所有条目将被物理移除，不可恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = await s.recycleBin.purgeAll();
    s.notifyChanged();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已彻底删除 $n 条')));
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final now = s.clock.now();
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: '回收站',
              subtitle: '删除的条目保留 30 天',
              showBack: true,
              actions: [
                TextButton(onPressed: _purgeAll, child: const Text('清空')),
              ],
            ),
            Expanded(
              child: FutureBuilder<List<RecycleEntry>>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return const EmptyState(
                      title: '回收站是空的',
                      hint: '删除的记录会先出现在这里，30 天后自动彻底删除',
                      icon: Icons.delete_outline,
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final e = list[i];
                      final deletedAt = DateTime.fromMillisecondsSinceEpoch(e.deletedAt);
                      final ageDays = now.difference(deletedAt).inDays;
                      final remain = (30 - ageDays).clamp(0, 30);
                      return PaperCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(_iconFor(e.type), size: 18, color: t.colors.text3),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text('${e.subtitle} · ${localDate(deletedAt)} 删除 · 剩余 $remain 天', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton(onPressed: () => _restore(e), child: const Text('恢复', style: TextStyle(fontSize: 12))),
                                TextButton(
                                  onPressed: () => _purge(e),
                                  style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                  child: const Text('彻底删除', style: TextStyle(fontSize: 12)),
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

  static IconData _iconFor(String type) {
    switch (type) {
      case 'todo':
        return Icons.check_box_outlined;
      case 'journal':
        return Icons.menu_book_outlined;
      case 'credit_card':
        return Icons.credit_card;
      case 'credit_card_bill':
        return Icons.receipt_long_outlined;
      default:
        return Icons.account_balance_wallet_outlined;
    }
  }
}
