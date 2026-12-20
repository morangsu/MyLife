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
part 'cloud_sync_page_sections.dart';
part 'cloud_sync_page_sections_body.dart';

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
  @override
  Widget build(BuildContext context) => CloudSyncPageSections(this).buildPageImpl(context);
}
