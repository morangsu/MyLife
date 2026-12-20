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
