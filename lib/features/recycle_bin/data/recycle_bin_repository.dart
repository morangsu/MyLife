import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../attachments/data/attachment_service.dart';

class RecycleEntry {
  final String type;
  final int id;
  final String title;
  final String subtitle;
  final int deletedAt;

  const RecycleEntry({
    required this.type,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.deletedAt,
  });
}

/// 回收站（§5.8）：统一软删除 30 天；支持恢复 / 彻底删除（清理附属表、embedding、audit，RFC-025）。
class RecycleBinRepository {
  final AppDatabase db;
  final Clock clock;
  final AttachmentService? attachments;

  RecycleBinRepository(this.db, this.clock, {this.attachments});

  Future<List<RecycleEntry>> listAll() async {
    final out = <RecycleEntry>[];
    final cats = await db.select(db.categories).get();
    final catName = {for (final c in cats) c.id: c.name};

    final txns = await (db.select(db.transactions)..where((t) => t.deletedAt.isNotNull())).get();
    for (final t in txns) {
      final title = t.note?.isNotEmpty == true ? t.note! : (t.categoryId != null ? (catName[t.categoryId] ?? '未分类') : '流水');
      out.add(RecycleEntry(
        type: 'transaction',
        id: t.id,
        title: title,
        subtitle: '${_kindLabel(t.kind)} · ${t.localDate}',
        deletedAt: t.deletedAt!,
      ));
    }

    final todos = await (db.select(db.todos)..where((t) => t.deletedAt.isNotNull())).get();
    for (final t in todos) {
      out.add(RecycleEntry(type: 'todo', id: t.id, title: t.title, subtitle: '待办', deletedAt: t.deletedAt!));
    }

    final journals = await (db.select(db.journals)..where((j) => j.deletedAt.isNotNull())).get();
    for (final j in journals) {
      final first = j.content.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '（空白）');
      out.add(RecycleEntry(type: 'journal', id: j.id, title: '${j.localDate} · $first', subtitle: '日记', deletedAt: j.deletedAt!));
    }

    final cards = await (db.select(db.creditCards)..where((c) => c.deletedAt.isNotNull())).get();
    for (final c in cards) {
      out.add(RecycleEntry(
        type: 'credit_card',
        id: c.id,
        title: c.cardNickname?.isNotEmpty == true ? c.cardNickname! : c.bankName,
        subtitle: '信用卡 · 连账单一起进入回收站',
        deletedAt: c.deletedAt!,
      ));
    }

    final bills = await (db.select(db.creditCardBills)..where((b) => b.deletedAt.isNotNull())).get();
    for (final b in bills) {
      out.add(RecycleEntry(
        type: 'credit_card_bill',
        id: b.id,
        title: '${b.statementMonth} 账期 · 到期 ${b.dueDate}',
        subtitle: '信用卡账单',
        deletedAt: b.deletedAt!,
      ));
    }

    final foods = await (db.select(db.foods)..where((f) => f.deletedAt.isNotNull())).get();
    for (final f in foods) {
      out.add(RecycleEntry(type: 'food', id: f.id, title: f.name, subtitle: '自定义食物', deletedAt: f.deletedAt!));
    }
    final atts = await (db.select(db.attachments)..where((a) => a.deletedAt.isNotNull())).get();
    for (final a in atts) {
      final owner = a.ownerType == 'invoice' ? '发票' : '保单';
      out.add(RecycleEntry(type: 'attachment', id: a.id, title: a.fileName, subtitle: '重要附件 · $owner #${a.ownerId}', deletedAt: a.deletedAt!));
    }
    final dietLogs = await (db.select(db.dietLogs)..where((d) => d.deletedAt.isNotNull())).get();
    for (final d in dietLogs) {
      out.add(RecycleEntry(type: 'diet', id: d.id, title: d.foodName, subtitle: '饮食记录 · ${d.localDate}', deletedAt: d.deletedAt!));
    }
    final exerciseLogs = await (db.select(db.exerciseLogs)..where((e) => e.deletedAt.isNotNull())).get();
    for (final e in exerciseLogs) {
      out.add(RecycleEntry(type: 'exercise', id: e.id, title: e.activityName, subtitle: '运动记录 · ${e.localDate} · ${e.durationMin} 分钟', deletedAt: e.deletedAt!));
    }

    out.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return out;
  }

  Future<void> restore(String type, int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      switch (type) {
        case 'transaction':
          await (db.update(db.transactions)..where((t) => t.id.equals(id)))
              .write(TransactionsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'todo':
          await (db.update(db.todos)..where((t) => t.id.equals(id)))
              .write(const TodosCompanion(deletedAt: Value(null)));
        case 'journal':
          final j = await (db.select(db.journals)..where((x) => x.id.equals(id))).getSingleOrNull();
          if (j == null) return;
          final conflict = await (db.select(db.journals)
                ..where((x) => x.localDate.equals(j.localDate) & x.deletedAt.isNull() & x.id.isNotValue(id)))
              .getSingleOrNull();
          if (conflict != null) throw StateError('该日期已有日记，无法恢复（请先处理现有日记）');
          await (db.update(db.journals)..where((x) => x.id.equals(id)))
              .write(const JournalsCompanion(deletedAt: Value(null)));
        case 'credit_card':
          await (db.update(db.creditCards)..where((c) => c.id.equals(id)))
              .write(const CreditCardsCompanion(deletedAt: Value(null)));
        case 'credit_card_bill':
          final b = await (db.select(db.creditCardBills)..where((x) => x.id.equals(id))).getSingleOrNull();
          if (b == null) return;
          final conflict = await (db.select(db.creditCardBills)
                ..where((x) =>
                    x.cardId.equals(b.cardId) &
                    x.statementMonth.equals(b.statementMonth) &
                    x.deletedAt.isNull() &
                    x.id.isNotValue(id)))
              .getSingleOrNull();
          if (conflict != null) throw StateError('该账期已有账单，无法恢复');
          await (db.update(db.creditCardBills)..where((x) => x.id.equals(id)))
              .write(const CreditCardBillsCompanion(deletedAt: Value(null)));
        case 'food':
          await (db.update(db.foods)..where((f) => f.id.equals(id)))
              .write(FoodsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'diet':
          await (db.update(db.dietLogs)..where((d) => d.id.equals(id)))
              .write(DietLogsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'exercise':
          await (db.update(db.exerciseLogs)..where((e) => e.id.equals(id)))
              .write(ExerciseLogsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'attachment':
          await (db.update(db.attachments)..where((a) => a.id.equals(id)))
              .write(AttachmentsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
      }
    });
  }

  /// 彻底删除（需 UI 二次确认）。
  Future<void> purge(String type, int id) async {
    await db.transaction(() async {
      switch (type) {
        case 'transaction':
          await _purgeTransaction(id);
        case 'todo':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('todo') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('todo') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.todos)..where((t) => t.id.equals(id))).go();
        case 'journal':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('journal') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('journal') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.journals)..where((j) => j.id.equals(id))).go();
        case 'credit_card_bill':
          await _purgeBill(id);
        case 'credit_card':
          final bills = await (db.select(db.creditCardBills)..where((b) => b.cardId.equals(id))).get();
          for (final b in bills) {
            await _purgeBill(b.id);
          }
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('credit_card') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.creditCards)..where((c) => c.id.equals(id))).go();
        case 'food':
          await (db.delete(db.foods)..where((f) => f.id.equals(id))).go();
        case 'diet':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('diet') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('diet') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.dietLogs)..where((d) => d.id.equals(id))).go();
        case 'exercise':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('exercise') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('exercise') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.exerciseLogs)..where((e) => e.id.equals(id))).go();
        case 'attachment':
          final row = await (db.select(db.attachments)..where((a) => a.id.equals(id))).getSingleOrNull();
          await (db.delete(db.attachments)..where((a) => a.id.equals(id))).go();
          if (row != null) await attachments?.purgeFileIfUnused(row.localPath);
      }
    });
  }

  Future<int> purgeAll() async {
    final entries = await listAll();
    for (final e in entries) {
      await purge(e.type, e.id);
    }
    return entries.length;
  }

  Future<void> _purgeBill(int id) async {
    await (db.update(db.transactions)..where((t) => t.creditCardBillId.equals(id)))
        .write(const TransactionsCompanion(creditCardBillId: Value(null)));
    await (db.delete(db.aiAuditLogs)
          ..where((a) => a.entityType.equals('credit_card_bill') & a.entityId.equals(id)))
        .go();
    await (db.delete(db.creditCardBills)..where((b) => b.id.equals(id))).go();
  }

  Future<void> _purgeTransaction(int id) async {
    // 断开循环外键（RFC-025）
    await (db.update(db.transactions)..where((t) => t.refundOfId.equals(id)))
        .write(const TransactionsCompanion(refundOfId: Value(null)));
    await (db.update(db.creditCardBills)..where((b) => b.repaymentTxnId.equals(id)))
        .write(const CreditCardBillsCompanion(repaymentTxnId: Value(null)));
    await (db.delete(db.repayableItems)..where((r) => r.transactionId.equals(id))).go();
    await (db.delete(db.usageLogs)..where((u) => u.transactionId.equals(id))).go();
    await (db.delete(db.subscriptions)..where((s) => s.transactionId.equals(id))).go();
    await (db.delete(db.insurances)..where((s) => s.transactionId.equals(id))).go();
    await (db.delete(db.invoices)..where((s) => s.transactionId.equals(id))).go();
    final ownedAtts = await (db.select(db.attachments)..where((a) => a.ownerId.equals(id))).get();
    await (db.delete(db.attachments)..where((a) => a.ownerId.equals(id))).go();
    for (final a in ownedAtts) {
      await attachments?.purgeFileIfUnused(a.localPath);
    }
    await (db.delete(db.embeddings)
          ..where((e) => e.entityType.equals('transaction') & e.entityId.equals(id)))
        .go();
    await (db.delete(db.aiAuditLogs)
          ..where((a) => a.entityType.equals('transaction') & a.entityId.equals(id)))
        .go();
    await (db.delete(db.transactions)..where((t) => t.id.equals(id))).go();
  }

  static String _kindLabel(String kind) {
    switch (kind) {
      case 'income':
        return '收入';
      case 'expense':
        return '支出';
      case 'transfer':
        return '转账';
      default:
        return kind;
    }
  }
}
