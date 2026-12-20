import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/security/local_media_cipher.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/attachments/data/attachment_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/recycle_bin/data/recycle_bin_repository.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/settings/data/export_service.dart';

void main() {
  test('附件：旧版加密备份导入恢复文件、Markdown 导出元数据、回收站恢复与彻底删除', () async {
    final docs1 = Directory.systemTemp.createTempSync('mylife_bk1_');
    final docs2 = Directory.systemTemp.createTempSync('mylife_bk2_');
    final dir = Directory.systemTemp.createTempSync('mylife_bkfile_');
    final db1 = AppDatabase.memory();
    final db2 = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final att1 = AttachmentService(db: db1, clock: clock, mediaCipher: LocalMediaCipher(MemoryStringStore()), docsDirProvider: () async => docs1);
    final att2 = AttachmentService(db: db2, clock: clock, mediaCipher: LocalMediaCipher(MemoryStringStore()), docsDirProvider: () async => docs2);
    addTearDown(() async {
      await db1.close();
      await db2.close();
      for (final d in [docs1, docs2, dir]) {
        try { if (d.existsSync()) d.deleteSync(recursive: true); } catch (_) {}
      }
    });
    final ledger = LedgerRepository(db1, clock, TagService(db1));
    final txnId = await ledger.createTransaction(kind: 'expense', amountCents: 1200, occurredAt: clock.now(), note: '发票流水');
    await db1.customStatement('INSERT INTO invoices (transaction_id, invoice_no, seller, buyer, tax_amount_cents, image_path, image_sha256) VALUES (?,?,?,?,?,?,?)', [txnId, 'INV-1', '销售方', '购买方', 100, null, null]);
    final bytes = Uint8List.fromList(List<int>.generate(48, (i) => i + 1));
    final att = await att1.addBytes(ownerType: 'invoice', ownerId: txnId, bytes: bytes, fileName: '发票.png', mime: 'image/png');

    final md = await ExportService(db1, clock, docsDirProvider: () async => docs1).build(ExportFormat.markdown);
    expect(md, contains('## 重要附件'));
    expect(md, contains('发票.png'));

    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 9));
    final backupBytes = await BackupService(db1, clock, attachments: att1).exportEncryptedBytesWithKey(key);
    final file = File('${dir.path}/backup.backup')..writeAsBytesSync(backupBytes);
    final report = await BackupService(db2, clock, attachments: att2).importBackup(file, key: key);
    expect(report, contains('恢复完成'));
    final rows = await db2.select(db2.attachments).get();
    expect(rows.length, 1);
    expect(rows.single.fileName, '发票.png');
    expect(await att2.readBytes(rows.single), bytes);
    final local = File('${docs2.path}/${rows.single.localPath}').readAsBytesSync();
    expect(utf8prefix(local), 'MLFILE1');

    // 合并恢复也包含附件与文件
    final docs3 = Directory.systemTemp.createTempSync('mylife_bk3_');
    final db3 = AppDatabase.memory();
    final att3 = AttachmentService(db: db3, clock: clock, mediaCipher: LocalMediaCipher(MemoryStringStore()), docsDirProvider: () async => docs3);
    try {
      final mergeRep = await BackupService(db3, clock, attachments: att3).mergeBackup(file, key: key);
      expect(mergeRep, contains('1 个附件'));
      final rows3 = await db3.select(db3.attachments).get();
      expect(rows3.length, 1);
      expect(await att3.readBytes(rows3.single), bytes);
    } finally {
      await db3.close();
      try { docs3.deleteSync(recursive: true); } catch (_) {}
    }

    // 回收站恢复/彻底删除
    final recycle = RecycleBinRepository(db1, clock, attachments: att1);
    await att1.softDelete(att.id);
    var entries = await recycle.listAll();
    expect(entries.any((e) => e.type == 'attachment' && e.id == att.id), isTrue);
    await recycle.restore('attachment', att.id);
    entries = await recycle.listAll();
    expect(entries.any((e) => e.type == 'attachment' && e.id == att.id), isFalse);
    await att1.softDelete(att.id);
    await recycle.purge('attachment', att.id);
    expect(await db1.select(db1.attachments).get(), isEmpty);
    expect(File('${docs1.path}/${att.localPath}').existsSync(), isFalse);
  });
}

String utf8prefix(Uint8List b) {
  return String.fromCharCodes(b.sublist(0, 7));
}