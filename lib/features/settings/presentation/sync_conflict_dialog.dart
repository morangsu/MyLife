part of 'cloud_sync_page.dart';

/// 同步冲突详情对话框（从 795 行页面拆出，使用页面同一 library 的模型/主题）。
Future<void> showSyncConflictDialog(BuildContext context, List<SyncConflict> conflicts) async {
  final list = conflicts;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('同步冲突详情（${list.length}）'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: list.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final c = list[i];
            final fields = c.fields.isEmpty ? '删除/编辑冲突' : c.fields.join(', ');
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${c.table} · #${c.localKey ?? c.gid ?? '-'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('冲突字段：$fields', style: const TextStyle(fontSize: 12)),
                  Text('保留：${c.winner == 'local' ? '本机版本' : '远端版本'} · 本地 rev ${c.localRev} / 远端 rev ${c.remoteRev}', style: const TextStyle(fontSize: 11)),
                ],
              ),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭'))],
    ),
  );
}
