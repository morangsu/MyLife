import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../core/database/app_settings_service.dart';
import '../../../core/security/url_safety.dart';
import '../../ai_assist/data/ai_config_store.dart';
import '../../sync/data/incremental_sync_engine.dart';
import '../../sync/data/sync_media_service.dart';
import '../../sync/domain/sync_models.dart';
import 'backup_crypto.dart';
import 'backup_service.dart';
import 'cloud_object_storage.dart';
import 'sync_key_codec.dart';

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

abstract class CloudStorage {
  Future<Uint8List?> download();
  Future<void> upload(Uint8List bytes);
}

/// WebDAV：PUT/GET <basePath>/<remotePath>，Basic Auth。
class WebDavStorage implements CloudStorage, CloudObjectStorage {
  final http.Client client;
  final String baseUrl;
  final String username;
  final String password;
  final String path;
  WebDavStorage(this.client, {required this.baseUrl, required this.username, required this.password, required this.path});

  Uri get _uri => _uriFor(path);

  Uri _uriFor(String p) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final rel = p.startsWith('/') ? p.substring(1) : p;
    return Uri.parse('$base/$rel');
  }

  Future<void> _ensureObjectDirs(String name) async {
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final sub = name.contains('/') ? name.substring(0, name.lastIndexOf('/')) : '';
    final dir = sub.isEmpty ? '$cleanPath.d' : '$cleanPath.d/$sub';
    var cur = '';
    for (final seg in dir.split('/').where((e) => e.isNotEmpty)) {
      cur = cur.isEmpty ? seg : '$cur/$seg';
      final req = http.Request('MKCOL', _uriFor(cur))..headers.addAll(_auth);
      final res = await http.Response.fromStream(await client.send(req));
      if (res.statusCode == 409) continue;
      if (res.statusCode != 200 && res.statusCode != 201 && res.statusCode != 204 && res.statusCode != 405) {
        throw CloudSyncException('WebDAV 创建目录失败（HTTP ${res.statusCode}）');
      }
    }
  }

  @override
  Future<Uint8List?> readObject(String name) async => (await readObjectRecord(name))?.bytes;

  @override
  Future<CloudObjectRecord?> readObjectRecord(String name) async {
    final res = await client.get(_uriFor('$path.d/$name'), headers: _auth);
    // 坚果云等 WebDAV 在父目录不存在时可能返回 409（非 404），按不存在处理
    if (res.statusCode == 404 || res.statusCode == 409) return null;
    if (res.statusCode != 200) throw CloudSyncException('WebDAV 读取失败（HTTP ${res.statusCode}）');
    return CloudObjectRecord(res.bodyBytes, res.headers['etag']);
  }

  @override
  Future<void> writeObject(String name, Uint8List bytes) async {
    await _ensureObjectDirs(name);
    final req = http.Request('PUT', _uriFor('$path.d/$name'))
      ..headers.addAll({..._auth, 'Content-Type': 'application/octet-stream'})
      ..bodyBytes = bytes;
    final res = await http.Response.fromStream(await client.send(req));
    if (res.statusCode != 200 && res.statusCode != 201 && res.statusCode != 204) {
      throw CloudSyncException('WebDAV 上传失败（HTTP ${res.statusCode}）');
    }
  }

  @override
  Future<bool> writeObjectCas(String name, Uint8List bytes, String? expectedVersion) async {
    await _ensureObjectDirs(name);
    final headers = <String, String>{..._auth, 'Content-Type': 'application/octet-stream'};
    if (expectedVersion != null && expectedVersion.isNotEmpty) headers['If-Match'] = expectedVersion;
    final req = http.Request('PUT', _uriFor('$path.d/$name'))
      ..headers.addAll(headers)
      ..bodyBytes = bytes;
    final res = await http.Response.fromStream(await client.send(req));
    if (res.statusCode == 412 || res.statusCode == 409) return false;
    if (res.statusCode != 200 && res.statusCode != 201 && res.statusCode != 204) {
      throw CloudSyncException('WebDAV 条件写入失败（HTTP ${res.statusCode}）');
    }
    return true;
  }

  @override
  Future<bool> deleteObject(String name) async {
    final req = http.Request('DELETE', _uriFor('$path.d/$name'))..headers.addAll(_auth);
    final res = await http.Response.fromStream(await client.send(req));
    return res.statusCode == 200 || res.statusCode == 204 || res.statusCode == 404;
  }

  Map<String, String> get _auth => {'Authorization': 'Basic ${base64Encode(utf8.encode('$username:$password'))}'};

  @override
  Future<Uint8List?> download() async {
    final res = await client.get(_uri, headers: _auth);
    if (res.statusCode == 404 || res.statusCode == 409) return null;
    if (res.statusCode != 200) throw CloudSyncException('WebDAV 读取失败（HTTP ${res.statusCode}）');
    return res.bodyBytes;
  }

  @override
  Future<void> upload(Uint8List bytes) async {
    final req = http.Request('PUT', _uri)
      ..headers.addAll({..._auth, 'Content-Type': 'application/octet-stream'})
      ..bodyBytes = bytes;
    final res = await http.Response.fromStream(await client.send(req));
    if (res.statusCode != 200 && res.statusCode != 201 && res.statusCode != 204) {
      throw CloudSyncException('WebDAV 上传失败（HTTP ${res.statusCode}）');
    }
  }
}

/// GitHub Contents API：读取/更新仓库中的加密备份文件。
class GitHubStorage implements CloudStorage, CloudObjectStorage {
  final http.Client client;
  final String token;
  final String repo;
  final String branch;
  final String path;
  GitHubStorage(this.client, {required this.token, required this.repo, required this.branch, required this.path});

  Uri _uriFor(String p) => Uri.parse('https://api.github.com/repos/$repo/contents/$p');
  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Future<Map<String, dynamic>?> _metaFor(String p) async {
    final res = await client.get(_uriFor(p).replace(queryParameters: {'ref': branch}), headers: _headers);
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw CloudSyncException('GitHub 读取失败（HTTP ${res.statusCode}）');
    final m = jsonDecode(utf8.decode(res.bodyBytes));
    if (m is! Map) throw const CloudSyncException('GitHub 返回格式不正确');
    return m.cast<String, dynamic>();
  }

  @override
  Future<Uint8List?> download() => _downloadPath(path);

  @override
  Future<Uint8List?> readObject(String name) => _downloadPath('$path.d/$name');

  @override
  Future<CloudObjectRecord?> readObjectRecord(String name) => _recordPath('$path.d/$name');

  Future<Uint8List?> _downloadPath(String p) async => (await _recordPath(p))?.bytes;

  Future<CloudObjectRecord?> _recordPath(String p) async {
    final meta = await _metaFor(p);
    if (meta == null) return null;
    final content = meta['content'] as String?;
    final size = meta['size'];
    final sha = meta['sha'] as String?;
    Uint8List? bytes;
    if (content != null) bytes = base64Decode(content.replaceAll(RegExp(r'\s'), ''));
    // 实测 GitHub Contents API 的 content 在二进制文件上可能与 size/sha 不一致；
    // 校验长度后不一致则回退 Git Blob API 取原始字节。
    final mismatch = bytes == null || (size is int && bytes.length != size);
    if (mismatch && sha != null) {
      final res = await client.get(Uri.parse('https://api.github.com/repos/$repo/git/blobs/$sha'), headers: _headers);
      if (res.statusCode != 200) throw CloudSyncException('GitHub blob 读取失败（HTTP ${res.statusCode}）');
      final bm = jsonDecode(utf8.decode(res.bodyBytes));
      final bc = bm is Map ? bm['content'] as String? : null;
      if (bc == null) throw const CloudSyncException('GitHub blob 响应缺少 content');
      bytes = base64Decode(bc.replaceAll(RegExp(r'\s'), ''));
    }
    if (bytes == null) throw const CloudSyncException('GitHub 响应缺少 content');
    return CloudObjectRecord(bytes, sha);
  }

  @override
  Future<void> upload(Uint8List bytes) => _uploadPath(path, bytes, 'Update MyLife encrypted backup');

  @override
  Future<void> writeObject(String name, Uint8List bytes) => _uploadPath('$path.d/$name', bytes, 'Update MyLife sync $name');

  Future<void> _uploadPath(String p, Uint8List bytes, String message) async {
    final meta = await _metaFor(p);
    final body = <String, dynamic>{
      'message': message,
      'content': base64Encode(bytes),
      'branch': branch,
      if (meta != null && meta['sha'] != null) 'sha': meta['sha'],
    };
    final res = await client.put(_uriFor(p), headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw CloudSyncException('GitHub 上传失败（HTTP ${res.statusCode}）');
    }
  }

  @override
  Future<bool> writeObjectCas(String name, Uint8List bytes, String? expectedVersion) async {
    final p = '$path.d/$name';
    final body = <String, dynamic>{
      'message': 'Update MyLife sync $name',
      'content': base64Encode(bytes),
      'branch': branch,
      if (expectedVersion != null) 'sha': expectedVersion,
    };
    final res = await client.put(_uriFor(p), headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    if (res.statusCode == 409 || res.statusCode == 422) return false;
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw CloudSyncException('GitHub 条件写入失败（HTTP ${res.statusCode}）');
    }
    return true;
  }

  @override
  Future<bool> deleteObject(String name) async {
    final p = '$path.d/$name';
    final meta = await _metaFor(p);
    if (meta == null) return true;
    final sha = meta['sha'] as String?;
    if (sha == null) return false;
    final req = http.Request('DELETE', _uriFor(p))
      ..headers.addAll({..._headers, 'Content-Type': 'application/json'})
      ..body = jsonEncode({'message': 'Delete MyLife sync $name', 'sha': sha, 'branch': branch});
    final res = await http.Response.fromStream(await client.send(req));
    return res.statusCode == 200 || res.statusCode == 204 || res.statusCode == 404;
  }
}

/// Gitee OpenAPI v5 Contents：读取/新建/更新仓库中的加密备份文件。
class GiteeStorage implements CloudStorage, CloudObjectStorage {
  final http.Client client;
  final String token;
  final String repo;
  final String branch;
  final String path;
  GiteeStorage(this.client, {required this.token, required this.repo, required this.branch, required this.path});

  Map<String, String> get _auth => {'Authorization': 'token $token'};
  Map<String, String> get _jsonHeaders => {..._auth, 'Content-Type': 'application/json'};

  Uri _apiUriFor(String p) => Uri.parse('https://gitee.com/api/v5/repos/$repo/contents/$p');

  Future<Map<String, dynamic>?> _metaFor(String p) async {
    final uri = _apiUriFor(p).replace(queryParameters: {'ref': branch});
    final res = await client.get(uri, headers: _auth);
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw CloudSyncException('Gitee 读取失败（HTTP ${res.statusCode}）');
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is List) {
      // 文件尚不存在时 Gitee 返回空数组（不是 404）
      final files = decoded.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (files.isEmpty) return null;
      return files.first;
    }
    if (decoded is Map) return decoded.cast<String, dynamic>();
    throw const CloudSyncException('Gitee 返回格式不正确');
  }

  @override
  Future<Uint8List?> download() => _downloadPath(path);

  @override
  Future<Uint8List?> readObject(String name) => _downloadPath('$path.d/$name');

  @override
  Future<CloudObjectRecord?> readObjectRecord(String name) => _recordPath('$path.d/$name');

  Future<Uint8List?> _downloadPath(String p) async => (await _recordPath(p))?.bytes;

  Future<CloudObjectRecord?> _recordPath(String p) async {
    final meta = await _metaFor(p);
    if (meta == null) return null;
    final content = meta['content'] as String?;
    final size = meta['size'];
    final sha = meta['sha'] as String?;
    Uint8List? bytes;
    if (content != null) bytes = base64Decode(content.replaceAll(RegExp(r'\s'), ''));
    final mismatch = bytes == null || (size is int && bytes.length != size);
    if (mismatch && sha != null) {
      final res = await client.get(Uri.parse('https://gitee.com/api/v5/repos/$repo/git/blobs/$sha'), headers: _auth);
      if (res.statusCode != 200) throw CloudSyncException('Gitee blob 读取失败（HTTP ${res.statusCode}）');
      final bm = jsonDecode(utf8.decode(res.bodyBytes));
      final bc = bm is Map ? bm['content'] as String? : null;
      if (bc == null) throw const CloudSyncException('Gitee blob 响应缺少 content');
      bytes = base64Decode(bc.replaceAll(RegExp(r'\s'), ''));
    }
    if (bytes == null) throw const CloudSyncException('Gitee 响应缺少 content');
    return CloudObjectRecord(bytes, sha);
  }

  @override
  Future<void> upload(Uint8List bytes) => _uploadPath(path, bytes, 'Update MyLife encrypted backup');

  @override
  Future<void> writeObject(String name, Uint8List bytes) => _uploadPath('$path.d/$name', bytes, 'Update MyLife sync $name');

  Future<void> _uploadPath(String p, Uint8List bytes, String message) async {
    final meta = await _metaFor(p);
    final body = <String, dynamic>{
      'content': base64Encode(bytes),
      'message': message,
      'branch': branch,
      if (meta != null && meta['sha'] != null) 'sha': meta['sha'],
    };
    final res = meta == null
        ? await client.post(_apiUriFor(p), headers: _jsonHeaders, body: jsonEncode(body))
        : await client.put(_apiUriFor(p), headers: _jsonHeaders, body: jsonEncode(body));
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw CloudSyncException('Gitee 上传失败（HTTP ${res.statusCode}）');
    }
  }

  @override
  Future<bool> writeObjectCas(String name, Uint8List bytes, String? expectedVersion) async {
    final p = '$path.d/$name';
    final body = <String, dynamic>{
      'content': base64Encode(bytes),
      'message': 'Update MyLife sync $name',
      'branch': branch,
      if (expectedVersion != null) 'sha': expectedVersion,
    };
    final res = expectedVersion == null
        ? await client.post(_apiUriFor(p), headers: _jsonHeaders, body: jsonEncode(body))
        : await client.put(_apiUriFor(p), headers: _jsonHeaders, body: jsonEncode(body));
    if (res.statusCode == 400 || res.statusCode == 409 || res.statusCode == 422) return false;
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw CloudSyncException('Gitee 条件写入失败（HTTP ${res.statusCode}）');
    }
    return true;
  }

  @override
  Future<bool> deleteObject(String name) async {
    final p = '$path.d/$name';
    final meta = await _metaFor(p);
    if (meta == null) return true;
    final sha = meta['sha'] as String?;
    if (sha == null) return false;
    final body = {'message': 'Delete MyLife sync $name', 'sha': sha, 'branch': branch};
    final req = http.Request('DELETE', _apiUriFor(p))
      ..headers.addAll(_jsonHeaders)
      ..body = jsonEncode(body);
    final res = await http.Response.fromStream(await client.send(req));
    return res.statusCode == 200 || res.statusCode == 204 || res.statusCode == 404;
  }
}

/// 加密云同步（优化/需求）：WebDAV、GitHub、Gitee 任意其一；上传前用同步口令 AES-256-GCM 加密整库备份，
/// 口令/令牌/密码只存系统安全存储；不提供明文上传。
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
