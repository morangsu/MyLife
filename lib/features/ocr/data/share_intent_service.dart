import 'package:flutter/services.dart';

/// Android 系统分享（ACTION_SEND image/*）接收：原生侧把图片复制到 cache 后回传本地路径。
class ShareIntentService {
  static const MethodChannel _channel = MethodChannel('mylife/share');
  bool _listening = false;

  /// 冷启动时取出分享进来的图片路径（消费一次）。
  Future<String?> takeInitialImage() async {
    try {
      final path = await _channel.invokeMethod<String>('getInitialSharedImage');
      return (path != null && path.isNotEmpty) ? path : null;
    } catch (_) {
      return null;
    }
  }

  /// 热启动/已在前台时接收新的分享图片。
  void listen(void Function(String path) onImage) {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedImage' && call.arguments is String) {
        final path = call.arguments as String;
        if (path.isNotEmpty) onImage(path);
      }
      return null;
    });
  }
}
