import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart' show DartArgon2id;

/// 备份加密（RFC-018 / §10.1 / Round 36 加固）：
/// - 新容器 v2：口令经 **Argon2id**（RFC 9106 第二推荐档 t=3, m=64 MiB, p=4）派生 256-bit 密钥，
///   再用 AES-256-GCM 加密整个 zip 字节流；
/// - 兼容旧容器 v1：PBKDF2-HMAC-SHA256（≥100k 迭代）+ AES-256-GCM 仍可解密；
/// - 文件格式：一行 JSON 明文头（format/version/kdf/参数/salt/nonce/mac/cipher）+ '\n' + 密文字节。
class BackupCrypto {
  static const String magic = 'mylife-backup';

  /// 新写入的容器版本。
  static const int containerVersion = 2;

  /// 旧版 PBKDF2 容器版本（只读兼容）。
  static const int legacyVersion = 1;

  /// 同步随机密钥容器版本：HKDF-SHA256(同步密钥, salt) + AES-256-GCM。
  static const int keyVersion = 3;

  /// 旧版 PBKDF2 参数（兼容解密/测试）。
  static const int minIterations = 100000;
  static const int defaultIterations = 120000;

  /// Argon2id RFC 9106 第二推荐档：t=3, m=64 MiB (65536 KiB), p=4。
  static const int argonMemoryKiB = 65536;
  static const int argonIterations = 3;
  static const int argonParallelism = 4;

  /// 防御畸形容器的上下界（OWASP 最低 19 MiB；上限 256 MiB 防内存耗尽）。
  static const int argonMinMemoryKiB = 19456;
  static const int argonMaxMemoryKiB = 262144;
  static const int argonMaxParallelism = 16;
  static const int argonMaxIterations = 10;

  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int keyLength = 32;
  static final List<int> _hkdfInfo = utf8.encode('mylife-backup-v3/hkdf-sha256/aes-256-gcm');

  static bool isEncryptedContainer(Uint8List bytes) {
    if (bytes.isEmpty) return false;
    final nl = bytes.indexOf(0x0A);
    final end = nl < 0 ? min(bytes.length, 200) : nl;
    final head = utf8.decode(bytes.sublist(0, end), allowMalformed: true);
    return head.contains('"format":"$magic"') || head.contains('"format": "$magic"');
  }

  static Uint8List _randomBytes(int length) {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => rnd.nextInt(256)));
  }

  /// 新格式（v2）：Argon2id + AES-256-GCM。
  static Future<Uint8List> encrypt(
    Uint8List plaintext,
    String password, {
    Uint8List? salt,
    Uint8List? nonce,
    int memoryKiB = argonMemoryKiB,
    int iterations = argonIterations,
    int parallelism = argonParallelism,
  }) async {
    if (password.isEmpty) throw ArgumentError('密码不能为空');
    if (memoryKiB < argonMinMemoryKiB || memoryKiB > argonMaxMemoryKiB) {
      throw ArgumentError('Argon2id 内存需在 $argonMinMemoryKiB–$argonMaxMemoryKiB KiB 之间');
    }
    if (iterations < 1 || iterations > argonMaxIterations) {
      throw ArgumentError('Argon2id 迭代次数需在 1–$argonMaxIterations 之间');
    }
    if (parallelism < 1 || parallelism > argonMaxParallelism || memoryKiB < 8 * parallelism) {
      throw ArgumentError('Argon2id 并行度非法');
    }
    final useSalt = salt ?? _randomBytes(saltLength);
    final useNonce = nonce ?? _randomBytes(nonceLength);
    final key = await _deriveArgon2Key(password, useSalt, memoryKiB: memoryKiB, iterations: iterations, parallelism: parallelism);
    final box = await AesGcm.with256bits().encrypt(plaintext, secretKey: key, nonce: useNonce);
    final header = jsonEncode({
      'format': magic,
      'version': containerVersion,
      'kdf': 'argon2id',
      'memory_kib': memoryKiB,
      'iterations': iterations,
      'parallelism': parallelism,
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

  /// 同步密钥模式（v3）：256-bit 高熵随机密钥经 HKDF-SHA256（随机 salt 16B）派生 AES-256-GCM 密钥。
  /// 随机密钥无需慢 KDF 抗猜测；每次上传仍用随机 salt/nonce。
  static Future<Uint8List> encryptWithKey(
    Uint8List plaintext,
    Uint8List key, {
    Uint8List? salt,
    Uint8List? nonce,
  }) async {
    if (key.length != keyLength) throw ArgumentError('同步密钥必须为 32 字节');
    final useSalt = salt ?? _randomBytes(saltLength);
    final useNonce = nonce ?? _randomBytes(nonceLength);
    final derived = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
        .deriveKey(secretKey: SecretKey(key), nonce: useSalt, info: _hkdfInfo);
    final box = await AesGcm.with256bits().encrypt(plaintext, secretKey: SecretKey(await derived.extractBytes()), nonce: useNonce);
    final header = jsonEncode({
      'format': magic,
      'version': keyVersion,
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

  /// 用 256-bit 同步密钥解密 v3 容器；拒绝旧口令容器（提示走密码/旧版口令恢复）。
  static Future<Uint8List> decryptWithKey(Uint8List container, Uint8List key) async {
    if (key.length != keyLength) throw const FormatException('同步密钥必须为 32 字节');
    final nl = container.indexOf(0x0A);
    if (nl < 0) throw const FormatException('备份文件格式不正确');
    Map<String, dynamic> header;
    try {
      header = jsonDecode(utf8.decode(container.sublist(0, nl))) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('备份文件格式不正确');
    }
    if (header['format'] != magic) throw const FormatException('不支持的备份格式或版本');
    final version = header['version'];
    if (version == legacyVersion || version == containerVersion) {
      throw const FormatException('该备份使用口令加密，请用旧版口令恢复');
    }
    if (version != keyVersion) throw const FormatException('不支持的备份格式或版本');
    if (header['kdf'] != 'hkdf-sha256') throw const FormatException('不支持的 KDF');
    final cipher = header['cipher'];
    if (cipher != null && cipher != 'aes-256-gcm') throw const FormatException('不支持的备份加密算法');
    try {
      final salt = base64Decode(header['salt'] as String);
      final nonce = base64Decode(header['nonce'] as String);
      final mac = base64Decode(header['mac'] as String);
      if (salt.length != saltLength || nonce.length != nonceLength || mac.length != 16) {
        throw const FormatException('备份文件认证参数非法');
      }
      final derived = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
          .deriveKey(secretKey: SecretKey(key), nonce: salt, info: _hkdfInfo);
      final box = SecretBox(Uint8List.fromList(container.sublist(nl + 1)), nonce: nonce, mac: Mac(mac));
      final clear = await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(await derived.extractBytes()));
      return Uint8List.fromList(clear);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('同步密钥错误或备份文件已损坏');
    }
  }

  /// 旧格式（v1）：PBKDF2-HMAC-SHA256 + AES-256-GCM。仅为兼容旧备份/测试，新导出不使用。
  static Future<Uint8List> encryptLegacyPbkdf2(
    Uint8List plaintext,
    String password, {
    int iterations = defaultIterations,
    Uint8List? salt,
    Uint8List? nonce,
  }) async {
    if (password.isEmpty) throw ArgumentError('密码不能为空');
    if (iterations < minIterations) {
      throw ArgumentError('PBKDF2 迭代次数需 ≥ $minIterations');
    }
    final useSalt = salt ?? _randomBytes(saltLength);
    final useNonce = nonce ?? _randomBytes(nonceLength);
    final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    final key = await kdf.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: useSalt);
    final box = await AesGcm.with256bits().encrypt(plaintext, secretKey: key, nonce: useNonce);
    final header = jsonEncode({
      'format': magic,
      'version': legacyVersion,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': iterations,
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

  static Future<SecretKey> _deriveArgon2Key(
    String password,
    Uint8List salt, {
    required int memoryKiB,
    required int iterations,
    required int parallelism,
  }) async {
    final argon = DartArgon2id(
      memory: memoryKiB,
      iterations: iterations,
      parallelism: parallelism,
      hashLength: 32,
    );
    final key = await argon.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    return SecretKey(await key.extractBytes());
  }

  /// 解密失败（密码错误 / 密文被改动）统一抛 [FormatException]，不泄漏明文。
  /// 兼容 v1（PBKDF2）与 v2（Argon2id）。
  static Future<Uint8List> decrypt(Uint8List container, String password) async {
    final nl = container.indexOf(0x0A);
    if (nl < 0) throw const FormatException('备份文件格式不正确');
    Map<String, dynamic> header;
    try {
      header = jsonDecode(utf8.decode(container.sublist(0, nl))) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('备份文件格式不正确');
    }
    final version = header['version'];
    if (header['format'] != magic || (version != containerVersion && version != legacyVersion)) {
      if (version == keyVersion) throw const FormatException('该备份使用同步密钥加密，请使用同步密钥解密');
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
      if (nonce.length != nonceLength || mac.length != 16) {
        throw const FormatException('备份文件认证参数非法');
      }
      SecretKey key;
      if (version == legacyVersion) {
        if (kdf != null && kdf != 'pbkdf2-hmac-sha256') {
          throw const FormatException('不支持的 KDF');
        }
        if (iterations < minIterations) throw const FormatException('PBKDF2 迭代次数非法');
        final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
        key = await pbkdf2.deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
      } else {
        if (kdf != 'argon2id') throw const FormatException('不支持的 KDF');
        final memoryKiB = header['memory_kib'];
        final parallelism = header['parallelism'];
        if (memoryKiB is! int || parallelism is! int) throw const FormatException('Argon2id 参数非法');
        if (memoryKiB < argonMinMemoryKiB ||
            memoryKiB > argonMaxMemoryKiB ||
            iterations < 1 ||
            iterations > argonMaxIterations ||
            parallelism < 1 ||
            parallelism > argonMaxParallelism ||
            memoryKiB < 8 * parallelism) {
          throw const FormatException('Argon2id 参数超出范围');
        }
        key = await _deriveArgon2Key(password, salt, memoryKiB: memoryKiB, iterations: iterations, parallelism: parallelism);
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
}
