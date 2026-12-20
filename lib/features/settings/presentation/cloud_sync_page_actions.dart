part of 'cloud_sync_page.dart';

/// 云同步页状态动作（加载/保存/开关/复制/清除/冲突等，从页面拆出）。
extension CloudSyncPageActions on _CloudSyncPageState {
  Future<void> loadImpl(AppServices s) async {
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
    applyState(() {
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

  void snackImpl(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> toggleImpl(bool v) async {
    final s = _s!;
    try {
      final cfg = _configFromControllers().copyWith(enabled: v);
      await s.cloudSync.saveConfig(cfg);
      if (!mounted) return;
      applyState(() => _cfg = cfg);
    } catch (e) {
      _snack('${AppStrings.of(context).tr('保存失败：')}$e');
    }
  }

  Future<void> saveImpl() async {
    final s = _s!;
    if (_cfg.provider == 'webdav' && _webdavUrl.text.trim().isNotEmpty && !isTlsOrLoopbackUrl(_webdavUrl.text)) {
      _snack(AppStrings.of(context).tr('WebDAV 地址必须使用 HTTPS（仅 localhost / 127.0.0.1 允许 HTTP）'));
      return;
    }
    applyState(() => _busy = true);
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
      applyState(() {
        _cfg = cfg;
        _busy = false;
      });
      _snack(AppStrings.of(context).tr('云同步配置已保存（密钥/Token 仅存系统安全存储）'));
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('${AppStrings.of(context).tr('保存失败：')}$e');
    }
  }

  Future<void> copySecretImpl(String key, String message) async {
    await Clipboard.setData(ClipboardData(text: key));
    _snack(message);
    Future<void>.delayed(const Duration(seconds: 60), () async {
      try {
        final cur = await Clipboard.getData(Clipboard.kTextPlain);
        if (cur?.text == key) await Clipboard.setData(const ClipboardData(text: ''));
      } catch (_) {}
    });
  }

  Future<void> copyKeyImpl() async {
    final key = _syncKeyText;
    if (key == null) return;
    await _copySecret(key, AppStrings.of(context).tr('已复制同步密钥；60 秒后自动清除剪贴板'));
  }

  Future<void> clearConfigImpl() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('清除云同步配置与凭据？')),
        content: Text(AppStrings.of(context).tr('将关闭云同步并清除本机保存的 WebDAV 密码、GitHub/Gitee 令牌和旧版口令；同步密钥与远端已有加密文件不会删除。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('确认清除')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    applyState(() => _busy = true);
    try {
      await s.cloudSync.store.clearConfigAndSecrets();
      if (!mounted) return;
      applyState(() {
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
      _snack(AppStrings.of(context).tr('已清除云同步配置与凭据（同步密钥保留）'));
    } catch (e) {
      if (mounted) applyState(() => _busy = false);
      _snack('${AppStrings.of(context).tr('清除失败：')}$e');
    }
  }

  Future<void> showConflictsImpl() async {
    final s = _s!;
    try {
      final list = await s.cloudSync.store.loadLastConflicts();
      if (mounted) applyState(() => _conflicts = list);
    } catch (_) {}
    if (!mounted) return;
    if (_conflicts.isEmpty) {
      _snack(AppStrings.of(context).tr('当前没有同步冲突记录'));
      return;
    }
    final list = _conflicts;
    await showSyncConflictDialog(context, list);
  }

  String timeTextImpl(int? ms) {
    if (ms == null) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${localDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _showQr() => CloudSyncKeyActions(this).showQrImpl();
  Future<void> _confirmImportKey(String text) => CloudSyncKeyActions(this).confirmImportKeyImpl(text);
  Future<void> _scanImport() => CloudSyncKeyActions(this).scanImportImpl();
  Future<void> _pasteImport() => CloudSyncKeyActions(this).pasteImportImpl();
  Future<void> _regenerateKey() => CloudSyncKeyActions(this).regenerateKeyImpl();
  Future<void> _upload() => CloudSyncRestoreActions(this).uploadImpl();
  Future<void> _cloudRestore({required bool merge}) => CloudSyncRestoreActions(this).cloudRestoreImpl(merge: merge);
  Future<void> _legacyRestore() => CloudSyncRestoreActions(this).legacyRestoreImpl();
  Future<void> _performRestore({required bool merge, String? legacyPassphrase}) =>
      CloudSyncRestoreActions(this).performRestoreImpl(merge: merge, legacyPassphrase: legacyPassphrase);
}
