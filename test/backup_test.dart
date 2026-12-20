import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/credit/data/credit_repository.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';
import 'package:path/path.dart' as p;

Future<File> _writeZip(Map<String, dynamic> payload) async {
  final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
  final archive = Archive();
  archive.addFile(ArchiveFile('data.json', bytes.length, bytes));
  final zip = ZipEncoder().encode(archive);
  final file = File(p.join(Directory.systemTemp.path, 'mylife_test_${DateTime.now().microsecondsSinceEpoch}.zip'));
  await file.writeAsBytes(zip);
  return file;
}

Future<Map<String, dynamic>> _dumpTables(AppDatabase db) async {
  return {
    'transactions': [for (final r in await db.select(db.transactions).get()) r.toJson()],
    'categories': [for (final r in await db.select(db.categories).get()) r.toJson()],
    'repayable_items': [for (final r in await db.select(db.repayableItems).get()) r.toJson()],
    'usage_logs': [for (final r in await db.select(db.usageLogs).get()) r.toJson()],
    'subscriptions': [for (final r in await db.select(db.subscriptions).get()) r.toJson()],
    'insurances': [for (final r in await db.select(db.insurances).get()) r.toJson()],
    'invoices': [for (final r in await db.select(db.invoices).get()) r.toJson()],
    'credit_cards': [for (final r in await db.select(db.creditCards).get()) r.toJson()],
    'credit_card_bills': [for (final r in await db.select(db.creditCardBills).get()) r.toJson()],
    'budgets': [for (final r in await db.select(db.budgets).get()) r.toJson()],
    'budget_alerts': [for (final r in await db.select(db.budgetAlerts).get()) r.toJson()],
    'todos': [for (final r in await db.select(db.todos).get()) r.toJson()],
    'journals': [for (final r in await db.select(db.journals).get()) r.toJson()],
    'tags': [for (final r in await db.select(db.tags).get()) r.toJson()],
    'embeddings': [for (final r in await db.select(db.embeddings).get()) r.toJson()],
    'ai_audit_logs': [for (final r in await db.select(db.aiAuditLogs).get()) r.toJson()],
    'sync_state': [for (final r in await db.select(db.syncStates).get()) r.toJson()],
  };
}

void main() {
  test('备份恢复两阶段：循环外键（还款↔账单）与退款关联正确重映射', () async {
    final source = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final tags = TagService(source);
    final ledger = LedgerRepository(source, clock, tags);
    final credit = CreditRepository(source, clock);
    final todo = TodoRepository(source, clock, tags);
    final journal = JournalRepository(source, clock, tags);

    final catId = await ledger.addCategory('餐饮');
    final expId = await ledger.createTransaction(kind: 'expense', amountCents: 5000, occurredAt: clock.now(), categoryId: catId, tags: ['日常']);
    await ledger.createRefund(originalId: expId, amountCents: 1000, occurredAt: clock.now());
    final cardId = await credit.createCard(bankName: '招商银行', nickname: '招行', last4: '3821', billingDay: 5, dueDay: 25);
    final bill = (await credit.ensureBillForMonth(cardId, '2026-12'))!;
    await credit.updateBill(id: bill.id, amountCents: 20000);
    await credit.payBill(billId: bill.id, amountCents: 20000, occurredAt: clock.now());
    await todo.create(title: '交水电费', dueAt: DateTime(2026, 12, 20, 9), tags: ['生活']);
    await journal.saveForDate(date: '2026-12-18', content: '今天记账了', tags: ['日常']);
    await ledger.upsertBudget(month: '2026-12', categoryId: catId, limitCents: 10000);

    final payload = {
      'schema_version': 1,
      'tables': await _dumpTables(source),
    };
    final file = await _writeZip(payload);

    final target = AppDatabase.memory();
    final backup = BackupService(target, clock);
    final report = await backup.importBackup(file);
    expect(report, contains('恢复完成'));

    final cats = await target.select(target.categories).get();
    final txns = await target.select(target.transactions).get();
    final bills = await target.select(target.creditCardBills).get();
    final cards = await target.select(target.creditCards).get();
    final todos = await target.select(target.todos).get();
    final journals = await target.select(target.journals).get();
    final budgets = await target.select(target.budgets).get();
    expect(cats, hasLength(1));
    expect(txns, hasLength(3)); // expense + refund + repayment transfer
    expect(bills, hasLength(1));
    expect(cards, hasLength(1));
    expect(todos, hasLength(1));
    expect(journals, hasLength(1));
    expect(budgets, hasLength(1));

    final newExp = txns.firstWhere((t) => t.kind == 'expense');
    final newRefund = txns.firstWhere((t) => t.refundOfId != null);
    final newPay = txns.firstWhere((t) => t.kind == 'transfer');
    expect(newExp.categoryId, cats.first.id);
    expect(newRefund.refundOfId, newExp.id);
    expect(newRefund.kind, 'income');
    expect(newPay.creditCardBillId, bills.first.id);
    expect(bills.first.cardId, cards.first.id);
    expect(bills.first.repaymentTxnId, newPay.id);
    expect(bills.first.status, 'paid');
    expect(budgets.first.categoryId, cats.first.id);
    expect(todos.first.title, '交水电费');
    expect(journals.first.content, '今天记账了');

    await source.close();
    await target.close();
    await file.delete();
  });

  test('schema_version 高于当前拒绝', () async {
    final file = await _writeZip({'schema_version': 4, 'tables': {}});
    final target = AppDatabase.memory();
    final backup = BackupService(target, FakeClock(DateTime(2026, 12, 18)));
    await expectLater(backup.importBackup(file), throwsFormatException);
    await target.close();
    await file.delete();
  });

  test('缺少 data.json 拒绝', () async {
    final archive = Archive();
    final bytes = Uint8List.fromList(utf8.encode('x'));
    archive.addFile(ArchiveFile('other.txt', bytes.length, bytes));
    final zip = ZipEncoder().encode(archive);
    final file = File(p.join(Directory.systemTemp.path, 'mylife_test_bad_${DateTime.now().microsecondsSinceEpoch}.zip'));
    await file.writeAsBytes(zip);
    final target = AppDatabase.memory();
    final backup = BackupService(target, FakeClock(DateTime(2026, 12, 18)));
    await expectLater(backup.importBackup(file), throwsFormatException);
    await target.close();
    await file.delete();
  });
}
