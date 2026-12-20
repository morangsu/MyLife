import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/features/settings/data/backup_crypto.dart';

void main() {
  test('加密/解密往返（AES-256-GCM + Argon2id t=3 m=64MiB p=4）', () async {
    final plain = Uint8List.fromList(utf8.encode('secret data 生活数据 ' * 50));
    final container = await BackupCrypto.encrypt(plain, 'correct horse battery staple');
    expect(BackupCrypto.isEncryptedContainer(container), isTrue);
    final headerEnd = container.indexOf(0x0A);
    final header = jsonDecode(utf8.decode(container.sublist(0, headerEnd))) as Map<String, dynamic>;
    expect(header['format'], BackupCrypto.magic);
    expect(header['version'], BackupCrypto.containerVersion);
    expect(header['cipher'], 'aes-256-gcm');
    expect(header['kdf'], 'argon2id');
    expect(header['memory_kib'], BackupCrypto.argonMemoryKiB);
    expect(header['iterations'], BackupCrypto.argonIterations);
    expect(header['parallelism'], BackupCrypto.argonParallelism);
    expect(header['salt'], isNotEmpty);
    expect(header['nonce'], isNotEmpty);
    final text = utf8.decode(container, allowMalformed: true);
    expect(text.contains('secret data'), isFalse);
    final clear = await BackupCrypto.decrypt(container, 'correct horse battery staple');
    expect(clear, plain);
  });

  test('旧版 v1 PBKDF2 容器仍可解密；错误密码拒绝', () async {
    final plain = Uint8List.fromList(utf8.encode('legacy backup data'));
    final legacy = await BackupCrypto.encryptLegacyPbkdf2(plain, 'legacy pass phrase');
    final end = legacy.indexOf(0x0A);
    final header = jsonDecode(utf8.decode(legacy.sublist(0, end))) as Map<String, dynamic>;
    expect(header['version'], BackupCrypto.legacyVersion);
    expect(header['kdf'], 'pbkdf2-hmac-sha256');
    expect(await BackupCrypto.decrypt(legacy, 'legacy pass phrase'), plain);
    await expectLater(BackupCrypto.decrypt(legacy, 'wrong pass'), throwsFormatException);
  });

  test('密码错误抛 FormatException，不泄漏明文', () async {
    final plain = Uint8List.fromList(utf8.encode('hello mylife'));
    final container = await BackupCrypto.encrypt(plain, 'p@ssw0rd');
    await expectLater(BackupCrypto.decrypt(container, 'wrong'), throwsFormatException);
  });

  test('密文被篡改时拒绝', () async {
    final plain = Uint8List.fromList(utf8.encode('hello mylife'));
    final container = await BackupCrypto.encrypt(plain, 'p@ssw0rd');
    final tampered = Uint8List.fromList(container);
    tampered[tampered.length - 1] ^= 0xFF;
    await expectLater(BackupCrypto.decrypt(tampered, 'p@ssw0rd'), throwsFormatException);
  });

  test('Argon2id 参数越界拒绝（内存/迭代/并行度）', () async {
    final plain = Uint8List.fromList(utf8.encode('x'));
    await expectLater(BackupCrypto.encrypt(plain, 'pw', memoryKiB: 1024), throwsArgumentError);
    await expectLater(BackupCrypto.encrypt(plain, 'pw', memoryKiB: BackupCrypto.argonMaxMemoryKiB + 1), throwsArgumentError);
    await expectLater(BackupCrypto.encrypt(plain, 'pw', iterations: 0), throwsArgumentError);
    await expectLater(BackupCrypto.encrypt(plain, 'pw', parallelism: 0), throwsArgumentError);
    await expectLater(BackupCrypto.encryptLegacyPbkdf2(plain, 'pw', iterations: 99999), throwsArgumentError);
  });

  test('畸形容器头被拒绝（未知版本 / 非法 Argon2id 参数 / 未知 KDF）', () async {
    final plain = Uint8List.fromList(utf8.encode('x'));
    final good = await BackupCrypto.encrypt(plain, 'pw');
    final nl = good.indexOf(0x0A);
    final body = good.sublist(nl);
    Map<String, dynamic> header() => jsonDecode(utf8.decode(good.sublist(0, nl))) as Map<String, dynamic>;
    Future<Uint8List> craft(Map<String, dynamic> h) async => Uint8List.fromList([...utf8.encode(jsonEncode(h)), ...body]);
    final unknownVersion = header()..['version'] = 99;
    await expectLater(BackupCrypto.decrypt(await craft(unknownVersion), 'pw'), throwsFormatException);
    final badMemory = header()..['memory_kib'] = 4096;
    await expectLater(BackupCrypto.decrypt(await craft(badMemory), 'pw'), throwsFormatException);
    final badKdf = header()..['kdf'] = 'scrypt';
    await expectLater(BackupCrypto.decrypt(await craft(badKdf), 'pw'), throwsFormatException);
  });

  test('空密码拒绝', () async {
    final plain = Uint8List.fromList(utf8.encode('x'));
    await expectLater(BackupCrypto.encrypt(plain, ''), throwsArgumentError);
  });

  test('随机 salt / nonce：相同明文密钥两次密文不同', () async {
    final plain = Uint8List.fromList(utf8.encode('same'));
    final a = await BackupCrypto.encrypt(plain, 'pw');
    final b = await BackupCrypto.encrypt(plain, 'pw');
    expect(a, isNot(b));
  });

  test('普通 zip 字节不被识别为加密容器', () {
    final zip = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3]);
    expect(BackupCrypto.isEncryptedContainer(zip), isFalse);
  });

  test('同步密钥 v3：HKDF-SHA256 + AES-256-GCM 往返；随机盐/nonce；错误密钥与篡改拒绝', () async {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final wrong = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
    final plain = Uint8List.fromList(utf8.encode('sync secret data ' * 40));
    final c = await BackupCrypto.encryptWithKey(plain, key);
    final end = c.indexOf(0x0A);
    final header = jsonDecode(utf8.decode(c.sublist(0, end))) as Map<String, dynamic>;
    expect(header['version'], BackupCrypto.keyVersion);
    expect(header['kdf'], 'hkdf-sha256');
    expect(header['cipher'], 'aes-256-gcm');
    expect(header.containsKey('iterations'), isFalse);
    expect(BackupCrypto.isEncryptedContainer(c), isTrue);
    expect(await BackupCrypto.decryptWithKey(c, key), plain);
    final c2 = await BackupCrypto.encryptWithKey(plain, key);
    expect(c2, isNot(c));
    await expectLater(BackupCrypto.decryptWithKey(c, wrong), throwsFormatException);
    final tampered = Uint8List.fromList(c);
    tampered[tampered.length - 1] ^= 0xFF;
    await expectLater(BackupCrypto.decryptWithKey(tampered, key), throwsFormatException);
    // v3 必须用密钥解密，不能用口令 API；旧口令容器也不能用密钥 API
    await expectLater(BackupCrypto.decrypt(c, 'any password'), throwsFormatException);
    final legacy = await BackupCrypto.encryptLegacyPbkdf2(plain, 'legacy pass phrase');
    await expectLater(BackupCrypto.decryptWithKey(legacy, key), throwsFormatException);
    await expectLater(BackupCrypto.encryptWithKey(plain, Uint8List(16)), throwsArgumentError);
  });
}
