import 'dart:convert';

import '../../ai_assist/data/ai_config_store.dart';
import '../../sync/domain/sync_models.dart';

class CloudSyncConfig {
  final bool enabled;
  final String provider; // webdav | github | gitee
  final String webdavUrl;
  final String webdavPath;
  final String webdavUsername;
  final String githubRepo;
  final String githubBranch;
  final String githubPath;
  final String giteeRepo;
  final String giteeBranch;
  final String giteePath;

  const CloudSyncConfig({
    this.enabled = false,
    this.provider = 'webdav',
    this.webdavUrl = '',
    this.webdavPath = 'mylife/latest.backup',
    this.webdavUsername = '',
    this.githubRepo = '',
    this.githubBranch = 'main',
    this.githubPath = 'mylife/latest.backup',
    this.giteeRepo = '',
    this.giteeBranch = 'master',
    this.giteePath = 'mylife/latest.backup',
  });

  CloudSyncConfig copyWith({
    bool? enabled,
    String? provider,
    String? webdavUrl,
    String? webdavPath,
    String? webdavUsername,
    String? githubRepo,
    String? githubBranch,
    String? githubPath,
    String? giteeRepo,
    String? giteeBranch,
    String? giteePath,
  }) =>
      CloudSyncConfig(
        enabled: enabled ?? this.enabled,
        provider: provider ?? this.provider,
        webdavUrl: webdavUrl ?? this.webdavUrl,
        webdavPath: webdavPath ?? this.webdavPath,
        webdavUsername: webdavUsername ?? this.webdavUsername,
        githubRepo: githubRepo ?? this.githubRepo,
        githubBranch: githubBranch ?? this.githubBranch,
        githubPath: githubPath ?? this.githubPath,
        giteeRepo: giteeRepo ?? this.giteeRepo,
        giteeBranch: giteeBranch ?? this.giteeBranch,
        giteePath: giteePath ?? this.giteePath,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'provider': provider,
        'webdavUrl': webdavUrl,
        'webdavPath': webdavPath,
        'webdavUsername': webdavUsername,
        'githubRepo': githubRepo,
        'githubBranch': githubBranch,
        'githubPath': githubPath,
        'giteeRepo': giteeRepo,
        'giteeBranch': giteeBranch,
        'giteePath': giteePath,
      };

  factory CloudSyncConfig.fromJson(Map<String, dynamic> m) => CloudSyncConfig(
        enabled: m['enabled'] == true,
        provider: (m['provider'] as String?) ?? 'webdav',
        webdavUrl: (m['webdavUrl'] as String?) ?? '',
        webdavPath: (m['webdavPath'] as String?) ?? 'mylife/latest.backup',
        webdavUsername: (m['webdavUsername'] as String?) ?? '',
        githubRepo: (m['githubRepo'] as String?) ?? '',
        githubBranch: (m['githubBranch'] as String?) ?? 'main',
        githubPath: (m['githubPath'] as String?) ?? 'mylife/latest.backup',
        giteeRepo: (m['giteeRepo'] as String?) ?? '',
        giteeBranch: (m['giteeBranch'] as String?) ?? 'master',
        giteePath: (m['giteePath'] as String?) ?? 'mylife/latest.backup',
      );
}

/// 云端配置（非敏感）与密钥/口令（系统安全存储）分离保存；令牌/口令绝不写入普通配置或日志。
class CloudSyncStore {
  final KeyValueStore kv;
  CloudSyncStore(this.kv);

  static const String configKey = 'mylife.cloud_sync.config';
  static const String webdavPasswordKey = 'mylife.cloud_sync.webdav_password';
  static const String githubTokenKey = 'mylife.cloud_sync.github_token';
  static const String giteeTokenKey = 'mylife.cloud_sync.gitee_token';
  /// 旧版口令（仅用于兼容恢复旧远端备份）。
  static const String passphraseKey = 'mylife.cloud_sync.passphrase';
  /// 新版高熵随机同步密钥（Round 37）。
  static const String syncKeyKey = 'mylife.cloud_sync.sync_key';
  static const String lastUploadKey = 'mylife.cloud_sync.last_upload_at';
  static const String lastConflictsKey = 'mylife.cloud_sync.last_conflicts';

  Future<CloudSyncConfig> loadConfig() async {
    try {
      final raw = await kv.read(configKey);
      if (raw == null) return const CloudSyncConfig();
      final m = jsonDecode(raw);
      if (m is Map) return CloudSyncConfig.fromJson(m.cast<String, dynamic>());
    } catch (_) {}
    return const CloudSyncConfig();
  }

  Future<void> saveConfig(CloudSyncConfig c) => kv.write(configKey, jsonEncode(c.toJson()));

  Future<void> saveLastConflicts(List<SyncConflict> conflicts) async {
    if (conflicts.isEmpty) {
      await kv.delete(lastConflictsKey);
      return;
    }
    await kv.write(lastConflictsKey, jsonEncode([for (final c in conflicts) c.toJson()]));
  }

  Future<List<SyncConflict>> loadLastConflicts() async {
    final raw = await kv.read(lastConflictsKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return [
          for (final e in decoded)
            if (e is Map) SyncConflict.fromJson(e.cast<String, dynamic>()),
        ];
      }
    } catch (_) {}
    return const [];
  }

  /// 清除云同步配置与本机凭据（同步密钥保留，便于恢复或重新配置）。
  Future<void> clearConfigAndSecrets() async {
    await saveConfig(const CloudSyncConfig());
    for (final key in [webdavPasswordKey, githubTokenKey, giteeTokenKey, passphraseKey, lastUploadKey, lastConflictsKey]) {
      await kv.delete(key);
    }
  }
  Future<String?> readSecret(String key) => kv.read(key);
  Future<void> writeSecret(String key, String value) => kv.write(key, value);
  Future<String?> readPassphrase() => kv.read(passphraseKey);
  Future<String?> readSyncKey() => kv.read(syncKeyKey);
  Future<void> writeSyncKey(String value) => kv.write(syncKeyKey, value);
  Future<void> deleteSyncKey() => kv.delete(syncKeyKey);
  Future<String?> readWebdavPassword() => kv.read(webdavPasswordKey);
  Future<String?> readGithubToken() => kv.read(githubTokenKey);
  Future<String?> readGiteeToken() => kv.read(giteeTokenKey);
  Future<String?> lastUploadAt() => kv.read(lastUploadKey);
}
