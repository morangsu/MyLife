import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// 云同步高熵随机密钥（Round 37）：
/// 文本/二维码格式：`mylife-sync-key:v1:<base64url(32字节，无填充)>`。
/// 仅用于本机安全存储与用户扫码/复制分享；不进入普通配置、日志或备份。
class SyncKeyCodec {
  static const String prefix = 'mylife-sync-key';
  static const String version = 'v1';
  static const int keyLength = 32;
  static final RegExp _whitespace = RegExp(r'\s+');

  static Uint8List generateBytes() {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(keyLength, (_) => rnd.nextInt(256)));
  }

  static String generate() => encode(generateBytes());

  static String encode(Uint8List key) {
    if (key.length != keyLength) throw ArgumentError('同步密钥必须为 32 字节');
    final payload = base64UrlEncode(key).replaceAll('=', '');
    return '$prefix:$version:$payload';
  }

  /// 解析并规范化（去空白）；格式/版本/长度不合法返回 null。
  static String? tryDecode(String? input) {
    final bytes = tryDecodeBytes(input);
    return bytes == null ? null : encode(bytes);
  }

  static Uint8List? tryDecodeBytes(String? input) {
    if (input == null) return null;
    final s = input.replaceAll(_whitespace, '');
    if (s.isEmpty) return null;
    final parts = s.split(':');
    if (parts.length != 3) return null;
    if (parts[0] != prefix || parts[1] != version) return null;
    final payload = parts[2];
    if (payload.length != 43) return null;
    try {
      final bytes = base64Url.decode('${payload.padRight(44, '=')}');
      if (bytes.length != keyLength) return null;
      // 规范编码校验：拒绝非规范 padding/字符
      if (encode(bytes) != s) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    }
  }

  /// 便于 UI 分组展示：前缀 + 每 4 字符一组。
  static String display(String canonical) {
    final parts = canonical.split(':');
    if (parts.length != 3) return canonical;
    final p = parts[2];
    final groups = <String>[];
    for (var i = 0; i < p.length; i += 4) {
      groups.add(p.substring(i, i + 4 > p.length ? p.length : i + 4));
    }
    return '${parts[0]}:${parts[1]}:\n${groups.join(' ')}';
  }
}
