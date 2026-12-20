import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/features/settings/data/backup_codec.dart';
import 'package:my_life/features/settings/data/backup_crypto.dart';

void main() {
  final sample = <String, dynamic>{
    'schema_version': 2,
    'exported_at': 123,
    'tables': {
      'transactions': [
        {'id': 1, 'note': '午饭', 'amountCents': 3200},
      ],
    },
  };

  test('备份 isolate：明文 zip 打包/解包往返', () async {
    final bytes = await encodeBackupInIsolate(sample);
    expect(BackupCrypto.isEncryptedContainer(bytes), isFalse);
    final decoded = await decodeBackupInIsolate(bytes);
    expect(decoded['schema_version'], 2);
    expect(((decoded['tables'] as Map)['transactions'] as List).length, 1);
  });

  test('备份 isolate：同步密钥 v3 加密/解密往返与缺省拒绝', () async {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final bytes = await encodeBackupInIsolate(sample, key: key);
    expect(BackupCrypto.isEncryptedContainer(bytes), isTrue);
    await expectLater(decodeBackupInIsolate(bytes), throwsFormatException);
    final decoded = await decodeBackupInIsolate(bytes, key: key);
    expect(decoded['exported_at'], 123);
    final wrong = Uint8List.fromList(List<int>.filled(32, 9));
    await expectLater(decodeBackupInIsolate(bytes, key: wrong), throwsFormatException);
  });

  test('备份 isolate：口令 Argon2id 低参数往返（验证 isolate 内 KDF/解密路径）', () async {
    final bytes = await encodeBackupInIsolate(
      sample,
      password: 'password123456',
      memoryKiB: BackupCrypto.argonMinMemoryKiB,
      iterations: 1,
      parallelism: 1,
    );
    expect(BackupCrypto.isEncryptedContainer(bytes), isTrue);
    final head = utf8.decode(bytes.sublist(0, bytes.indexOf(0x0A)));
    expect(head, contains('"kdf":"argon2id"'));
    final decoded = await decodeBackupInIsolate(bytes, password: 'password123456');
    expect(decoded['schema_version'], 2);
  }, timeout: const Timeout(Duration(minutes: 2)));
}