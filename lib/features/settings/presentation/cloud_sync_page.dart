import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/app_scope.dart';
import '../../../core/clock/clock.dart';
import '../../../core/security/url_safety.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../../sync/data/auto_sync_coordinator.dart';
import '../../sync/data/background_sync.dart';
import '../../sync/domain/sync_models.dart';
import '../data/cloud_sync_service.dart';
import '../data/sync_key_codec.dart';

/// S-05 云同步：WebDAV / GitHub / Gitee。
/// 同步加密材料改为应用生成的 256-bit 高熵随机密钥（只存系统安全存储），
/// 通过二维码/复制分享，扫码或粘贴导入；上传前用 HKDF-SHA256 + AES-256-GCM 加密为 .backup。
class CloudSyncPage extends StatefulWidget {
  const CloudSyncPage({super.key});

  @override
  State<CloudSyncPage> createState() => _CloudSyncPageState();
}

class _CloudSyncPageState extends State<CloudSyncPage> {
  AppServices? _s;
  CloudSyncConfig _cfg = const CloudSyncConfig();
  bool _loading = true;
  bool _busy = false;
  String? _syncKeyText;
  String? _lastUploadText;
  BackgroundSyncSummary _bg = const BackgroundSyncSummary();
  List<SyncConflict> _conflicts = const [];
  bool _showSyncKey = false;

  final _webdavUrl = TextEditingController();
  final _webdavPath = TextEditingController();
  final _webdavUser = TextEditingController();
  final _webdavPass = TextEditingController();
  final _ghRepo = TextEditingController();
  final _ghBranch = TextEditingController();
  final _ghPath = TextEditingController();
  final _ghToken = TextEditingController();
  final _gteeRepo = TextEditingController();
  final _gteeBranch = TextEditingController();
  final _gteePath = TextEditingController();
  final _gteeToken = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _load(s);
    }
  }

  @override
  void dispose() {
    for (final c in [_webdavUrl, _webdavPath, _webdavUser, _webdavPass, _ghRepo, _ghBranch, _ghPath, _ghToken, _gteeRepo, _gteeBranch, _gteePath, _gteeToken]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load(AppServices s) async {
    var cfg = const CloudSyncConfig();
    String? key;
    String? last;
    try {
      cfg = await s.cloudSync.config();
    } catch (_) {}
    try {
      key = await s.cloudSync.ensureSyncKey();
    } catch (_) {}
    try {
      last = await s.cloudSync.store.lastUploadAt();
    } catch (_) {}
    if (!mounted) return;
    _webdavUrl.text = cfg.webdavUrl;
    _webdavPath.text = cfg.webdavPath;
    _webdavUser.text = cfg.webdavUsername;
    _ghRepo.text = cfg.githubRepo;
    _ghBranch.text = cfg.githubBranch;
    _ghPath.text = cfg.githubPath;
    _gteeRepo.text = cfg.giteeRepo;
    _gteeBranch.text = cfg.giteeBranch;
    _gteePath.text = cfg.giteePath;
    final ms = int.tryParse(last ?? '');
    var bg = const BackgroundSyncSummary();
    try {
      bg = await BackgroundSyncDiagnostics(s.db, s.clock).load();
    } catch (_) {}
    var conflicts = const <SyncConflict>[];
    try {
      conflicts = await s.cloudSync.store.loadLastConflicts();
    } catch (_) {}
    setState(() {
      _cfg = cfg;
      _syncKeyText = key;
      _lastUploadText = ms != null ? localDate(DateTime.fromMillisecondsSinceEpoch(ms)) : null;
      _bg = bg;
      _conflicts = conflicts;
      _loading = false;
    });
  }

  CloudSyncConfig _configFromControllers() => _cfg.copyWith(
        webdavUrl: _webdavUrl.text.trim(),
        webdavPath: _webdavPath.text.trim(),
        webdavUsername: _webdavUser.text.trim(),
        githubRepo: _ghRepo.text.trim(),
        githubBranch: _ghBranch.text.trim(),
        githubPath: _ghPath.text.trim(),
        giteeRepo: _gteeRepo.text.trim(),
        giteeBranch: _gteeBranch.text.trim(),
        giteePath: _gteePath.text.trim(),
      );

  void _snack(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _toggle(bool v) async {
    final s = _s!;
    try {
      final cfg = _configFromControllers().copyWith(enabled: v);
      await s.cloudSync.saveConfig(cfg);
      if (!mounted) return;
      setState(() => _cfg = cfg);
    } catch (e) {
      _snack('保存失败：$e');
    }
  }

  Future<void> _save() async {
    final s = _s!;
    if (_cfg.provider == 'webdav' && _webdavUrl.text.trim().isNotEmpty && !isTlsOrLoopbackUrl(_webdavUrl.text)) {
      _snack('WebDAV 地址必须使用 HTTPS（仅 localhost / 127.0.0.1 允许 HTTP）');
      return;
    }
    setState(() => _busy = true);
    try {
      final cfg = _configFromControllers();
      await s.cloudSync.saveConfig(cfg);
      await s.cloudSync.saveSecrets(
        webdavPassword: _webdavPass.text,
        githubToken: _ghToken.text,
        giteeToken: _gteeToken.text,
      );
      _webdavPass.clear();
      _ghToken.clear();
      _gteeToken.clear();
      if (!mounted) return;
      setState(() {
        _cfg = cfg;
        _busy = false;
      });
      _snack('云同步配置已保存（密钥/Token 仅存系统安全存储）');
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('保存失败：$e');
    }
  }

  Future<void> _copySecret(String key, String message) async {
    await Clipboard.setData(ClipboardData(text: key));
    _snack(message);
    Future<void>.delayed(const Duration(seconds: 60), () async {
      try {
        final cur = await Clipboard.getData(Clipboard.kTextPlain);
        if (cur?.text == key) await Clipboard.setData(const ClipboardData(text: ''));
      } catch (_) {}
    });
  }

  Future<void> _copyKey() async {
    final key = _syncKeyText;
    if (key == null) return;
    await _copySecret(key, '已复制同步密钥；60 秒后自动清除剪贴板');
  }

  Future<void> _clearConfig() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除云同步配置与凭据？'),
        content: const Text('将关闭云同步并清除本机保存的 WebDAV 密码、GitHub/Gitee 令牌和旧版口令；同步密钥与远端已有加密文件不会删除。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await s.cloudSync.store.clearConfigAndSecrets();
      if (!mounted) return;
      setState(() {
        _cfg = const CloudSyncConfig();
        _webdavUrl.clear();
        _webdavPath.clear();
        _webdavUser.clear();
        _webdavPass.clear();
        _ghRepo.clear();
        _ghBranch.clear();
        _ghPath.clear();
        _ghToken.clear();
        _gteeRepo.clear();
        _gteeBranch.clear();
        _gteePath.clear();
        _gteeToken.clear();
        _lastUploadText = null;
        _busy = false;
      });
      _snack('已清除云同步配置与凭据（同步密钥保留）');
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('清除失败：$e');
    }
  }

  Future<void> _showConflicts() async {
    final s = _s!;
    try {
      final list = await s.cloudSync.store.loadLastConflicts();
      if (mounted) setState(() => _conflicts = list);
    } catch (_) {}
    if (!mounted) return;
    if (_conflicts.isEmpty) {
      _snack('当前没有同步冲突记录');
      return;
    }
    final list = _conflicts;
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

  String _timeText(int? ms) {
    if (ms == null) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${localDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _showQr() async {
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

  Future<void> _confirmImportKey(String text) async {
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
      setState(() => _syncKeyText = saved);
      _snack('已导入同步密钥');
    } catch (e) {
      _snack('导入失败：$e');
    }
  }

  Future<void> _scanImport() async {
    final result = await context.push<String>('/settings/cloud-sync/scan');
    if (!mounted || result == null) return;
    await _confirmImportKey(result);
  }

  Future<void> _pasteImport() async {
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

  Future<void> _regenerateKey() async {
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
      setState(() => _syncKeyText = next);
      _snack('已生成新的同步密钥；请上传新备份并重新分享');
    } catch (e) {
      _snack('重新生成失败：$e');
    }
  }

  Future<void> _upload() async {
    final s = _s!;
    setState(() => _busy = true);
    try {
      final n = await s.cloudSync.upload();
      final last = await s.cloudSync.store.lastUploadAt();
      final ms = int.tryParse(last ?? '');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lastUploadText = ms != null ? localDate(DateTime.fromMillisecondsSinceEpoch(ms)) : localDate(s.clock.now());
      });
      _snack('已加密上传（${(n / 1024).toStringAsFixed(1)} KB，同步密钥 v3）');
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('上传失败：$e');
    }
  }

  Future<void> _cloudRestore({required bool merge}) async {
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

  Future<void> _legacyRestore() async {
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

  Future<void> _performRestore({required bool merge, String? legacyPassphrase}) async {
    final s = _s!;
    setState(() => _busy = true);
    try {
      final report = await s.cloudSync.restoreFromCloud(merge: merge, legacyPassphrase: legacyPassphrase);
      s.notifyChanged();
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(legacyPassphrase == null ? '云端恢复完成' : '旧版口令恢复完成'),
          content: SingleChildScrollView(child: SelectableText(report, style: const TextStyle(fontSize: 12))),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('好的'))],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('恢复失败：$e');
    }
  }

  Widget _field(TextEditingController c, String label, {bool obscure = false, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(controller: c, obscureText: obscure, decoration: InputDecoration(labelText: label, hintText: hint)),
      );

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final keyText = _syncKeyText;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            const PageHeader(title: '云同步', subtitle: 'WebDAV / GitHub / Gitee · 随机密钥 + AES-256-GCM 端侧加密', showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      children: [
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text('云同步开关', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                                  PaperBadge(label: _cfg.enabled ? '已开启' : '未开启', kind: _cfg.enabled ? BadgeKind.ok : BadgeKind.neutral),
                                  const SizedBox(width: 6),
                                  Switch(value: _cfg.enabled, onChanged: _busy ? null : _toggle),
                                ],
                              ),
                              Text('开启后才能上传/恢复。远端只保存加密后的 .backup 容器；同步密钥、密码、Token 仅存本机系统安全存储，不写入普通配置、日志或导出。', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.key_outlined, size: 17, color: t.colors.accentStrong),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text('同步密钥（应用生成 · 256-bit）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.colors.accentStrong))),
                                  const PaperBadge(label: '高熵随机', kind: BadgeKind.accent),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (keyText != null)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                                  decoration: BoxDecoration(color: t.colors.surface, borderRadius: BorderRadius.circular(10)),
                                  child: SelectableText(
                                    _showSyncKey ? SyncKeyCodec.display(keyText) : '••••••••••••••••••••••••••••••',
                                    style: TextStyle(fontSize: 11, height: 1.7, fontFamily: 'monospace', color: _showSyncKey ? t.colors.text : t.colors.hint),
                                  ),
                                )
                              else
                                Text('同步密钥尚未生成', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: keyText == null ? null : () => setState(() => _showSyncKey = !_showSyncKey),
                                    icon: Icon(_showSyncKey ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16),
                                    label: Text(_showSyncKey ? '隐藏密钥' : '显示密钥'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: _busy || keyText == null ? null : _showQr,
                                    icon: const Icon(Icons.qr_code_2, size: 16),
                                    label: const Text('显示二维码'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy || keyText == null ? null : _copyKey,
                                    icon: const Icon(Icons.copy, size: 16),
                                    label: const Text('复制密钥'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _scanImport,
                                    icon: const Icon(Icons.qr_code_scanner, size: 16),
                                    label: const Text('扫码导入'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _pasteImport,
                                    icon: const Icon(Icons.content_paste, size: 16),
                                    label: const Text('粘贴导入'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _regenerateKey,
                                    icon: const Icon(Icons.autorenew, size: 16),
                                    label: const Text('重新生成'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text('新设备扫码或粘贴同一密钥即可恢复云备份；密钥不随备份/配置导出，丢失后无法解密云备份。重新生成不会让远端旧版本（含 GitHub/Gitee 历史提交）失效。', style: TextStyle(fontSize: 11, height: 1.6, color: t.colors.hint)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('同步服务与配置', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  PaperPill(label: 'WebDAV', selected: _cfg.provider == 'webdav', onTap: () => setState(() => _cfg = _cfg.copyWith(provider: 'webdav'))),
                                  PaperPill(label: 'GitHub', selected: _cfg.provider == 'github', onTap: () => setState(() => _cfg = _cfg.copyWith(provider: 'github'))),
                                  PaperPill(label: 'Gitee', selected: _cfg.provider == 'gitee', onTap: () => setState(() => _cfg = _cfg.copyWith(provider: 'gitee'))),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (_cfg.provider == 'webdav') ...[
                                _field(_webdavUrl, 'WebDAV 地址', hint: 'https://dav.example.com/remote.php/dav/files/me'),
                                _field(_webdavPath, '远端路径', hint: 'mylife/latest.backup'),
                                _field(_webdavUser, '用户名'),
                                _field(_webdavPass, '密码（已保存则留空保持）', obscure: true),
                              ] else if (_cfg.provider == 'github') ...[
                                _field(_ghRepo, '仓库（owner/repo）'),
                                _field(_ghBranch, '分支', hint: 'main'),
                                _field(_ghPath, '文件路径', hint: 'mylife/latest.backup'),
                                _field(_ghToken, 'Personal Access Token（已保存则留空保持）', obscure: true),
                              ] else ...[
                                _field(_gteeRepo, '仓库（owner/repo）'),
                                _field(_gteeBranch, '分支', hint: 'master'),
                                _field(_gteePath, '文件路径', hint: 'mylife/latest.backup'),
                                _field(_gteeToken, '私人令牌（已保存则留空保持）', obscure: true),
                              ],
                              Text('加密：同步密钥 256-bit → HKDF-SHA256（随机盐）→ AES-256-GCM（随机 nonce）；密钥/Token 仅存本机安全存储。', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: _busy ? null : _save,
                                child: Text(_busy ? '处理中…' : '保存配置'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: ValueListenableBuilder<AutoSyncStatus>(
                            valueListenable: _s!.autoSync.status,
                            builder: (context, st, _) {
                              String line;
                              if (!st.autoEnabled) {
                                line = '自动同步已关闭（仍可手动上传/恢复）';
                              } else if (st.state == AutoSyncState.syncing) {
                                line = '正在同步…';
                              } else if (st.state == AutoSyncState.error) {
                                line = '同步失败：${st.error ?? '网络或配置错误'}';
                              } else if (st.dirty) {
                                line = '有本地更改，稍后自动合并同步…';
                              } else if (st.lastSyncAt != null) {
                                final d = DateTime.fromMillisecondsSinceEpoch(st.lastSyncAt!);
                                line = '上次同步：${localDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                                if (st.state == AutoSyncState.success && (st.uploadedOps > 0 || st.appliedOps > 0 || st.conflicts > 0)) {
                                  line += '（上传 ${st.uploadedOps} 条${st.appliedOps > 0 ? '，合并 ${st.appliedOps} 条' : ''}${st.conflicts > 0 ? '，冲突 ${st.conflicts} 处' : ''}）';
                                }
                              } else {
                                line = '尚未自动同步';
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text('自动同步（增量）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                            const SizedBox(height: 3),
                                            Text('启动后自动同步一次；更改合并 10 秒窗口（最长 60 秒）再上传；手动上传/恢复仍可用。', style: TextStyle(fontSize: 11.5, height: 1.5, color: t.colors.hint)),
                                          ],
                                        ),
                                      ),
                                      Switch(value: st.autoEnabled, onChanged: (v) => _s!.autoSync.setAutoEnabled(v)),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(line, style: TextStyle(fontSize: 12, color: st.state == AutoSyncState.error ? t.colors.danger : t.colors.hint)),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      OutlinedButton(
                                        onPressed: (_busy || st.state == AutoSyncState.syncing) ? null : () => _s!.autoSync.syncNow(),
                                        child: const Text('立即同步增量'),
                                      ),
                                      if (st.state == AutoSyncState.error)
                                        TextButton(onPressed: () => _s!.autoSync.syncNow(), child: const Text('重试')),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('后台周期同步（WorkManager）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 6),
                              Text('每 15 分钟尝试一次（系统可能延迟或清理任务）；回到前台会幂等补回周期任务。后台结果记录在本机数据库，不保存密钥或令牌。', style: TextStyle(fontSize: 11.5, height: 1.5, color: t.colors.hint)),
                              const SizedBox(height: 6),
                              Text(_bg.lastAttemptAt == null ? '尚无后台同步记录' : '最近后台尝试：${_timeText(_bg.lastAttemptAt)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              if (_bg.lastSuccessAt != null)
                                Text('最近后台成功：${_timeText(_bg.lastSuccessAt)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              if (_bg.lastError != null)
                                Text('最近后台错误：${_bg.lastError}', style: TextStyle(fontSize: 12, color: t.colors.danger)),
                            ],
                          ),
                        ),
                        if (_conflicts.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('最近同步冲突（${_conflicts.length}）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const SizedBox(height: 6),
                                Text('最近一次增量同步中双方同时修改的字段已按设备版本决胜；可查看详细记录，下一次无冲突同步后会清空。', style: TextStyle(fontSize: 11.5, height: 1.5, color: t.colors.hint)),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(onPressed: _showConflicts, child: const Text('查看冲突详情')),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('上传与恢复', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 6),
                              Text(_lastUploadText == null ? '尚未上传过' : '上次上传：$_lastUploadText', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton(onPressed: _busy ? null : _upload, child: const Text('上传加密备份')),
                                  OutlinedButton(onPressed: _busy ? null : () => _cloudRestore(merge: true), child: const Text('合并恢复')),
                                  OutlinedButton(onPressed: _busy ? null : () => _cloudRestore(merge: false), child: const Text('覆盖恢复')),
                                ],
                              ),
                              const SizedBox(height: 2),
                              TextButton(
                                onPressed: _busy ? null : _legacyRestore,
                                child: const Text('旧版口令恢复（兼容）', style: TextStyle(fontSize: 12)),
                              ),
                              TextButton(
                                onPressed: _busy ? null : _clearConfig,
                                style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                child: const Text('清除同步配置与凭据', style: TextStyle(fontSize: 12)),
                              ),
                              Text('合并恢复按自然键去重，不删除本机现有数据；覆盖恢复为整库替换（失败回滚）。', style: TextStyle(fontSize: 11, color: t.colors.hint)),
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
