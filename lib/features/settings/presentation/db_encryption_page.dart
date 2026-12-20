import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/db_encryption_service.dart';

/// S-02 本地加密：SQLCipher + 系统安全存储托管密钥（AI 不可触达）；切换在重启后生效。
class DbEncryptionPage extends StatefulWidget {
  const DbEncryptionPage({super.key});

  @override
  State<DbEncryptionPage> createState() => _DbEncryptionPageState();
}

class _DbEncryptionPageState extends State<DbEncryptionPage> {
  AppServices? _s;
  String _state = DbEncryptionService.statePlain;
  String _pending = '';
  String? _cipherVersion;
  bool _busy = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _load(s);
    }
  }

  Future<void> _load(AppServices s) async {
    final state = await s.dbEncryption.state();
    final pending = await s.dbEncryption.pendingLabel();
    final ver = await s.db.cipherVersion();
    if (!mounted) return;
    setState(() {
      _state = state;
      _pending = pending;
      _cipherVersion = ver;
      _loaded = true;
    });
  }

  Future<void> _enable() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('启用本地加密？')),
        content: const Text('将生成随机 256-bit 密钥并保存到系统安全存储（Android Keystore / Keychain），同时导出加密副本。\n\n需要完全退出并重启 App 后生效。密钥丢失（卸载/清除应用数据）将无法恢复数据；请先在“数据与备份”导出备份。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('生成加密副本'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final msg = await s.dbEncryption.prepareEnable(s.db);
      await _load(s);
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('启用失败：')}$e')));
      }
    }
  }

  Future<void> _disable() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('关闭本地加密？')),
        content: const Text('将导出未加密副本，重启 App 时替换主库并删除密钥。关闭后数据库以明文存储，设备上其他获得文件访问权限的程序可读取。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('保留加密'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('生成未加密副本')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final msg = await s.dbEncryption.prepareDisable(s.db);
      await _load(s);
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('操作失败：')}$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final pending = _state == DbEncryptionService.stateEnabling || _state == DbEncryptionService.stateDisabling;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('本地加密'), subtitle: 'SQLCipher · 密钥由系统安全存储托管', showBack: true),
            Expanded(
              child: !_loaded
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
                                  Expanded(child: Text(AppStrings.of(context).tr('数据库加密状态'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                                  _stateBadge(),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text('${AppStrings.of(context).tr('SQLCipher 引擎：')}${_cipherVersion ?? AppStrings.of(context).tr('不可用')}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              const SizedBox(height: 4),
                              Text(
                                switch (_state) {
                                  DbEncryptionService.stateEncrypted => '当前数据库以 SQLCipher 加密存储；密钥由系统安全存储（Keystore/Keychain）托管，AI 工具与云端 AI 均无法读取。',
                                  DbEncryptionService.stateEnabling => '已生成加密副本。请完全退出并重新打开 App，启动时会替换主库并启用加密。',
                                  DbEncryptionService.stateDisabling => '已生成未加密副本。请完全退出并重新打开 App，启动时会替换主库并删除密钥。',
                                  DbEncryptionService.stateDisabled => '已手动关闭本地加密，当前数据库为明文存储；可随时重新启用（新安装与升级默认开启加密）。',
                                  _ => '当前数据库为明文存储（首次启动将自动启用加密）。启用后数据库文件（含 -wal/-shm）整体加密。',
                                },
                                style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint),
                              ),
                              if (pending) ...[
                                const SizedBox(height: 8),
                                Text(_pending, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.warning)),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(AppStrings.of(context).tr('说明'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 6),
                              Text('· 切换需重启 App 生效（运行中不替换已打开的文件）；重启前原库仍可用。\n· 启用前建议先导出备份；卸载 App 或清除应用数据会丢失密钥，加密库将无法打开。\n· 密钥仅存于本机系统安全存储，不上传、不写入日志；AI 工具白名单中没有读取密钥/授权类工具。\n· 加密库中的检索与向量仍使用 Drift 正常查询路径。', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (pending)
                          PaperCard(
                            color: t.colors.accentSoft,
                            child: Text('有待生效的切换：$_pending。请从最近任务中划掉本 App 后重新打开（不要仅返回桌面）。', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
                          )
                        else if (_state == DbEncryptionService.statePlain || _state == DbEncryptionService.stateDisabled)
                          FilledButton(onPressed: _busy ? null : _enable, child: Text(_busy ? AppStrings.of(context).tr('处理中…') : AppStrings.of(context).tr('启用本地加密')))
                        else
                          OutlinedButton(
                            onPressed: _busy ? null : _disable,
                            style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                            child: Text(_busy ? AppStrings.of(context).tr('处理中…') : AppStrings.of(context).tr('关闭本地加密')),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stateBadge() {
    switch (_state) {
      case DbEncryptionService.stateEncrypted:
        return PaperBadge(label: AppStrings.of(context).tr('已加密'), kind: BadgeKind.ok);
      case DbEncryptionService.stateEnabling:
      case DbEncryptionService.stateDisabling:
        return PaperBadge(label: AppStrings.of(context).tr('待重启生效'), kind: BadgeKind.warn);
      case DbEncryptionService.stateDisabled:
        return PaperBadge(label: AppStrings.of(context).tr('明文（已关闭）'), kind: BadgeKind.neutral);
      default:
        return PaperBadge(label: AppStrings.of(context).tr('明文'), kind: BadgeKind.neutral);
    }
  }
}
