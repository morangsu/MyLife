part of 'cloud_sync_page.dart';

/// 同步密钥二维码/导入/重置操作（从云同步页拆出）。
extension CloudSyncKeyActions on _CloudSyncPageState {
  Future<void> showQrImpl() async {
    final key = _syncKeyText;
    if (key == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final t = PaperTheme.of(ctx);
        return Dialog(
          backgroundColor: t.colors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('同步密钥二维码', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.colors.text)),
                  const SizedBox(height: 12),
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(
                      data: key,
                      version: QrVersions.auto,
                      size: 230,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SelectableText(key, style: TextStyle(fontSize: 10, height: 1.5, color: t.colors.text2)),
                  const SizedBox(height: 8),
                  Text('二维码等同于密钥：只让信任的设备扫描；扫完请关闭本页面。', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: t.colors.hint)),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () async {
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _copySecret(key, '已复制同步密钥；60 秒后自动清除剪贴板');
                        },
                        child: const Text('复制密钥'),
                      ),
                      FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> confirmImportKeyImpl(String text) async {
    final canonical = SyncKeyCodec.tryDecode(text);
    if (canonical == null) {
      _snack('同步密钥格式不正确（应为 mylife-sync-key:v1:…）');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入同步密钥？'),
        content: const Text('将替换本机当前同步密钥（仅本机生效）。旧密钥加密的云端备份不能直接用新密钥恢复，需要时请先备份旧密钥。继续导入？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('导入')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final saved = await _s!.cloudSync.importSyncKey(canonical);
      if (!mounted) return;
      applyState(() => _syncKeyText = saved);
      _snack('已导入同步密钥');
    } catch (e) {
      _snack('导入失败：$e');
    }
  }

  Future<void> scanImportImpl() async {
    final result = await context.push<String>('/settings/cloud-sync/scan');
    if (!mounted || result == null) return;
    await _confirmImportKey(result);
  }

  Future<void> pasteImportImpl() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('粘贴同步密钥'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'mylife-sync-key:v1:…', labelText: '同步密钥文本（可含空格/换行）'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('下一步')),
        ],
      ),
    );
    if (!mounted || text == null || text.trim().isEmpty) return;
    await _confirmImportKey(text);
  }

  Future<void> regenerateKeyImpl() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重新生成同步密钥？'),
        content: const Text('将用新的 256-bit 随机密钥替换本机密钥。旧密钥加密的云备份（含 GitHub/Gitee 历史提交）仍只能由旧密钥解密；如旧密钥已分享或泄露，请更换远端路径/仓库并重新上传。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('重新生成')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final next = await _s!.cloudSync.rotateSyncKey();
      if (!mounted) return;
      applyState(() => _syncKeyText = next);
      _snack('已生成新的同步密钥；请上传新备份并重新分享');
    } catch (e) {
      _snack('重新生成失败：$e');
    }
  }
}
