import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';

void main() {
  test('WebDAV 派生对象：MKCOL 父目录、PUT 与 GET 路径位于 <P>.d/<name>', () async {
    final requests = <String>[];
    final store = <String, Uint8List>{};
    final client = MockClient((req) async {
      requests.add('${req.method} ${req.url.path}');
      if (req.method == 'MKCOL') return http.Response('', 201);
      if (req.method == 'PUT') {
        store[req.url.path] = req.bodyBytes;
        return http.Response('', 201);
      }
      if (req.method == 'GET') {
        if (req.url.path.endsWith('missing409.bin')) return http.Response('', 409);
        final b = store[req.url.path];
        return b == null ? http.Response('', 404) : http.Response.bytes(b, 200);
      }
      return http.Response('', 405);
    });
    final s = WebDavStorage(client, baseUrl: 'https://dav.example.com/root', username: 'u', password: 'p', path: 'mylife/latest.backup');
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    await s.writeObject('media/abc.bin', bytes);
    expect(requests, containsAll([
      'MKCOL /root/mylife',
      'MKCOL /root/mylife/latest.backup.d',
      'MKCOL /root/mylife/latest.backup.d/media',
      'PUT /root/mylife/latest.backup.d/media/abc.bin',
    ]));
    expect(await s.readObject('media/abc.bin'), bytes);
    expect(await s.readObject('missing.bin'), isNull);
    expect(await s.readObject('missing409.bin'), isNull, reason: '坚果云父目录不存在时 WebDAV 返回 409，按不存在处理');
  });

  test('WebDAV 条件写 If-Match / 412 冲突 / DELETE', () async {
    final ifMatches = <String?>[];
    final client = MockClient((req) async {
      if (req.method == 'GET') return http.Response.bytes([1, 2], 200, headers: {'etag': '"v1"'});
      if (req.method == 'MKCOL') return http.Response('', 201);
      if (req.method == 'PUT') {
        ifMatches.add(req.headers['if-match']);
        return http.Response('', req.headers['if-match'] == '"old"' ? 412 : 201);
      }
      if (req.method == 'DELETE') return http.Response('', 204);
      return http.Response('', 404);
    });
    final s = WebDavStorage(client, baseUrl: 'https://dav.example.com/root', username: 'u', password: 'p', path: 'mylife/latest.backup');
    final rec = await s.readObjectRecord('manifest.bin');
    expect(rec!.version, '"v1"');
    expect(await s.writeObjectCas('manifest.bin', Uint8List.fromList([3]), rec.version), isTrue);
    expect(ifMatches.last, '"v1"');
    expect(await s.writeObjectCas('manifest.bin', Uint8List.fromList([4]), '"old"'), isFalse);
    expect(await s.deleteObject('manifest.bin'), isTrue);
  });

  test('GitHub 派生对象：contents/<P>.d/<name> 读取与创建/更新', () async {
    final requests = <String>[];
    final store = <String, List<int>>{};
    final client = MockClient((req) async {
      requests.add('${req.method} ${req.url.path}');
      final marker = '/contents/';
      final idx = req.url.path.indexOf(marker);
      final p = Uri.decodeComponent(req.url.path.substring(idx + marker.length));
      if (req.method == 'GET') {
        final b = store[p];
        if (b == null) return http.Response('', 404);
        return http.Response(jsonEncode({'content': base64Encode(b), 'size': b.length, 'sha': 's-$p'}), 200, headers: {'content-type': 'application/json'});
      }
      if (req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        store[p] = base64Decode(body['content'] as String);
        expect(body['branch'], 'dev');
        return http.Response(jsonEncode({'content': {'sha': 's'}}), 201);
      }
      return http.Response('', 404);
    });
    final s = GitHubStorage(client, token: 'tok', repo: 'owner/repo', branch: 'dev', path: 'mylife/latest.backup');
    final bytes = Uint8List.fromList([9, 8, 7]);
    await s.writeObject('delta-1-a-1.bin', bytes);
    expect(store['mylife/latest.backup.d/delta-1-a-1.bin'], bytes);
    expect(await s.readObject('delta-1-a-1.bin'), bytes);
    expect(await s.readObject('nope.bin'), isNull);
    expect(requests.any((r) => r.contains('mylife/latest.backup.d/delta-1-a-1.bin')), isTrue);
  });

  test('GitHub / Gitee 条件写与删除', () async {
    // GitHub
    final ghPut = <Map<String, dynamic>>[];
    String? ghDeleteSha;
    final gh = MockClient((req) async {
      if (req.method == 'GET') {
        return http.Response(jsonEncode({'content': base64Encode([1, 2]), 'size': 2, 'sha': 'gh1'}), 200);
      }
      if (req.method == 'PUT') {
        final body = (jsonDecode(req.body) as Map).cast<String, dynamic>();
        ghPut.add(body);
        if (body['sha'] == 'old') return http.Response('', 409);
        return http.Response('', 200);
      }
      if (req.method == 'DELETE') {
        final body = (jsonDecode(req.body) as Map).cast<String, dynamic>();
        ghDeleteSha = body['sha'] as String?;
        return http.Response('', 204);
      }
      return http.Response('', 404);
    });
    final ghs = GitHubStorage(gh, token: 't', repo: 'o/r', branch: 'dev', path: 'mylife/latest.backup');
    final ghr = await ghs.readObjectRecord('manifest.bin');
    expect(ghr!.version, 'gh1');
    expect(ghr.bytes, [1, 2]);
    expect(await ghs.writeObjectCas('manifest.bin', Uint8List.fromList([3]), 'gh1'), isTrue);
    expect(ghPut.last['sha'], 'gh1');
    expect(await ghs.writeObjectCas('manifest.bin', Uint8List.fromList([4]), 'old'), isFalse);
    expect(await ghs.deleteObject('manifest.bin'), isTrue);
    expect(ghDeleteSha, 'gh1');

    // Gitee
    final geDelete = <Map<String, dynamic>>[];
    final ge = MockClient((req) async {
      expect(req.headers['Authorization'] ?? req.headers['authorization'], 'token t');
      expect(req.url.queryParameters.containsKey('access_token'), isFalse);
      if (req.method == 'GET') {
        return http.Response(jsonEncode({'content': base64Encode([5]), 'size': 1, 'sha': 'ge1'}), 200);
      }
      if (req.method == 'PUT') {
        final body = (jsonDecode(req.body) as Map).cast<String, dynamic>();
        return http.Response('', body['sha'] == 'old' ? 400 : 200);
      }
      if (req.method == 'DELETE') {
        final delBody = (jsonDecode(req.body) as Map).cast<String, dynamic>();
        expect(delBody.containsKey('access_token'), isFalse);
        geDelete.add(delBody);
        return http.Response('', 204);
      }
      return http.Response('', 404);
    });
    final ges = GiteeStorage(ge, token: 't', repo: 'o/r', branch: 'master', path: 'mylife/latest.backup');
    final ger = await ges.readObjectRecord('manifest.bin');
    expect(ger!.version, 'ge1');
    expect(await ges.writeObjectCas('manifest.bin', Uint8List.fromList([6]), 'ge1'), isTrue);
    expect(await ges.writeObjectCas('manifest.bin', Uint8List.fromList([7]), 'old'), isFalse);
    expect(await ges.deleteObject('manifest.bin'), isTrue);
    expect(geDelete.single['sha'], 'ge1');
  });

  test('Gitee 派生对象：contents/<P>.d/<name> 读取与 POST 创建', () async {
    final store = <String, List<int>>{};
    final client = MockClient((req) async {
      final marker = '/contents/';
      final idx = req.url.path.indexOf(marker);
      final p = Uri.decodeComponent(req.url.path.substring(idx + marker.length));
      expect(req.headers['Authorization'] ?? req.headers['authorization'], 'token tok');
      expect(req.url.queryParameters.containsKey('access_token'), isFalse);
      if (req.method == 'GET') {
        final b = store[p];
        if (b == null) return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        return http.Response(jsonEncode({'content': base64Encode(b), 'size': b.length, 'sha': 's'}), 200, headers: {'content-type': 'application/json'});
      }
      if (req.method == 'POST' || req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body.containsKey('access_token'), isFalse);
        store[p] = base64Decode(body['content'] as String);
        return http.Response(jsonEncode({'sha': 'new'}), 201);
      }
      return http.Response('', 404);
    });
    final s = GiteeStorage(client, token: 'tok', repo: 'owner/repo', branch: 'master', path: 'mylife/latest.backup');
    final bytes = Uint8List.fromList([4, 5, 6]);
    await s.writeObject('manifest.bin', bytes);
    expect(store['mylife/latest.backup.d/manifest.bin'], bytes);
    expect(await s.readObject('manifest.bin'), bytes);
    expect(await s.readObject('none.bin'), isNull);
  });
}