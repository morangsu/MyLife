import 'package:flutter/services.dart';

/// 应用锁开启时启用 Android FLAG_SECURE，避免最近任务缩略图与截屏泄露账务/日记内容。
class ScreenSecurity {
  static const MethodChannel _channel = MethodChannel('mylife/security');

  static Future<void> setSecure(bool enabled) async {
    try {
      await _channel.invokeMethod('setSecureFlag', {'enabled': enabled});
    } catch (_) {}
  }
}
