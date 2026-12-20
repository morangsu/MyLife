import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Android 原生 PdfRenderer 通道：按页渲染为 PNG 字节（应用内内存展示/OCR），不产生持久明文文件。
class PdfRenderService {
  static const MethodChannel channel = MethodChannel('mylife/pdf_render');
  const PdfRenderService();

  Future<int> pageCount(String path) async {
    final n = await channel.invokeMethod<int>('pageCount', {'path': path});
    return n ?? 0;
  }

  /// 读取电子 PDF 文本层（最多 maxPages 页）；扫描件或无文本层返回空串。
  Future<String> extractText(String path, {int maxPages = 5}) async {
    try {
      final text = await channel.invokeMethod<String>('extractText', {'path': path, 'maxPages': maxPages});
      return text ?? '';
    } on MissingPluginException {
      return '';
    } on PlatformException {
      return '';
    }
  }

  Future<Uint8List> renderPage(String path, {int page = 0, double scale = 1.6}) async {
    final bytes = await channel.invokeMethod<Uint8List>('renderPage', {'path': path, 'page': page, 'scale': scale});
    return bytes ?? Uint8List(0);
  }
}