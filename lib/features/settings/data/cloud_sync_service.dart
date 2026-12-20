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
  Future<Uint8List> readSyncKeyBytes() async {
    final raw = await store.readSyncKey();
    if (raw == null || raw.isEmpty) {
      throw const CloudSyncException('本机还没有同步密钥，请先生成或导入密钥；旧版口令备份可用「旧版口令恢复」');
    }
    final key = SyncKeyCodec.tryDecodeBytes(raw);
    if (key == null) throw const CloudSyncException('本机同步密钥损坏，请重新生成或导入');
    return key;
  }

  /// 读取或首次生成 256-bit 同步密钥；返回可展示/复制/生成二维码的规范文本。
  Future<String> ensureSyncKey() async {
    final raw = await store.readSyncKey();
    if (raw != null && raw.isNotEmpty) {
      final bytes = SyncKeyCodec.tryDecodeBytes(raw);
      if (bytes != null) return SyncKeyCodec.encode(bytes);
    }
    final text = SyncKeyCodec.generate();
    await store.writeSyncKey(text);
    return text;
  }

  /// 当前同步密钥文本（未生成返回 null）。
  Future<String?> syncKeyText() async {
    final raw = await store.readSyncKey();
    if (raw == null || raw.isEmpty) return null;
    final bytes = SyncKeyCodec.tryDecodeBytes(raw);
    return bytes == null ? null : SyncKeyCodec.encode(bytes);
  }

  /// 导入另一台设备分享的同步密钥（扫码或粘贴文本；容忍空白/换行）。
  Future<String> importSyncKey(String text) async {
    final bytes = SyncKeyCodec.tryDecodeBytes(text);
    if (bytes == null) throw const CloudSyncException('同步密钥格式不正确（应为 mylife-sync-key:v1:…）');
    final encoded = SyncKeyCodec.encode(bytes);
    await store.writeSyncKey(encoded);
    return encoded;
  }

  /// 重新生成随机同步密钥（旧远端备份需旧密钥解密；GitHub/Gitee 历史提交仍保留旧密文）。
  Future<String> rotateSyncKey() async {
    final text = SyncKeyCodec.generate();
    await store.writeSyncKey(text);
    return text;
  }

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
  Future<SyncReport> syncIncremental() async {
    if (_syncBusy) throw const CloudSyncException('同步正在进行中，请稍候');
    _syncBusy = true;
    RandomAccessFile? syncLock;
    try {
      syncLock = await _acquireGlobalSyncLock();
      final p = await _prepare();
      final rawStorage = p.storage;
      if (rawStorage is! CloudObjectStorage) throw const CloudSyncException('当前同步存储不支持增量同步');
      final storage = rawStorage as CloudObjectStorage;
      final keyText = await ensureSyncKey();
      final key = SyncKeyCodec.tryDecodeBytes(keyText)!;
      final hasManifest = await storage.readObject(IncrementalSyncEngine.manifestObject) != null;
      if (!hasManifest) {
        final legacy = await p.storage.download();
        if (legacy != null && legacy.isNotEmpty) {
          final tmp = File('${Directory.systemTemp.path}/mylife_legacy_cloud_${DateTime.now().microsecondsSinceEpoch}.backup');
          try {
            await tmp.writeAsBytes(legacy);
            await backup.mergeBackup(tmp, key: key);
          } finally {
            try {
              if (await tmp.exists()) await tmp.delete();
            } catch (_) {}
          }
        }
      }
      final engine = IncrementalSyncEngine(db: backup.db, clock: backup.clock, storage: storage, syncKey: key);
      final report = await engine.sync();
      final media = await _syncMedia(storage, key);
      await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
      await store.saveLastConflicts(report.conflictDetails);
      return SyncReport(
        bootstrapped: report.bootstrapped,
        uploadedDelta: report.uploadedDelta || media.uploadedEntries > 0,
        appliedOps: report.appliedOps + media.applied,
        uploadedOps: report.uploadedOps + media.uploadedEntries,
        conflicts: report.conflicts,
        uploadedBytes: report.uploadedBytes,
        generation: report.generation,
        conflictDetails: report.conflictDetails,
      );
    } finally {
      _syncBusy = false;
      await _releaseGlobalSyncLock(syncLock);
    }
  }

  /// 上传：始终用应用生成的 256-bit 同步密钥加密为 v3 .backup 容器后上传（不传明文）。
  /// 若本机已使用增量同步，同时重建新的增量基线代次，保证其他设备可继续增量同步。
  Future<int> upload() async {
    if (_syncBusy) throw const CloudSyncException('同步正在进行中，请稍候');
    _syncBusy = true;
    RandomAccessFile? syncLock;
    try {
      syncLock = await _acquireGlobalSyncLock();
      final p = await _prepare();
      final keyText = await ensureSyncKey();
      final key = SyncKeyCodec.tryDecodeBytes(keyText)!;
      final bytes = await backup.exportEncryptedBytesWithKey(key);
      await p.storage.upload(bytes);
      if (p.storage is CloudObjectStorage) {
        final initialized = await AppSettingsService(backup.db, backup.clock).getInt(IncrementalSyncEngine.generationKey);
        if (initialized != null) {
          final engine = IncrementalSyncEngine(
            db: backup.db,
            clock: backup.clock,
            storage: p.storage as CloudObjectStorage,
            syncKey: key,
          );
          await engine.resetBaseline();
          await _syncMedia(p.storage as CloudObjectStorage, key);
        }
      }
      await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
      return bytes.length;
    } finally {
      _syncBusy = false;
      await _releaseGlobalSyncLock(syncLock);
    }
  }

  /// 下载并解密恢复：默认用本机同步密钥（v3 容器）；
  /// 已启用增量同步时，合并恢复=拉取远端增量并发布本地变更，覆盖恢复=加载远端基线+全部增量；
  /// [legacyPassphrase] 仅用于兼容旧版 v1/v2 口令加密的远端备份。
  Future<String> restoreFromCloud({required bool merge, String? legacyPassphrase}) async {
    if (_syncBusy) throw const CloudSyncException('同步正在进行中，请稍候');
    _syncBusy = true;
    RandomAccessFile? syncLock;
    try {
      syncLock = await _acquireGlobalSyncLock();
      final p = await _prepare();
      if (legacyPassphrase == null || legacyPassphrase.isEmpty) {
        final rawStorage = p.storage;
        if (rawStorage is CloudObjectStorage) {
          final st = rawStorage as CloudObjectStorage;
          Uint8List? manifestBytes;
          try {
            manifestBytes = await st.readObject(IncrementalSyncEngine.manifestObject);
          } catch (_) {}
          Uint8List? key;
          var valid = false;
          if (manifestBytes != null) {
            try {
              key = await readSyncKeyBytes();
              final clear = await BackupCrypto.decryptWithKey(manifestBytes, key);
              final decoded = jsonDecode(utf8.decode(clear));
              valid = decoded is Map && decoded['proto'] == 1 && decoded['generation'] is num && decoded['baseFile'] is String;
            } catch (_) {
              valid = false;
            }
          }
          if (valid && key != null) {
            final engine = IncrementalSyncEngine(db: backup.db, clock: backup.clock, storage: st, syncKey: key);
            if (merge) {
              final r = await engine.sync();
              final m = await _syncMedia(st, key);
              await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
              return '增量同步完成：应用 ${r.appliedOps + m.applied} 条远端变更${r.uploadedDelta || m.uploadedEntries > 0 ? '，上传 ${r.uploadedOps + m.uploadedEntries} 条本地变更' : ''}${r.conflicts > 0 ? '，冲突合并 ${r.conflicts} 处' : ''}';
            }
            final r = await engine.overwriteFromRemote();
            await backup.db.customStatement('DELETE FROM attachments');
            final m = await _syncMedia(st, key);
            await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
            return '增量覆盖恢复完成：应用 ${r.appliedOps + m.applied} 条远端变更${r.conflicts > 0 ? '，冲突合并 ${r.conflicts} 处' : ''}';
          }
        }
      }
      final bytes = await p.storage.download();
      if (bytes == null || bytes.isEmpty) throw const CloudSyncException('云端还没有备份文件，请先上传');
      final tmp = File('${Directory.systemTemp.path}/mylife_cloud_${DateTime.now().microsecondsSinceEpoch}.backup');
      try {
        await tmp.writeAsBytes(bytes);
        if (legacyPassphrase != null && legacyPassphrase.isNotEmpty) {
          return merge
              ? await backup.mergeBackup(tmp, password: legacyPassphrase)
              : await backup.importBackup(tmp, password: legacyPassphrase);
        }
        final key = await readSyncKeyBytes();
        return merge
            ? await backup.mergeBackup(tmp, key: key)
            : await backup.importBackup(tmp, key: key);
      } finally {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    } finally {
      _syncBusy = false;
      await _releaseGlobalSyncLock(syncLock);
    }
  }
}
