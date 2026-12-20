import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../core/database/app_settings_service.dart';
import '../../../core/security/url_safety.dart';
import '../../sync/data/incremental_sync_engine.dart';
import '../../sync/data/sync_media_service.dart';
import '../../sync/domain/sync_models.dart';
import 'backup_crypto.dart';
import 'backup_service.dart';
import 'cloud_object_storage.dart';
import 'sync_key_codec.dart';
import 'cloud_sync_store.dart';
export 'cloud_sync_store.dart';

part 'cloud_sync_storage.dart';
part 'cloud_sync_storage_github.dart';
part 'cloud_sync_storage_gitee.dart';
part 'cloud_sync_service_keys.dart';
part 'cloud_sync_service_sync.dart';

class CloudSyncException implements Exception {
  final String message;
  const CloudSyncException(this.message);
  @override
  String toString() => message;
}

class _CloudHttpClient extends http.BaseClient {
  _CloudHttpClient(this._inner);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    try {
      return await _inner.send(request).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const CloudSyncException('网络请求超时，请检查网络后重试');
    } on SocketException {
      throw const CloudSyncException('网络连接失败，请检查网络后重试');
    } on http.ClientException catch (e) {
      throw CloudSyncException('网络请求失败：${e.message}');
    }
  }

  @override
  void close() => _inner.close();
}

// storage implementations moved to cloud_sync_storage.dart
class CloudSyncService {
  final CloudSyncStore store;
  final BackupService backup;
  final http.Client Function() clientFactory;

  CloudSyncService({required this.store, required this.backup, http.Client Function()? clientFactory})
      : clientFactory = clientFactory ?? (() => http.Client());

  http.Client _cloudClient() => _CloudHttpClient(clientFactory());

  bool _syncBusy = false;

  Future<RandomAccessFile?> _acquireGlobalSyncLock() async {
    RandomAccessFile? raf;
    try {
      final path = '${Directory.systemTemp.path}${Platform.pathSeparator}mylife_cloud_sync.lock';
      raf = await File(path).open(mode: FileMode.append);
      await raf.lock(FileLock.blockingExclusive);
      return raf;
    } catch (_) {
      try {
        await raf?.close();
      } catch (_) {}
      return null;
    }
  }

  Future<void> _releaseGlobalSyncLock(RandomAccessFile? raf) async {
    if (raf == null) return;
    try {
      await raf.unlock();
    } catch (_) {}
    try {
      await raf.close();
    } catch (_) {}
  }

  Future<MediaSyncReport> _syncMedia(CloudObjectStorage storage, Uint8List key) {
    final media = SyncMediaService(
      db: backup.db,
      clock: backup.clock,
      storage: storage,
      syncKey: key,
      attachments: backup.attachments,
    );
    return media.sync();
  }

  Future<CloudSyncConfig> config() => store.loadConfig();
  Future<void> saveConfig(CloudSyncConfig c) => store.saveConfig(c);

  /// 保存服务凭据；参数留空表示保持原值不变（避免每次编辑配置都要重输）。
  /// 同步加密材料已改为应用生成的高熵随机密钥（见 ensureSyncKey/importSyncKey）。
  Future<void> saveSecrets({String? webdavPassword, String? githubToken, String? giteeToken}) async {
    if (webdavPassword != null && webdavPassword.isNotEmpty) {
      await store.writeSecret(CloudSyncStore.webdavPasswordKey, webdavPassword);
    }
    if (githubToken != null && githubToken.isNotEmpty) {
      await store.writeSecret(CloudSyncStore.githubTokenKey, githubToken);
    }
    if (giteeToken != null && giteeToken.isNotEmpty) {
      await store.writeSecret(CloudSyncStore.giteeTokenKey, giteeToken);
    }
  }

  /// 读取本机同步密钥（未生成/损坏时抛 CloudSyncException）。
  Future<Uint8List> readSyncKeyBytes() => CloudSyncServiceKeys(this).readSyncKeyBytesImpl();
  Future<String> ensureSyncKey() => CloudSyncServiceKeys(this).ensureSyncKeyImpl();
  Future<String?> syncKeyText() => CloudSyncServiceKeys(this).syncKeyTextImpl();
  Future<String> importSyncKey(String text) => CloudSyncServiceKeys(this).importSyncKeyImpl(text);
  Future<String> rotateSyncKey() => CloudSyncServiceKeys(this).rotateSyncKeyImpl();

  Future<({String? passphrase, String? webdavPassword, String? githubToken, String? giteeToken})> _secrets() async => (
        passphrase: await store.readPassphrase(),
        webdavPassword: await store.readWebdavPassword(),
        githubToken: await store.readGithubToken(),
        giteeToken: await store.readGiteeToken(),
      );

  CloudStorage _storageFor(CloudSyncConfig c, ({String? passphrase, String? webdavPassword, String? githubToken, String? giteeToken}) s) {
    switch (c.provider) {
      case 'webdav':
        if (c.webdavUrl.trim().isEmpty) throw const CloudSyncException('请填写 WebDAV 地址');
        if (!isTlsOrLoopbackUrl(c.webdavUrl)) {
          throw const CloudSyncException('WebDAV 地址必须使用 HTTPS（仅 localhost / 127.0.0.1 允许 HTTP）');
        }
        if (c.webdavUsername.trim().isEmpty) throw const CloudSyncException('请填写 WebDAV 用户名');
        if ((s.webdavPassword ?? '').isEmpty) throw const CloudSyncException('请填写 WebDAV 密码');
        if (c.webdavPath.trim().isEmpty) throw const CloudSyncException('请填写 WebDAV 远端路径');
        return WebDavStorage(_cloudClient(), baseUrl: c.webdavUrl.trim(), username: c.webdavUsername.trim(), password: s.webdavPassword!, path: c.webdavPath.trim());
      case 'github':
        if (!c.githubRepo.contains('/')) throw const CloudSyncException('GitHub 仓库需为 owner/repo');
        if ((s.githubToken ?? '').isEmpty) throw const CloudSyncException('请填写 GitHub Token');
        if (c.githubPath.trim().isEmpty) throw const CloudSyncException('请填写 GitHub 文件路径');
        return GitHubStorage(_cloudClient(), token: s.githubToken!, repo: c.githubRepo.trim(), branch: c.githubBranch.trim().isEmpty ? 'main' : c.githubBranch.trim(), path: c.githubPath.trim());
      case 'gitee':
        if (!c.giteeRepo.contains('/')) throw const CloudSyncException('Gitee 仓库需为 owner/repo');
        if ((s.giteeToken ?? '').isEmpty) throw const CloudSyncException('请填写 Gitee Token');
        if (c.giteePath.trim().isEmpty) throw const CloudSyncException('请填写 Gitee 文件路径');
        return GiteeStorage(_cloudClient(), token: s.giteeToken!, repo: c.giteeRepo.trim(), branch: c.giteeBranch.trim().isEmpty ? 'master' : c.giteeBranch.trim(), path: c.giteePath.trim());
      default:
        throw CloudSyncException('不支持的同步服务：${c.provider}');
    }
  }

  Future<({CloudSyncConfig cfg, CloudStorage storage})> _prepare() async {
    final cfg = await store.loadConfig();
    if (!cfg.enabled) throw const CloudSyncException('云同步未开启，请先打开开关并保存配置');
    final s = await _secrets();
    final storage = _storageFor(cfg, s);
    return (cfg: cfg, storage: storage);
  }

  /// 增量同步：首次接入时若远端只有旧全量 .backup，先合并旧包再建立增量基线；
  /// 之后只上传变化 delta + manifest。手动上传/恢复继续可用。
  Future<SyncReport> syncIncremental() => CloudSyncServiceSync(this).syncIncrementalImpl();
  Future<int> upload() => CloudSyncServiceSync(this).uploadImpl();
  Future<String> restoreFromCloud({required bool merge, String? legacyPassphrase}) => CloudSyncServiceSync(this).restoreFromCloudImpl(merge: merge, legacyPassphrase: legacyPassphrase);
}
