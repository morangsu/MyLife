import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 简单字符串密钥存储抽象（生产走系统安全存储；测试用内存实现）。
abstract class SecretStringStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// 生产：Android Keystore / iOS Keychain 托管的 flutter_secure_storage。
class SecureStringStore implements SecretStringStore {
  final FlutterSecureStorage _storage;
  SecureStringStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemoryStringStore implements SecretStringStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

/// 本地敏感文件（OCR 图片）静态加密：AES-256-GCM + 随机 256-bit 设备密钥（系统安全存储）。
/// 二进制容器格式：magic 'MLFILE1' (7B) || nonce (12B) || mac (16B) || ciphertext。
class LocalMediaCipher {
  static const String keyName = 'mylife.media.key';
  static final List<int> magic = utf8.encode('MLFILE1');
  static const int nonceLength = 12;
  static const int macLength = 16;

  final SecretStringStore store;
  LocalMediaCipher([SecretStringStore? store]) : store = store ?? SecureStringStore();

  Future<Uint8List> _keyBytes() async {
    final raw = await store.read(keyName);
    if (raw == null || raw.isEmpty) {
      final rnd = Random.secure();
      final key = Uint8List.fromList(List<int>.generate(32, (_) => rnd.nextInt(256)));
      await store.write(keyName, base64Encode(key));
      return key;
    }
    final Uint8List key;
    try {
      key = base64Decode(raw);
    } catch (_) {
      throw StateError('本地媒体密钥损坏');
    }
    if (key.length != 32) throw StateError('本地媒体密钥损坏');
    return key;
  }

  Future<Uint8List> encryptBytes(Uint8List plaintext) async {
    final key = await _keyBytes();
    final rnd = Random.secure();
    final nonce = Uint8List.fromList(List<int>.generate(nonceLength, (_) => rnd.nextInt(256)));
    final box = await AesGcm.with256bits().encrypt(plaintext, secretKey: SecretKey(key), nonce: nonce);
    final out = BytesBuilder()
      ..add(magic)
      ..add(nonce)
      ..add(box.mac.bytes)
      ..add(box.cipherText);
    return out.toBytes();
  }

  Future<Uint8List> decryptBytes(Uint8List container) async {
    final header = magic.length + nonceLength + macLength;
    if (container.length < header + 1) throw const FormatException('加密文件格式不正确');
    for (var i = 0; i < magic.length; i++) {
      if (container[i] != magic[i]) throw const FormatException('加密文件格式不正确');
    }
    final nonce = container.sublist(magic.length, magic.length + nonceLength);
    final mac = container.sublist(magic.length + nonceLength, header);
    final cipher = container.sublist(header);
    final key = await _keyBytes();
    try {
      final clear = await AesGcm.with256bits().decrypt(SecretBox(cipher, nonce: nonce, mac: Mac(mac)), secretKey: SecretKey(key));
      return Uint8List.fromList(clear);
    } catch (_) {
      throw const FormatException('加密文件损坏或密钥不匹配');
    }
  }

  static bool isEncryptedContainer(Uint8List bytes) {
    if (bytes.length <= magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) return false;
    }
    return true;
  }
}
