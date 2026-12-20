part of 'backup_crypto.dart';

/// 同步密钥模式（v3）与口令解密（v1/v2）实现（从主文件拆出）。

Future<Uint8List> _encryptWithKeyImpl(
  Uint8List plaintext,
  Uint8List key, {
  Uint8List? salt,
  Uint8List? nonce,
}) async {
  if (key.length != BackupCrypto.keyLength) throw ArgumentError('同步密钥必须为 32 字节');
  final useSalt = salt ?? BackupCrypto._randomBytes(BackupCrypto.saltLength);
  final useNonce = nonce ?? BackupCrypto._randomBytes(BackupCrypto.nonceLength);
  final derived = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
      .deriveKey(secretKey: SecretKey(key), nonce: useSalt, info: BackupCrypto._hkdfInfo);
  final box = await AesGcm.with256bits().encrypt(plaintext, secretKey: SecretKey(await derived.extractBytes()), nonce: useNonce);
  final header = jsonEncode({
    'format': BackupCrypto.magic,
    'version': BackupCrypto.keyVersion,
    'kdf': 'hkdf-sha256',
    'salt': base64Encode(useSalt),
    'nonce': base64Encode(useNonce),
    'mac': base64Encode(box.mac.bytes),
    'cipher': 'aes-256-gcm',
  });
  final out = BytesBuilder();
  out.add(utf8.encode(header));
  out.addByte(0x0A);
  out.add(box.cipherText);
  return out.toBytes();
}

Future<Uint8List> _decryptWithKeyImpl(Uint8List container, Uint8List key) async {
  if (key.length != BackupCrypto.keyLength) throw const FormatException('同步密钥必须为 32 字节');
  final nl = container.indexOf(0x0A);
  if (nl < 0) throw const FormatException('备份文件格式不正确');
  Map<String, dynamic> header;
  try {
    header = jsonDecode(utf8.decode(container.sublist(0, nl))) as Map<String, dynamic>;
  } catch (_) {
    throw const FormatException('备份文件格式不正确');
  }
  if (header['format'] != BackupCrypto.magic) throw const FormatException('不支持的备份格式或版本');
  final version = header['version'];
  if (version == BackupCrypto.legacyVersion || version == BackupCrypto.containerVersion) {
    throw const FormatException('该备份使用口令加密，请用旧版口令恢复');
  }
  if (version != BackupCrypto.keyVersion) throw const FormatException('不支持的备份格式或版本');
  if (header['kdf'] != 'hkdf-sha256') throw const FormatException('不支持的 KDF');
  final cipher = header['cipher'];
  if (cipher != null && cipher != 'aes-256-gcm') throw const FormatException('不支持的备份加密算法');
  try {
    final salt = base64Decode(header['salt'] as String);
    final nonce = base64Decode(header['nonce'] as String);
    final mac = base64Decode(header['mac'] as String);
    if (salt.length != BackupCrypto.saltLength || nonce.length != BackupCrypto.nonceLength || mac.length != 16) {
      throw const FormatException('备份文件认证参数非法');
    }
    final derived = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
        .deriveKey(secretKey: SecretKey(key), nonce: salt, info: BackupCrypto._hkdfInfo);
    final box = SecretBox(Uint8List.fromList(container.sublist(nl + 1)), nonce: nonce, mac: Mac(mac));
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(await derived.extractBytes()));
    return Uint8List.fromList(clear);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('同步密钥错误或备份文件已损坏');
  }
}

Future<Uint8List> _decryptImpl(Uint8List container, String password) async {
  final nl = container.indexOf(0x0A);
  if (nl < 0) throw const FormatException('备份文件格式不正确');
  Map<String, dynamic> header;
  try {
    header = jsonDecode(utf8.decode(container.sublist(0, nl))) as Map<String, dynamic>;
  } catch (_) {
    throw const FormatException('备份文件格式不正确');
  }
  final version = header['version'];
  if (header['format'] != BackupCrypto.magic || (version != BackupCrypto.containerVersion && version != BackupCrypto.legacyVersion)) {
    if (version == BackupCrypto.keyVersion) throw const FormatException('该备份使用同步密钥加密，请使用同步密钥解密');
    throw const FormatException('不支持的备份格式或版本');
  }
  final cipher = header['cipher'];
  if (cipher != null && cipher != 'aes-256-gcm') {
    throw const FormatException('不支持的备份加密算法');
  }
  final kdf = header['kdf'];
  final iterations = header['iterations'];
  if (iterations is! int) throw const FormatException('KDF 迭代参数非法');
  try {
    final salt = base64Decode(header['salt'] as String);
    final nonce = base64Decode(header['nonce'] as String);
    final mac = base64Decode(header['mac'] as String);
    if (nonce.length != BackupCrypto.nonceLength || mac.length != 16) {
      throw const FormatException('备份文件认证参数非法');
    }
    SecretKey key;
    if (version == BackupCrypto.legacyVersion) {
      if (kdf != null && kdf != 'pbkdf2-hmac-sha256') {
        throw const FormatException('不支持的 KDF');
      }
      if (iterations < BackupCrypto.minIterations) throw const FormatException('PBKDF2 迭代次数非法');
      final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
      key = await pbkdf2.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    } else {
      if (kdf != 'argon2id') throw const FormatException('不支持的 KDF');
      final memoryKiB = header['memory_kib'];
      final parallelism = header['parallelism'];
      if (memoryKiB is! int || parallelism is! int) throw const FormatException('Argon2id 参数非法');
      if (memoryKiB < BackupCrypto.argonMinMemoryKiB ||
          memoryKiB > BackupCrypto.argonMaxMemoryKiB ||
          iterations < 1 ||
          iterations > BackupCrypto.argonMaxIterations ||
          parallelism < 1 ||
          parallelism > BackupCrypto.argonMaxParallelism ||
          memoryKiB < 8 * parallelism) {
        throw const FormatException('Argon2id 参数超出范围');
      }
      key = await BackupCrypto._deriveArgon2Key(password, salt, memoryKiB: memoryKiB, iterations: iterations, parallelism: parallelism);
    }
    final cipherBytes = Uint8List.fromList(container.sublist(nl + 1));
    final box = SecretBox(cipherBytes, nonce: nonce, mac: Mac(mac));
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
    return Uint8List.fromList(clear);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('密码错误或备份文件已损坏');
  }
}
