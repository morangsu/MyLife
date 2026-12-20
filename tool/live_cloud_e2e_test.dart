import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/security/local_media_cipher.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/attachments/data/attachment_service.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';

void main() {
  test('live cloud sync e2e', () async {
    final env = Platform.environment;
    final provider = env['LIVE_PROVIDER'] ?? 'webdav';
    late final CloudSyncConfig cfg;
    late final String secretKey;
    late final String secret;
    final path = env['LIVE_PATH'] ?? '';
    if (provider == 'webdav') {
      cfg = CloudSyncConfig(enabled: true, provider: 'webdav', webdavUrl: env['LIVE_DAV_URL'] ?? '', webdavPath: path, webdavUsername: env['LIVE_DAV_USER'] ?? '');
      secretKey = CloudSyncStore.webdavPasswordKey;
      secret = env['LIVE_DAV_PASS'] ?? '';
    } else if (provider == 'github') {
      cfg = CloudSyncConfig(enabled: true, provider: 'github', githubRepo: env['LIVE_REPO'] ?? '', githubBranch: env['LIVE_BRANCH'] ?? 'main', githubPath: path);
      secretKey = CloudSyncStore.githubTokenKey;
      secret = env['LIVE_TOKEN'] ?? '';
    } else {
      cfg = CloudSyncConfig(enabled: true, provider: 'gitee', giteeRepo: env['LIVE_REPO'] ?? '', giteeBranch: env['LIVE_BRANCH'] ?? 'master', giteePath: path);
      secretKey = CloudSyncStore.giteeTokenKey;
      secret = env['LIVE_TOKEN'] ?? '';
    }
    expect(secret.isNotEmpty, isTrue, reason: 'missing live credential env');
    final runId = DateTime.now().microsecondsSinceEpoch.toString();
    final clock = FakeClock(DateTime(2026, 12, 20, 10));
    final dbA = AppDatabase.memory();
    final dbB = AppDatabase.memory();
    final docsA = Directory.systemTemp.createTempSync('mylife_live_a_');
    final docsB = Directory.systemTemp.createTempSync('mylife_live_b_');
    final attA = AttachmentService(db: dbA, clock: clock, mediaCipher: LocalMediaCipher(MemoryStringStore()), docsDirProvider: () async => docsA);
    final attB = AttachmentService(db: dbB, clock: clock, mediaCipher: LocalMediaCipher(MemoryStringStore()), docsDirProvider: () async => docsB);
    CloudSyncService makeSvc(AppDatabase db, AttachmentService att, KeyValueStore kv) => CloudSyncService(store: CloudSyncStore(kv), backup: BackupService(db, clock, attachments: att), clientFactory: () => http.Client());
    try {
      final note = 'live-txn-$runId';
      final journalA = 'live-journal-$runId';
      final ledger = LedgerRepository(dbA, clock, TagService(dbA));
      final txnId = await ledger.createTransaction(kind: 'expense', amountCents: 4321, occurredAt: clock.now(), note: note);
      await JournalRepository(dbA, clock, TagService(dbA)).saveForDate(date: '2026-12-20', content: journalA);
      await dbA.customStatement('INSERT INTO invoices (transaction_id, invoice_no, seller, buyer, tax_amount_cents, image_path, image_sha256) VALUES (?,?,?,?,?,?,?)', [txnId, 'LIVE-INV-$runId', 'Live Seller', 'Live Buyer', 123, null, null]);
      final png = Uint8List.fromList([for (var i = 0; i < 128; i++) (i * 7) % 251]);
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 live policy $runId'));
      await attA.addBytes(ownerType: 'invoice', ownerId: txnId, bytes: png, fileName: 'live-image.png', mime: 'image/png');
      await attA.addBytes(ownerType: 'invoice', ownerId: txnId, bytes: pdf, fileName: 'live-policy.pdf', mime: 'application/pdf');

      final kvA = MemoryKeyValueStore();
      final storeA = CloudSyncStore(kvA);
      await storeA.saveConfig(cfg);
      await storeA.writeSecret(secretKey, secret);
      final svcA = makeSvc(dbA, attA, kvA);
      final keyText = await svcA.ensureSyncKey();
      final r1 = await svcA.syncIncremental();
      expect(r1.bootstrapped, isTrue);

      final kvB = MemoryKeyValueStore();
      final storeB = CloudSyncStore(kvB);
      await storeB.saveConfig(cfg);
      await storeB.writeSecret(secretKey, secret);
      final svcB = makeSvc(dbB, attB, kvB);
      await svcB.importSyncKey(keyText);
      final r2 = await svcB.syncIncremental();
      expect(r2.bootstrapped, isFalse);
      final bJournal = (await dbB.select(dbB.journals).get()).single;
      expect(bJournal.content, journalA);
      final bTxn = (await (dbB.select(dbB.transactions)..where((t) => t.note.equals(note))).get()).single;
      final bAtts = await attB.listFor('invoice', bTxn.id);
      expect(bAtts.length, 2);
      expect(await attB.readBytes(bAtts.firstWhere((a) => a.fileName == 'live-image.png')), png);
      expect(await attB.readBytes(bAtts.firstWhere((a) => a.fileName == 'live-policy.pdf')), pdf);

      final journalB = 'live-journal-b-$runId';
      await dbB.customStatement('UPDATE journals SET content = ? WHERE id = ?', [journalB, bJournal.id]);
      final rB2 = await svcB.syncIncremental();
      expect(rB2.uploadedDelta, isTrue);
      final rA2 = await svcA.syncIncremental();
      expect(rA2.appliedOps, greaterThanOrEqualTo(1));
      expect((await dbA.select(dbA.journals).get()).single.content, journalB);

      final aImage = (await attA.listFor('invoice', txnId)).firstWhere((a) => a.fileName == 'live-image.png');
      await attA.softDelete(aImage.id);
      await svcA.syncIncremental();
      await svcB.syncIncremental();
      final bAfter = await attB.listFor('invoice', bTxn.id);
      expect(bAfter.length, 1);
      expect(bAfter.single.fileName, 'live-policy.pdf');
      expect(await attB.readBytes(bAfter.single), pdf);
    } finally {
      await dbA.close();
      await dbB.close();
      for (final d in [docsA, docsB]) {
        try { if (d.existsSync()) d.deleteSync(recursive: true); } catch (_) {}
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}