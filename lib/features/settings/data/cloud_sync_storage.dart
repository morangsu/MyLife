part of 'cloud_sync_service.dart';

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
