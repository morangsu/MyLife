import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../attachments/data/attachment_service.dart';
part 'recycle_bin_repository_purge.dart';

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

  Future<void> restore(String type, int id) => RecycleBinRepositoryPurge(this).restoreImpl(type, id);

  /// 彻底删除（需 UI 二次确认）。
  Future<void> purge(String type, int id) => RecycleBinRepositoryPurge(this).purgeImpl(type, id);

  Future<int> purgeAll() => RecycleBinRepositoryPurge(this).purgeAllImpl();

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
