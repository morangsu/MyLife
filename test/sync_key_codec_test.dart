import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/features/settings/data/sync_key_codec.dart';

void main() {
  test('generate：256-bit 高熵随机、规范前缀/版本、容忍空白/换行', () {
    final a = SyncKeyCodec.generate();
    final b = SyncKeyCodec.generate();
    expect(a, startsWith('mylife-sync-key:v1:'));
    expect(a.length, 'mylife-sync-key:v1:'.length + 43);
    expect(a, isNot(b));
    expect(SyncKeyCodec.tryDecode(a), a);
    expect(SyncKeyCodec.tryDecodeBytes(a)!.length, 32);
    final spaced = '  ${SyncKeyCodec.display(a).replaceAll('\n', ' ')}  ';
    expect(SyncKeyCodec.tryDecode(spaced), a);
    final bytes = SyncKeyCodec.tryDecodeBytes(a)!;
    expect(SyncKeyCodec.encode(bytes), a);
  });

  test('格式/版本/长度非法全部拒绝；编码错误长度拒绝', () {
    expect(SyncKeyCodec.tryDecode(null), isNull);
    expect(SyncKeyCodec.tryDecode(''), isNull);
    expect(SyncKeyCodec.tryDecode('https://example.com/key'), isNull);
    expect(SyncKeyCodec.tryDecode('mylife-sync-key:v2:${'A' * 43}'), isNull);
    expect(SyncKeyCodec.tryDecode('mylife-sync-key:v1:AAAA'), isNull);
    expect(SyncKeyCodec.tryDecode('mylife-sync-key:v1:${'A' * 42}'), isNull);
    expect(SyncKeyCodec.tryDecode('mylife-sync-key:v1:${'A' * 42}!'), isNull);
    expect(SyncKeyCodec.tryDecode('other:v1:${'A' * 43}'), isNull);
    expect(() => SyncKeyCodec.encode(Uint8List(16)), throwsArgumentError);
  });
}
