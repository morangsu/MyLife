import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// S-03 / S-04 备份导出与恢复导入。
/// M1a：zip（data.json + images/），默认明文但导出前必须明示敏感；恢复两阶段 ID 重映射，同一事务。
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  AppServices? _s;
  Future<List<File>>? _files;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _files = s.backup.listBackups();
    }
  }

  Future<void> _export() async {
    final s = _s!;
    final pwdCtrl = TextEditingController();
    var allowPlain = false;
    String? error;
    final result = await showDialog<({String? password})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(AppStrings.of(context).tr('导出备份')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.of(context).tr('此备份含敏感数据。默认设置至少 12 位密码并用 AES-256-GCM + Argon2id（t=3 · 64 MiB · p=4）加密为 .backup；只有明确勾选下方选项才会导出明文 zip。')),
                const SizedBox(height: 12),
                TextField(controller: pwdCtrl, obscureText: true, decoration: InputDecoration(labelText: AppStrings.of(context).tr('密码（至少 12 位，建议口令短语）'))),
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: allowPlain,
                  onChanged: (v) => setDialogState(() {
                    allowPlain = v == true;
                    error = null;
                  }),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(AppStrings.of(context).tr('仍要导出明文 zip（不推荐）'), style: const TextStyle(fontSize: 12)),
                ),
                if (error != null) Text(error!, style: TextStyle(fontSize: 12, color: PaperTheme.of(ctx).colors.danger)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('取消'))),
            FilledButton(
              onPressed: () {
                final pwd = pwdCtrl.text;
                if (pwd.isEmpty && !allowPlain) {
                  setDialogState(() => error = AppStrings.of(context).tr('请设置至少 12 位密码，或明确勾选导出明文 zip'));
                  return;
                }
                if (pwd.isNotEmpty && pwd.length < 12) {
                  setDialogState(() => error = AppStrings.of(context).tr('密码至少 12 位'));
                  return;
                }
                Navigator.pop(ctx, (password: pwd.isEmpty ? null : pwd));
              },
              child: Text(AppStrings.of(context).tr('确认导出')),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final password = result.password;
    setState(() => _busy = true);
    try {
      final file = await s.backup.exportBackup(password: password);
      if (mounted) {
        setState(() {
          _busy = false;
          _files = s.backup.listBackups();
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('已导出：')}${file.path}')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('导出失败：')}$e')));
      }
    }
  }

  Future<void> _restore(File file, {bool merge = false}) async {
    final s = _s!;
    final encrypted = file.path.endsWith('.backup');
    final pwdCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(merge ? AppStrings.of(context).tr('合并恢复备份？') : AppStrings.of(context).tr('恢复备份？')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(merge
                  ? '${AppStrings.of(context).tr('将把备份内容并入当前数据（按自然键跳过重复、不删除现有数据；日记同日期跳过）。')}\n\n${file.uri.pathSegments.last}'
                  : '${AppStrings.of(context).tr('将用备份内容替换当前全部数据（同一事务，失败整体回滚）。')}\n\n${file.uri.pathSegments.last}'),
              if (encrypted) ...[
                const SizedBox(height: 10),
                TextField(controller: pwdCtrl, obscureText: true, decoration: InputDecoration(labelText: AppStrings.of(context).tr('备份密码'))),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: merge ? null : PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(merge ? AppStrings.of(context).tr('确认合并') : AppStrings.of(context).tr('确认恢复')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final report = merge
          ? await s.backup.mergeBackup(file, password: encrypted ? pwdCtrl.text : null)
          : await s.backup.importBackup(file, password: encrypted ? pwdCtrl.text : null);
      s.notifyChanged();
      if (!mounted) return;
      setState(() => _busy = false);
      if (merge) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(AppStrings.of(context).tr('合并完成')),
            content: SingleChildScrollView(child: SelectableText(report, style: const TextStyle(fontSize: 12))),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('好的')))],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(report)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${merge ? AppStrings.of(context).tr('合并') : AppStrings.of(context).tr('恢复')}失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
