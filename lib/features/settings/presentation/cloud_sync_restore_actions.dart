part of 'cloud_sync_page.dart';

// 文案通过 cloud_sync_page.dart 中导入的 AppStrings 使用。

/// 上传与恢复动作（从云同步页拆出）。
extension CloudSyncRestoreActions on _CloudSyncPageState {
  Future<void> uploadImpl() async {
    final s = _s!;
    applyState(() => _busy = true);
    try {
      final n = await s.cloudSync.upload();
      final last = await s.cloudSync.store.lastUploadAt();
      final ms = int.tryParse(last ?? '');
      if (!mounted) return;
      applyState(() {
        _busy = false;
        _lastUploadText = ms != null ? localDate(DateTime.fromMillisecondsSinceEpoch(ms)) : localDate(s.clock.now());
      });
      _snack('${AppStrings.of(context).tr('已加密上传（')}${(n / 1024).toStringAsFixed(1)} ${AppStrings.of(context).tr('KB，同步密钥 v3）')}');
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('${AppStrings.of(context).tr('上传失败：')}$e');
    }
  }

  Future<void> cloudRestoreImpl({required bool merge}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(merge ? AppStrings.of(context).tr('合并恢复云端备份？') : AppStrings.of(context).tr('覆盖恢复云端备份？')),
        content: Text(merge
            ? AppStrings.of(context).tr('将下载云端加密备份并用本机同步密钥解密，按自然键合并到当前数据（不删除现有数据）。')
            : AppStrings.of(context).tr('将下载云端加密备份并用本机同步密钥解密，替换当前全部数据（同一事务，失败回滚）。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: merge ? null : PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(merge ? AppStrings.of(context).tr('确认合并') : AppStrings.of(context).tr('确认覆盖')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _performRestore(merge: merge);
  }

  Future<void> legacyRestoreImpl() async {
    final pwd = TextEditingController();
    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('旧版口令恢复（兼容）')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppStrings.of(context).tr('仅用于恢复旧版本用口令加密（PBKDF2 / Argon2id）的远端备份；新的随机密钥备份请直接使用「合并恢复 / 覆盖恢复」。')),
              const SizedBox(height: 10),
              TextField(controller: pwd, obscureText: true, decoration: InputDecoration(labelText: AppStrings.of(context).tr('旧版同步口令'))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('取消'))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'merge'), child: Text(AppStrings.of(context).tr('合并恢复'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, 'overwrite'),
            child: Text(AppStrings.of(context).tr('覆盖恢复')),
          ),
        ],
      ),
    );
    if (mode == null) return;
    if (pwd.text.isEmpty) {
      _snack(AppStrings.of(context).tr('请输入旧版同步口令'));
      return;
    }
    await _performRestore(merge: mode == 'merge', legacyPassphrase: pwd.text);
  }

  Future<void> performRestoreImpl({required bool merge, String? legacyPassphrase}) async {
    final s = _s!;
    applyState(() => _busy = true);
    try {
      final report = await s.cloudSync.restoreFromCloud(merge: merge, legacyPassphrase: legacyPassphrase);
      s.notifyChanged();
      if (!mounted) return;
      applyState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(legacyPassphrase == null ? AppStrings.of(context).tr('云端恢复完成') : AppStrings.of(context).tr('旧版口令恢复完成')),
          content: SingleChildScrollView(child: SelectableText(report, style: const TextStyle(fontSize: 12))),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('好的')))],
        ),
      );
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('${AppStrings.of(context).tr('恢复失败：')}$e');
    }
  }
}
