import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/security/url_safety.dart';

void main() {
  test('HTTPS 与回环 HTTP 允许，远程明文 HTTP 拒绝', () {
    expect(isTlsOrLoopbackUrl('https://api.deepseek.com'), isTrue);
    expect(isTlsOrLoopbackUrl('https://dav.example.com/dav'), isTrue);
    expect(isTlsOrLoopbackUrl('http://127.0.0.1:18080'), isTrue);
    expect(isTlsOrLoopbackUrl('http://localhost:8080'), isTrue);
    expect(isTlsOrLoopbackUrl('http://[::1]:8080'), isTrue);
    expect(isTlsOrLoopbackUrl('http://dav.example.com/dav'), isFalse);
    expect(isTlsOrLoopbackUrl('http://192.168.1.2/dav'), isFalse);
    expect(isTlsOrLoopbackUrl('ftp://example.com'), isFalse);
    expect(isTlsOrLoopbackUrl('not a url'), isFalse);
  });
}
