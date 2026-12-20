part of 'cloud_sync_page.dart';

// 文案通过 cloud_sync_page.dart 中导入的 AppStrings 使用。

/// 同步冲突详情对话框（从 795 行页面拆出，使用页面同一 library 的模型/主题）。
Future<void> showSyncConflictDialog(BuildContext context, List<SyncConflict> conflicts) async {
  final list = conflicts;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${AppStrings.of(context).tr('同步冲突详情（')}${list.length}）'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: list.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final c = list[i];
            final fields = c.fields.isEmpty ? AppStrings.of(context).tr('删除/编辑冲突') : c.fields.join(', ');
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${c.table} · #${c.localKey ?? c.gid ?? '-'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('${AppStrings.of(context).tr('冲突字段：')}$fields', style: const TextStyle(fontSize: 12)),
                  Text('${AppStrings.of(context).tr('保留：')}${c.winner == 'local' ? AppStrings.of(context).tr('本机版本') : AppStrings.of(context).tr('远端版本')} · ${AppStrings.of(context).tr('本地 rev')} ${c.localRev} / ${AppStrings.of(context).tr('远端 rev')} ${c.remoteRev}', style: const TextStyle(fontSize: 11)),
                ],
              ),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('关闭')))],
    ),
  );
}
