import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/security/url_safety.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../../sync/data/auto_sync_coordinator.dart';
import '../../sync/data/background_sync.dart';
import '../../sync/domain/sync_models.dart';
import '../data/cloud_sync_service.dart';
import '../data/sync_key_codec.dart';

part 'sync_conflict_dialog.dart';
part 'cloud_sync_key_actions.dart';
part 'cloud_sync_restore_actions.dart';
part 'cloud_sync_page_actions.dart';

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

  Future<void> _load(AppServices s) => CloudSyncPageActions(this).loadImpl(s);
  void _snack(String msg) => CloudSyncPageActions(this).snackImpl(msg);
  Future<void> _toggle(bool v) => CloudSyncPageActions(this).toggleImpl(v);
  Future<void> _save() => CloudSyncPageActions(this).saveImpl();
  Future<void> _copySecret(String key, String message) => CloudSyncPageActions(this).copySecretImpl(key, message);
  Future<void> _copyKey() => CloudSyncPageActions(this).copyKeyImpl();
  Future<void> _clearConfig() => CloudSyncPageActions(this).clearConfigImpl();
  Future<void> _showConflicts() => CloudSyncPageActions(this).showConflictsImpl();
  String _timeText(int? ms) => CloudSyncPageActions(this).timeTextImpl(ms);

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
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
            PageHeader(title: AppStrings.of(context).tr('云同步'), subtitle: AppStrings.of(context).tr('WebDAV / GitHub / Gitee · 随机密钥 + AES-256-GCM 端侧加密'), showBack: true),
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
                                  Expanded(child: Text(AppStrings.of(context).tr('云同步开关'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                                  PaperBadge(label: _cfg.enabled ? AppStrings.of(context).tr('已开启') : AppStrings.of(context).tr('未开启'), kind: _cfg.enabled ? BadgeKind.ok : BadgeKind.neutral),
                                  const SizedBox(width: 6),
                                  Switch(value: _cfg.enabled, onChanged: _busy ? null : _toggle),
                                ],
                              ),
                              Text(AppStrings.of(context).tr('开启后才能上传/恢复。远端只保存加密后的 .backup 容器；同步密钥、密码、Token 仅存本机系统安全存储，不写入普通配置、日志或导出。'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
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
                                  Expanded(child: Text(AppStrings.of(context).tr('同步密钥（应用生成 · 256-bit）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.colors.accentStrong))),
                                  PaperBadge(label: AppStrings.of(context).tr('高熵随机'), kind: BadgeKind.accent),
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
                                Text(AppStrings.of(context).tr('同步密钥尚未生成'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: keyText == null ? null : () => setState(() => _showSyncKey = !_showSyncKey),
                                    icon: Icon(_showSyncKey ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16),
                                    label: Text(_showSyncKey ? AppStrings.of(context).tr('隐藏密钥') : AppStrings.of(context).tr('显示密钥')),
                                  ),
                                  FilledButton.icon(
                                    onPressed: _busy || keyText == null ? null : _showQr,
                                    icon: const Icon(Icons.qr_code_2, size: 16),
                                    label: Text(AppStrings.of(context).tr('显示二维码')),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy || keyText == null ? null : _copyKey,
                                    icon: const Icon(Icons.copy, size: 16),
                                    label: Text(AppStrings.of(context).tr('复制密钥')),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _scanImport,
                                    icon: const Icon(Icons.qr_code_scanner, size: 16),
                                    label: Text(AppStrings.of(context).tr('扫码导入')),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _pasteImport,
                                    icon: const Icon(Icons.content_paste, size: 16),
                                    label: Text(AppStrings.of(context).tr('粘贴导入')),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _regenerateKey,
                                    icon: const Icon(Icons.autorenew, size: 16),
                                    label: Text(AppStrings.of(context).tr('重新生成')),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(AppStrings.of(context).tr('新设备扫码或粘贴同一密钥即可恢复云备份；密钥不随备份/配置导出，丢失后无法解密云备份。重新生成不会让远端旧版本（含 GitHub/Gitee 历史提交）失效。'), style: TextStyle(fontSize: 11, height: 1.6, color: t.colors.hint)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(AppStrings.of(context).tr('同步服务与配置'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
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
                                _field(_webdavUrl, AppStrings.of(context).tr('WebDAV 地址'), hint: 'https://dav.example.com/remote.php/dav/files/me'),
                                _field(_webdavPath, AppStrings.of(context).tr('远端路径'), hint: 'mylife/latest.backup'),
                                _field(_webdavUser, AppStrings.of(context).tr('用户名')),
                                _field(_webdavPass, AppStrings.of(context).tr('密码（已保存则留空保持）'), obscure: true),
                              ] else if (_cfg.provider == 'github') ...[
                                _field(_ghRepo, AppStrings.of(context).tr('仓库（owner/repo）')),
                                _field(_ghBranch, AppStrings.of(context).tr('分支'), hint: 'main'),
                                _field(_ghPath, AppStrings.of(context).tr('文件路径'), hint: 'mylife/latest.backup'),
                                _field(_ghToken, AppStrings.of(context).tr('Personal Access Token（已保存则留空保持）'), obscure: true),
                              ] else ...[
                                _field(_gteeRepo, AppStrings.of(context).tr('仓库（owner/repo）')),
                                _field(_gteeBranch, AppStrings.of(context).tr('分支'), hint: 'master'),
                                _field(_gteePath, AppStrings.of(context).tr('文件路径'), hint: 'mylife/latest.backup'),
                                _field(_gteeToken, AppStrings.of(context).tr('私人令牌（已保存则留空保持）'), obscure: true),
                              ],
                              Text(AppStrings.of(context).tr('加密：同步密钥 256-bit → HKDF-SHA256（随机盐）→ AES-256-GCM（随机 nonce）；密钥/Token 仅存本机安全存储。'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: _busy ? null : _save,
                                child: Text(_busy ? AppStrings.of(context).tr('处理中…') : AppStrings.of(context).tr('保存配置')),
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
                                line = AppStrings.of(context).tr('自动同步已关闭（仍可手动上传/恢复）');
                              } else if (st.state == AutoSyncState.syncing) {
                                line = AppStrings.of(context).tr('正在同步…');
                              } else if (st.state == AutoSyncState.error) {
                                line = '${AppStrings.of(context).tr('同步失败：')}${st.error ?? AppStrings.of(context).tr('网络或配置错误')}';
                              } else if (st.dirty) {
                                line = AppStrings.of(context).tr('有本地更改，稍后自动合并同步…');
                              } else if (st.lastSyncAt != null) {
                                final d = DateTime.fromMillisecondsSinceEpoch(st.lastSyncAt!);
                                line = '${AppStrings.of(context).tr('上次同步：')}${localDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                                if (st.state == AutoSyncState.success && (st.uploadedOps > 0 || st.appliedOps > 0 || st.conflicts > 0)) {
                                  line += '（${AppStrings.of(context).tr('上传')} ${st.uploadedOps} ${AppStrings.of(context).tr('条')}${st.appliedOps > 0 ? '，${AppStrings.of(context).tr('合并')} ${st.appliedOps} ${AppStrings.of(context).tr('条')}' : ''}${st.conflicts > 0 ? '，${AppStrings.of(context).tr('冲突')} ${st.conflicts} ${AppStrings.of(context).tr('处')}' : ''}）';
                                }
                              } else {
                                line = AppStrings.of(context).tr('尚未自动同步');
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
                                            Text(AppStrings.of(context).tr('自动同步（增量）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                            const SizedBox(height: 3),
                                            Text(AppStrings.of(context).tr('启动后自动同步一次；更改合并 10 秒窗口（最长 60 秒）再上传；手动上传/恢复仍可用。'), style: TextStyle(fontSize: 11.5, height: 1.5, color: t.colors.hint)),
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
                                        child: Text(AppStrings.of(context).tr('立即同步增量')),
                                      ),
                                      if (st.state == AutoSyncState.error)
                                        TextButton(onPressed: () => _s!.autoSync.syncNow(), child: Text(AppStrings.of(context).tr('重试'))),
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
                              Text(AppStrings.of(context).tr('后台周期同步（WorkManager）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 6),
                              Text(AppStrings.of(context).tr('每 15 分钟尝试一次（系统可能延迟或清理任务）；回到前台会幂等补回周期任务。后台结果记录在本机数据库，不保存密钥或令牌。'), style: TextStyle(fontSize: 11.5, height: 1.5, color: t.colors.hint)),
                              const SizedBox(height: 6),
                              Text(_bg.lastAttemptAt == null ? AppStrings.of(context).tr('尚无后台同步记录') : '${AppStrings.of(context).tr('最近后台尝试：')}${_timeText(_bg.lastAttemptAt)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              if (_bg.lastSuccessAt != null)
                                Text('${AppStrings.of(context).tr('最近后台成功：')}${_timeText(_bg.lastSuccessAt)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              if (_bg.lastError != null)
                                Text('${AppStrings.of(context).tr('最近后台错误：')}${_bg.lastError}', style: TextStyle(fontSize: 12, color: t.colors.danger)),
                            ],
                          ),
                        ),
                        if (_conflicts.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${AppStrings.of(context).tr('最近同步冲突（')}${_conflicts.length}）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const SizedBox(height: 6),
                                Text(AppStrings.of(context).tr('最近一次增量同步中双方同时修改的字段已按设备版本决胜；可查看详细记录，下一次无冲突同步后会清空。'), style: TextStyle(fontSize: 11.5, height: 1.5, color: t.colors.hint)),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(onPressed: _showConflicts, child: Text(AppStrings.of(context).tr('查看冲突详情'))),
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
                              Text(AppStrings.of(context).tr('上传与恢复'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 6),
                              Text(_lastUploadText == null ? AppStrings.of(context).tr('尚未上传过') : '${AppStrings.of(context).tr('上次上传：')}$_lastUploadText', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton(onPressed: _busy ? null : _upload, child: Text(AppStrings.of(context).tr('上传加密备份'))),
                                  OutlinedButton(onPressed: _busy ? null : () => _cloudRestore(merge: true), child: Text(AppStrings.of(context).tr('合并恢复'))),
                                  OutlinedButton(onPressed: _busy ? null : () => _cloudRestore(merge: false), child: Text(AppStrings.of(context).tr('覆盖恢复'))),
                                ],
                              ),
                              const SizedBox(height: 2),
                              TextButton(
                                onPressed: _busy ? null : _legacyRestore,
                                child: Text(AppStrings.of(context).tr('旧版口令恢复（兼容）'), style: const TextStyle(fontSize: 12)),
                              ),
                              TextButton(
                                onPressed: _busy ? null : _clearConfig,
                                style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                child: Text(AppStrings.of(context).tr('清除同步配置与凭据'), style: const TextStyle(fontSize: 12)),
                              ),
                              Text(AppStrings.of(context).tr('合并恢复按自然键去重，不删除本机现有数据；覆盖恢复为整库替换（失败回滚）。'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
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
