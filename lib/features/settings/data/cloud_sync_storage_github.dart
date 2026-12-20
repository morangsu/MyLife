part of 'cloud_sync_service.dart';

/// 云同步存储：GitHub 仓库实现（从 cloud_sync_storage 拆出）。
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
