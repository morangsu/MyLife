part of 'backup_page.dart';

/// 备份页：主体 UI 区块（从页面拆出）。
extension _BackupPageBody on _BackupPageState {
  Widget buildImpl(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('数据与备份'), subtitle: AppStrings.of(context).tr('本地加密备份 · 可恢复'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.of(context).tr('导出备份'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 4),
                        Text(AppStrings.of(context).tr('默认加密为 .backup（AES-256-GCM + Argon2id t=3/m=64MiB/p=4，至少 12 位口令，兼容旧 PBKDF2 备份解密）；明文 zip 需明确勾选。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _busy ? null : _export,
                          child: Text(_busy ? AppStrings.of(context).tr('处理中…') : AppStrings.of(context).tr('导出备份')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.of(context).tr('恢复备份'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 4),
                        Text(AppStrings.of(context).tr('读取 schema_version（当前 v2，兼容 v1）→ 两阶段 ID 重映射（关联列先置 NULL 插入 → 建映射 → 第二遍回填）→ 同一事务；另有「合并」不覆盖现有数据。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        FutureBuilder<List<File>>(
                          future: _files,
                          builder: (context, snap) {
                            if (!snap.hasData) {
                              return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                            }
                            final files = snap.data!;
                            if (files.isEmpty) {
                              return Text(AppStrings.of(context).tr('暂无备份文件'), style: TextStyle(fontSize: 12, color: t.colors.hint));
                            }
                            return Column(
                              children: [
                                for (final f in files)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: [
                                        Icon(Icons.archive_outlined, size: 16, color: t.colors.text3),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(f.uri.pathSegments.last, style: TextStyle(fontSize: 12, color: t.colors.text2), overflow: TextOverflow.ellipsis),
                                        ),
                                        TextButton(
                                          onPressed: _busy ? null : () => _restore(f, merge: true),
                                          child: Text(AppStrings.of(context).tr('合并'), style: const TextStyle(fontSize: 12)),
                                        ),
                                        TextButton(
                                          onPressed: _busy ? null : () => _restore(f),
                                          child: Text(AppStrings.of(context).tr('恢复'), style: const TextStyle(fontSize: 12)),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
