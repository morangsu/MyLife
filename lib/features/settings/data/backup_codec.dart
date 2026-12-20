import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'backup_crypto.dart';

/// 备份打包/解包的纯函数与后台 isolate 包装（Round 39）：
/// JSON 序列化、zip 压缩/解压、Argon2id/AES-GCM 等重计算移出主 isolate，
/// 输出格式与之前完全一致（data.json + images/README.txt）。
const String _backupReadme = 'images directory (empty in M1a)';

/// 同步构建 zip（纯函数，可在任意 isolate 调用）。
Uint8List buildBackupZipSync(Map<String, dynamic> data) {
  final jsonBytes = Uint8List.fromList(utf8.encode(jsonEncode(data)));
  final archive = Archive();
  archive.addFile(ArchiveFile('data.json', jsonBytes.length, jsonBytes));
  final readme = Uint8List.fromList(utf8.encode(_backupReadme));
  archive.addFile(ArchiveFile('images/README.txt', readme.length, readme));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// 同步解析 zip 并返回 data.json（纯函数，可在任意 isolate 调用）。
Map<String, dynamic> decodeBackupZipSync(Uint8List zipBytes) {
  final archive = ZipDecoder().decodeBytes(zipBytes);
  ArchiveFile? dataFile;
  for (final f in archive.files) {
    if (f.name == 'data.json') {
      dataFile = f;
      break;
    }
  }
  if (dataFile == null) throw const FormatException('备份缺少 data.json');
  final decoded = jsonDecode(utf8.decode(dataFile.content as List<int>));
  if (decoded is! Map<String, dynamic>) throw const FormatException('data.json 格式不正确');
  return decoded;
}

/// 后台 isolate 生成备份容器字节：plain zip / 口令加密 v2 / 同步密钥 v3。
/// [memoryKiB] / [iterations] / [parallelism] 仅用于低参数测试；生产使用 BackupCrypto 默认档。
Future<Uint8List> encodeBackupInIsolate(
  Map<String, dynamic> data, {
  String? password,
  Uint8List? key,
  int? memoryKiB,
  int? iterations,
  int? parallelism,
}) {
  return Isolate.run(() async {
    final zipBytes = buildBackupZipSync(data);
    if (key != null) return BackupCrypto.encryptWithKey(zipBytes, key);
    if (password != null && password.isNotEmpty) {
      return BackupCrypto.encrypt(
        zipBytes,
        password,
        memoryKiB: memoryKiB ?? BackupCrypto.argonMemoryKiB,
        iterations: iterations ?? BackupCrypto.argonIterations,
        parallelism: parallelism ?? BackupCrypto.argonParallelism,
      );
    }
    return zipBytes;
  });
}

/// 后台 isolate 解密（若为加密容器）并解包 data.json。
/// 与旧逻辑一致：明文 zip 忽略 password/key；加密容器必须提供 key 或 password。
Future<Map<String, dynamic>> decodeBackupInIsolate(
  Uint8List bytes, {
  String? password,
  Uint8List? key,
}) {
  return Isolate.run(() async {
    var payload = bytes;
    if (BackupCrypto.isEncryptedContainer(payload)) {
      if (key != null) {
        payload = await BackupCrypto.decryptWithKey(payload, key);
      } else if (password != null && password.isNotEmpty) {
        payload = await BackupCrypto.decrypt(payload, password);
      } else {
        throw const FormatException('该备份已加密，请输入密码或同步密钥');
      }
    }
    return decodeBackupZipSync(payload);
  });
}