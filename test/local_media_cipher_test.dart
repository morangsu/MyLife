import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/security/local_media_cipher.dart';

void main() {
  test('LocalMediaCipher：AES-256-GCM 随机 nonce 往返；同明文两次密文不同', () async {
    final cipher = LocalMediaCipher(MemoryStringStore());
    final plain = Uint8List.fromList(List<int>.generate(5000, (i) => i % 251));
    final a = await cipher.encryptBytes(plain);
    final b = await cipher.encryptBytes(plain);
    expect(LocalMediaCipher.isEncryptedContainer(a), isTrue);
    expect(a, isNot(b));
    expect(a, isNot(plain));
    expect(await cipher.decryptBytes(a), plain);
    expect(await cipher.decryptBytes(b), plain);
  });

  test('LocalMediaCipher：篡改/错误密钥/非法容器拒绝', () async {
    final store = MemoryStringStore();
    final cipher = LocalMediaCipher(store);
    final plain = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
    final ct = await cipher.encryptBytes(plain);
    expect(store.data[LocalMediaCipher.keyName], isNotNull);
    final tampered = Uint8List.fromList(ct);
    tampered[tampered.length - 1] ^= 0xFF;
    await expectLater(cipher.decryptBytes(tampered), throwsFormatException);
    final other = LocalMediaCipher(MemoryStringStore());
    await expectLater(other.decryptBytes(ct), throwsFormatException);
    await expectLater(cipher.decryptBytes(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    // 密钥复用：同一个 store 生成另一个 cipher 可解密（设备密钥持久）
    expect(await LocalMediaCipher(store).decryptBytes(ct), plain);
  });
}
