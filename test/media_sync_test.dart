import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/security/local_media_cipher.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/attachments/data/attachment_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/backup_crypto.dart';
import 'package:my_life/features/settings/data/cloud_object_storage.dart';
import 'package:my_life/features/sync/data/incremental_sync_engine.dart';
import 'package:my_life/features/sync/data/sync_media_service.dart';

class _MemStorage extends CloudObjectStorage {
  final Map<String, Uint8List> objects = {};
  final List<String> writes = [];
  @override
  Future<Uint8List?> readObject(String name) async {
    final b = objects[name];
    return b == null ? null : Uint8List.fromList(b);
  }
  final List<String> deletes = [];
  @override
  Future<void> writeObject(String name, Uint8List bytes) async {
    writes.add(name);
    objects[name] = Uint8List.fromList(bytes);
  }
  @override
  Future<bool> deleteObject(String name) async {
    deletes.add(name);
    return objects.remove(name) != null;
  }
}

final _key = Uint8List.fromList(List<int>.generate(32, (i) => i + 7));

class _Fixture {
  final AppDatabase db;
  final Directory docs;
  final AttachmentService attachments;
  final IncrementalSyncEngine engine;
  final FakeClock clock;
  _Fixture(this.db, this.docs, this.attachments, this.engine, this.clock);
}

Future<_Fixture> _fixture(_MemStorage storage, String device, {FakeClock? clock}) async {
  final c = clock ?? FakeClock(DateTime(2026, 12, 19, 12));
  final db = AppDatabase.memory();
  final docs = Directory.systemTemp.createTempSync('mylife_media_${device}_');
  final attachments = AttachmentService(
    db: db,
    clock: c,
    mediaCipher: LocalMediaCipher(MemoryStringStore()),
    docsDirProvider: () async => docs,
  );
  final engine = IncrementalSyncEngine(db: db, clock: c, storage: storage, syncKey: _key, deviceIdOverride: device);
  return _Fixture(db, docs, attachments, engine, c);
}

Future<void> _dispose(_Fixture f) async {
  await f.db.close();
  try {
    if (f.docs.existsSync()) f.docs.deleteSync(recursive: true);
  } catch (_) {}
}

void main() {
  test('本地附件：加密落盘、去重、PDF/图片读取与软删恢复', () async {
    final f = await _fixture(_MemStorage(), 'local');
    try {
      final png = Uint8List.fromList(utf8.encode('fake-png-content-123'));
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 policy content'));
      final a = await f.attachments.addBytes(ownerType: 'invoice', ownerId: 1, bytes: png, fileName: '发票.png', mime: 'image/png');
      expect(a.sha256, crypto.sha256.convert(png).toString());
      final rawLocal = File('${f.docs.path}/${a.localPath}').readAsBytesSync();
      expect(rawLocal, isNot(png), reason: '本地落盘必须加密');
      expect(utf8.decode(rawLocal.sublist(0, 7)), 'MLFILE1');
      expect(await f.attachments.readBytes(a), png);
      expect(await f.attachments.fileExists(a.localPath), isTrue);
      final dup = await f.attachments.addBytes(ownerType: 'invoice', ownerId: 1, bytes: png, fileName: '发票.png', mime: 'image/png');
      expect(dup.id, a.id);
      final pdfA = await f.attachments.addBytes(ownerType: 'invoice', ownerId: 1, bytes: pdf, fileName: '发票.pdf', mime: 'application/pdf');
      expect((await f.attachments.listFor('invoice', 1)).length, 2);
      expect(await f.attachments.readBytes(pdfA), pdf);
      final preview = await f.attachments.writePreview(pdfA);
      expect(File(preview).readAsBytesSync(), pdf);
      await f.attachments.cleanupPreviews();
      expect(Directory('${f.docs.path}/preview').listSync(), isEmpty, reason: '启动清理预览明文');
      await f.attachments.softDelete(a.id);
      final active = await f.attachments.listFor('invoice', 1);
      expect(active.map((e) => e.fileName), ['发票.pdf']);
      await f.attachments.restore(a.id);
      expect((await f.attachments.listFor('invoice', 1)).length, 2);
    } finally {
      await _dispose(f);
    }
  });

  test('媒体同步：仅发票/保单附件上传；跨设备下载加密落地；删除墓碑传播；重复同步幂等', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = await _fixture(storage, 'device-a', clock: clock);
    final b = await _fixture(storage, 'device-b', clock: clock);
    try {
      final ledger = LedgerRepository(a.db, clock, TagService(a.db));
      final invTxn = await ledger.createTransaction(kind: 'expense', amountCents: 1200, occurredAt: clock.now(), note: '发票流水');
      final insTxn = await ledger.createTransaction(kind: 'expense', amountCents: 3600, occurredAt: clock.now(), note: '保单流水');
      await a.db.customStatement(
        'INSERT INTO invoices (transaction_id, invoice_no, seller, buyer, tax_amount_cents, image_path, image_sha256) VALUES (?,?,?,?,?,?,?)',
        [invTxn, 'INV-1', '销售方', '购买方', 100, null, null],
      );
      await a.db.customStatement(
        'INSERT INTO insurances (transaction_id, policy_no, insurer, coverage_amount_cents, coverage_start, coverage_end) VALUES (?,?,?,?,?,?)',
        [insTxn, 'POL-1', '保险公司', 100000, '2026-01-01', '2026-12-31'],
      );
      await a.engine.sync();
      await b.engine.sync();

      final img = Uint8List.fromList(List<int>.generate(64, (i) => 0x89 ^ i));
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 policy pdf bytes'));
      final invAttachment = await a.attachments.addBytes(ownerType: 'invoice', ownerId: invTxn, bytes: img, fileName: '发票.png', mime: 'image/png');
      final insAttachment = await a.attachments.addBytes(ownerType: 'insurance', ownerId: insTxn, bytes: pdf, fileName: '保单.pdf', mime: 'application/pdf');
      // 未登记为发票/保单附件的无关图片：即使位于 images 目录也不上传
      Directory('${a.docs.path}/images').createSync(recursive: true);
      File('${a.docs.path}/images/unrelated.enc').writeAsBytesSync(Uint8List.fromList(List.filled(32, 9)));

      final mediaA = SyncMediaService(db: a.db, clock: clock, storage: storage, syncKey: _key, attachments: a.attachments);
      final r1 = await mediaA.sync();
      expect(r1.uploadedBlobs, 2);
      expect(r1.uploadedEntries, 2);
      expect(r1.downloadedEntries, 0);
      final shaImg = crypto.sha256.convert(img).toString();
      final shaPdf = crypto.sha256.convert(pdf).toString();
      expect(storage.objects.keys, containsAll(['media-index.bin', 'media/$shaImg.bin', 'media/$shaPdf.bin']));
      expect(storage.objects.keys.where((k) => k.startsWith('media/')).length, 2, reason: '只上传两个重要附件');
      final remoteImg = storage.objects['media/$shaImg.bin']!;
      expect(remoteImg, isNot(img), reason: '远端不得明文');
      expect(BackupCrypto.isEncryptedContainer(remoteImg), isTrue);
      expect(BackupCrypto.isEncryptedContainer(storage.objects['media-index.bin']!), isTrue);
      final r1b = await mediaA.sync();
      expect(r1b.uploadedBlobs, 0);
      expect(r1b.uploadedEntries, 0, reason: '重复同步幂等');

      await b.engine.sync();
      final mediaB = SyncMediaService(db: b.db, clock: clock, storage: storage, syncKey: _key, attachments: b.attachments);
      final r2 = await mediaB.sync();
      expect(r2.downloadedEntries, 2);
      final bInvoices = await (b.db.select(b.db.transactions)..where((t) => t.note.equals('发票流水'))).get();
      final bInsurances = await (b.db.select(b.db.transactions)..where((t) => t.note.equals('保单流水'))).get();
      final bInvAttachment = (await b.attachments.listFor('invoice', bInvoices.single.id)).single;
      final bInsAttachment = (await b.attachments.listFor('insurance', bInsurances.single.id)).single;
      expect(bInvAttachment.fileName, '发票.png');
      expect(await b.attachments.readBytes(bInvAttachment), img);
      expect(bInsAttachment.fileName, '保单.pdf');
      expect(bInsAttachment.mime, 'application/pdf');
      expect(await b.attachments.readBytes(bInsAttachment), pdf);
      final bLocalRaw = File('${b.docs.path}/${bInvAttachment.localPath}').readAsBytesSync();
      expect(utf8.decode(bLocalRaw.sublist(0, 7)), 'MLFILE1');
      expect(bLocalRaw, isNot(img));
      final r2b = await mediaB.sync();
      expect(r2b.downloadedEntries, 0);

      await a.attachments.softDelete(invAttachment.id);
      final r3 = await mediaA.sync();
      expect(r3.uploadedEntries, 1, reason: '删除以墓碑写入索引');
      expect(storage.objects.containsKey('media/$shaImg.bin'), isFalse, reason: '删除后墓碑已入索引，孤立 blob 可回收');
      expect(storage.deletes, contains('media/$shaImg.bin'));
      final r4 = await mediaB.sync();
      expect(r4.appliedDeletes, 1);
      expect(await b.attachments.listFor('invoice', bInvoices.single.id), isEmpty);
      expect((await b.attachments.listFor('insurance', bInsurances.single.id)).length, 1);
      expect(await b.attachments.readBytes(bInsAttachment), pdf);
      expect(insAttachment.ownerType, 'insurance');

      // 墓碑清理：保留期为 0 时同步会清掉远端墓碑与本地已删行/文件，避免无限增长
      final mediaZero = SyncMediaService(db: a.db, clock: clock, storage: storage, syncKey: _key, attachments: a.attachments, tombstoneRetention: Duration.zero);
      await mediaZero.sync();
      final rowsAfter = await a.db.select(a.db.attachments).get();
      expect(rowsAfter.where((e) => e.id == invAttachment.id), isEmpty);
      expect(File('${a.docs.path}/${invAttachment.localPath}').existsSync(), isFalse);
      expect(await a.attachments.listFor('insurance', insTxn), hasLength(1));
    } finally {
      await _dispose(a);
      await _dispose(b);
    }
  });
}