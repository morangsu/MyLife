part of 'cloud_sync_page.dart';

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
      _snack('已加密上传（${(n / 1024).toStringAsFixed(1)} KB，同步密钥 v3）');
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('上传失败：$e');
    }
  }

  Future<void> cloudRestoreImpl({required bool merge}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(merge ? '合并恢复云端备份？' : '覆盖恢复云端备份？'),
        content: Text(merge
            ? '将下载云端加密备份并用本机同步密钥解密，按自然键合并到当前数据（不删除现有数据）。'
            : '将下载云端加密备份并用本机同步密钥解密，替换当前全部数据（同一事务，失败回滚）。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: merge ? null : PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(merge ? '确认合并' : '确认覆盖'),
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
        title: const Text('旧版口令恢复（兼容）'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('仅用于恢复旧版本用口令加密（PBKDF2 / Argon2id）的远端备份；新的随机密钥备份请直接使用「合并恢复 / 覆盖恢复」。'),
              const SizedBox(height: 10),
              TextField(controller: pwd, obscureText: true, decoration: const InputDecoration(labelText: '旧版同步口令')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'merge'), child: const Text('合并恢复')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, 'overwrite'),
            child: const Text('覆盖恢复'),
          ),
        ],
      ),
    );
    if (mode == null) return;
    if (pwd.text.isEmpty) {
      _snack('请输入旧版同步口令');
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
          title: Text(legacyPassphrase == null ? '云端恢复完成' : '旧版口令恢复完成'),
          content: SingleChildScrollView(child: SelectableText(report, style: const TextStyle(fontSize: 12))),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('好的'))],
        ),
      );
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('恢复失败：$e');
    }
  }
}
