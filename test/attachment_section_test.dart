import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/security/local_media_cipher.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/attachments/data/attachment_service.dart';
import 'package:my_life/features/attachments/presentation/attachment_section.dart';
import 'package:my_life/features/attachments/presentation/pdf_preview_dialog.dart';
import 'package:my_life/features/ocr/data/ocr_result.dart';

void main() {
  testWidgets('附件区：图片附件在应用内解密预览，不调用系统打开', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('mylife_attach_widget_');
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final attachments = AttachmentService(
      db: db,
      clock: clock,
      mediaCipher: LocalMediaCipher(MemoryStringStore()),
      docsDirProvider: () async => temp,
    );
    final s = AppServices(
      db: db,
      clock: clock,
      aiStore: MemoryKeyValueStore(),
      syncStore: MemoryKeyValueStore(),
      attachmentService: attachments,
    );
    addTearDown(() async {
      await s.dispose();
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    await tester.runAsync(() async {
      await attachments.addBytes(ownerType: 'invoice', ownerId: 1, bytes: Uint8List.fromList(png), fileName: '发票.png', mime: 'image/png');
    });
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: AttachmentSection(ownerType: 'invoice', ownerId: 1))),
      ),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('重要附件（图片 / PDF）'), findsOneWidget);
    expect(find.textContaining('发票.png'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('打开'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.textContaining('不保存明文预览'), findsOneWidget);
    expect(Directory('${temp.path}/preview').existsSync(), isFalse, reason: '图片预览不生成明文临时文件');
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('PDF 附件：应用内渲染翻页，关闭后删除预览临时文件', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('mylife_pdf_widget_');
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final attachments = AttachmentService(
      db: db,
      clock: clock,
      mediaCipher: LocalMediaCipher(MemoryStringStore()),
      docsDirProvider: () async => temp,
    );
    final s = AppServices(
      db: db,
      clock: clock,
      aiStore: MemoryKeyValueStore(),
      syncStore: MemoryKeyValueStore(),
      attachmentService: attachments,
    );
    addTearDown(() async {
      await s.dispose();
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final pngBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    await tester.runAsync(() async {
      await attachments.addBytes(
        ownerType: 'invoice',
        ownerId: 1,
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 fake policy')),
        fileName: '保单.pdf',
        mime: 'application/pdf',
      );
    });
    const channel = MethodChannel('mylife/pdf_render');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'pageCount') return 2;
      if (call.method == 'renderPage') {
        calls.add('page${(call.arguments as Map)['page']}');
        return base64Decode(pngBase64);
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: AttachmentSection(ownerType: 'invoice', ownerId: 1))),
      ),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('保单.pdf'), findsOneWidget);
    expect(find.text('识别'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('打开'));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PdfPreviewDialog), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(calls, containsAll(['pageCount', 'renderPage', 'page0']));
    await tester.runAsync(() async {
      await tester.tap(find.text('下一页'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);
    expect(calls, contains('page1'));
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
    expect(find.byType(PdfPreviewDialog), findsNothing);
    final previewDir = Directory('${temp.path}/preview');
    expect(previewDir.existsSync() ? previewDir.listSync() : const [], isEmpty, reason: '关闭 PDF 预览后删除临时文件');
  });

  testWidgets('PDF 多页识别：达到完整字段后提前停止并清理临时文件', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('mylife_pdf_ocr_widget_');
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final attachments = AttachmentService(
      db: db,
      clock: clock,
      mediaCipher: LocalMediaCipher(MemoryStringStore()),
      docsDirProvider: () async => temp,
    );
    final s = AppServices(
      db: db,
      clock: clock,
      aiStore: MemoryKeyValueStore(),
      syncStore: MemoryKeyValueStore(),
      attachmentService: attachments,
    );
    addTearDown(() async {
      await s.dispose();
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final pngBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    await tester.runAsync(() async {
      await attachments.addBytes(
        ownerType: 'invoice',
        ownerId: 1,
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 fake policy')),
        fileName: '多页发票.pdf',
        mime: 'application/pdf',
      );
    });
    const channel = MethodChannel('mylife/pdf_render');
    final renderedPages = <int>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pageCount') return 3;
      if (call.method == 'renderPage') {
        final page = (call.arguments as Map)['page'] as int;
        renderedPages.add(page);
        return base64Decode(pngBase64);
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final ocrPages = <int>[];
    Future<OcrResult> fakeOcr(String path) async {
      final marker = path.lastIndexOf('_p');
      final end = path.lastIndexOf('.png');
      final idx = marker < 0 || end < 0 ? 0 : int.tryParse(path.substring(marker + 2, end)) ?? 0;
      ocrPages.add(idx);
      final text = idx == 0
          ? '附件封面，无业务字段'
          : idx == 1
              ? '''电子发票（普通发票）
发票号码：24312000000123456789
购买方信息
名称：上海星河科技有限公司
销售方信息
名称：北京云帆商贸有限公司
合计
¥100.00
¥13.00'''
              : '第三页不应被识别';
      return OcrResult(
        blocks: [OcrBlock(text: text, confidence: 0.95, left: 0, top: 0, right: 10, bottom: 10)],
        outcome: OcrOutcome.success,
        elapsedMs: 1,
      );
    }
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: AttachmentSection(ownerType: 'invoice', ownerId: 1, recognizer: fakeOcr))),
      ),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      await tester.tap(find.text('识别'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('识别结果 · 多页发票.pdf'), findsOneWidget);
    expect(find.textContaining('识别平均置信度'), findsOneWidget);
    expect(find.textContaining('购买方：上海星河科技有限公司'), findsOneWidget);
    expect(find.textContaining('销售方：北京云帆商贸有限公司'), findsOneWidget);
    expect(find.textContaining('税额：13.00 元'), findsOneWidget);
    expect(find.textContaining('第三页不应被识别'), findsNothing);
    expect(renderedPages, [0, 1]);
    expect(ocrPages, [0, 1]);
    await tester.runAsync(() async {
      await tester.tap(find.text('关闭').first);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final previewDir = Directory('${temp.path}/preview');
    expect(previewDir.existsSync() ? previewDir.listSync() : const [], isEmpty, reason: '识别结束后清理临时 PDF/PNG');
  });

  testWidgets('PDF 识别：显示页码进度并支持取消', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('mylife_pdf_cancel_widget_');
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final attachments = AttachmentService(
      db: db,
      clock: clock,
      mediaCipher: LocalMediaCipher(MemoryStringStore()),
      docsDirProvider: () async => temp,
    );
    final s = AppServices(
      db: db,
      clock: clock,
      aiStore: MemoryKeyValueStore(),
      syncStore: MemoryKeyValueStore(),
      attachmentService: attachments,
    );
    addTearDown(() async {
      await s.dispose();
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final pngBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    await tester.runAsync(() async {
      await attachments.addBytes(
        ownerType: 'invoice',
        ownerId: 1,
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 fake policy')),
        fileName: '慢速发票.pdf',
        mime: 'application/pdf',
      );
    });
    const channel = MethodChannel('mylife/pdf_render');
    final renderedPages = <int>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pageCount') return 2;
      if (call.method == 'renderPage') {
        final page = (call.arguments as Map)['page'] as int;
        renderedPages.add(page);
        return base64Decode(pngBase64);
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final gate = Completer<void>();
    final ocrPages = <int>[];
    Future<OcrResult> slowOcr(String path) async {
      final marker = path.lastIndexOf('_p');
      final end = path.lastIndexOf('.png');
      final idx = marker < 0 || end < 0 ? 0 : int.tryParse(path.substring(marker + 2, end)) ?? 0;
      ocrPages.add(idx);
      await gate.future;
      return OcrResult(
        blocks: const [OcrBlock(text: '封面，无字段', confidence: 0.95, left: 0, top: 0, right: 10, bottom: 10)],
        outcome: OcrOutcome.success,
        elapsedMs: 1,
      );
    }
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: AttachmentSection(ownerType: 'invoice', ownerId: 1, recognizer: slowOcr))),
      ),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      await tester.tap(find.text('识别'));
    });
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('正在识别第 1/2 页').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('正在识别第 1/2 页'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('正在取消…'), findsOneWidget);
    gate.complete();
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('已取消识别'), findsOneWidget);
    expect(renderedPages, [0]);
    expect(ocrPages, [0]);
    final previewDir = Directory('${temp.path}/preview');
    expect(previewDir.existsSync() ? previewDir.listSync() : const [], isEmpty, reason: '取消后清理临时 PDF/PNG');
  });

  testWidgets('图片附件识别：可触发 OCR 并提取发票字段，结束后清理临时预览', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('mylife_image_ocr_widget_');
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final attachments = AttachmentService(
      db: db,
      clock: clock,
      mediaCipher: LocalMediaCipher(MemoryStringStore()),
      docsDirProvider: () async => temp,
    );
    final s = AppServices(
      db: db,
      clock: clock,
      aiStore: MemoryKeyValueStore(),
      syncStore: MemoryKeyValueStore(),
      attachmentService: attachments,
    );
    addTearDown(() async {
      await s.dispose();
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    await tester.runAsync(() async {
      await attachments.addBytes(
        ownerType: 'invoice',
        ownerId: 1,
        bytes: Uint8List.fromList(png),
        fileName: '发票图片.png',
        mime: 'image/png',
      );
    });
    Future<OcrResult> fakeImageOcr(String path) async => OcrResult(
          blocks: const [
            OcrBlock(
              text: '电子发票（普通发票）\n发票号码：24312000000123456789\n购买方信息\n名称：上海星河科技有限公司\n销售方信息\n名称：北京云帆商贸有限公司\n合计\n¥100.00\n¥13.00',
              confidence: 0.5,
              left: 0,
              top: 0,
              right: 10,
              bottom: 10,
            ),
          ],
          outcome: OcrOutcome.success,
          elapsedMs: 1,
        );
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: AttachmentSection(ownerType: 'invoice', ownerId: 1, recognizer: fakeImageOcr))),
      ),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('识别'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('识别'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('识别结果 · 发票图片.png'), findsOneWidget);
    expect(find.textContaining('识别置信度较低'), findsOneWidget);
    expect(find.textContaining('购买方：上海星河科技有限公司'), findsOneWidget);
    expect(find.textContaining('销售方：北京云帆商贸有限公司'), findsOneWidget);
    expect(find.textContaining('税额：13.00 元'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('关闭').first);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final previewDir = Directory('${temp.path}/preview');
    expect(previewDir.existsSync() ? previewDir.listSync() : const [], isEmpty, reason: '图片识别结束后清理临时明文预览');
  });

  testWidgets('PDF 文本层优先：字段完整时不调用页面渲染/OCR', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('mylife_pdf_text_layer_');
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final attachments = AttachmentService(
      db: db,
      clock: clock,
      mediaCipher: LocalMediaCipher(MemoryStringStore()),
      docsDirProvider: () async => temp,
    );
    final s = AppServices(
      db: db,
      clock: clock,
      aiStore: MemoryKeyValueStore(),
      syncStore: MemoryKeyValueStore(),
      attachmentService: attachments,
    );
    addTearDown(() async {
      await s.dispose();
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    await tester.runAsync(() async {
      await attachments.addBytes(
        ownerType: 'invoice',
        ownerId: 1,
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 text layer')),
        fileName: '电子发票.pdf',
        mime: 'application/pdf',
      );
    });
    var ocrCalls = 0;
    var rendererCalls = 0;
    Future<String> fakeText(String path) async => '''电子发票（普通发票）
发票号码：24312000000123456789
购买方信息
名称：上海星河科技有限公司
销售方信息
名称：北京云帆商贸有限公司
合计
¥100.00
¥13.00''';
    Future<OcrResult> failOcr(String path) async {
      ocrCalls++;
      return const OcrResult(blocks: [], outcome: OcrOutcome.failed, elapsedMs: 0, error: 'should not run');
    }
    const channel = MethodChannel('mylife/pdf_render');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'renderPage' || call.method == 'pageCount') rendererCalls++;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: AttachmentSection(ownerType: 'invoice', ownerId: 1, recognizer: failOcr, textExtractor: fakeText))),
      ),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      await tester.tap(find.text('识别'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.textContaining('识别结果 · 电子发票.pdf'), findsOneWidget);
    expect(find.textContaining('购买方：上海星河科技有限公司'), findsOneWidget);
    expect(find.textContaining('销售方：北京云帆商贸有限公司'), findsOneWidget);
    expect(find.textContaining('税额：13.00 元'), findsOneWidget);
    expect(rendererCalls, 0);
    expect(ocrCalls, 0);
    await tester.runAsync(() async {
      await tester.tap(find.text('关闭').first);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final previewDir = Directory('${temp.path}/preview');
    expect(previewDir.existsSync() ? previewDir.listSync() : const [], isEmpty, reason: '文本层识别后清理临时 PDF');
  });
}
