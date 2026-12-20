import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../ledger/data/ledger_repository.dart';

class InsuranceView {
  final int transactionId;
  final String? policyNo;
  final String? insurer;
  final int? coverageAmountCents;
  final String? coverageStart;
  final String? coverageEnd;
  final int amountCents;
  final String localDate;
  final int? categoryId;
  final String tagsJson;
  final String? note;

  const InsuranceView({
    required this.transactionId,
    required this.policyNo,
    required this.insurer,
    required this.coverageAmountCents,
    required this.coverageStart,
    required this.coverageEnd,
    required this.amountCents,
    required this.localDate,
    required this.categoryId,
    required this.tagsJson,
    required this.note,
  });

  String get name {
    if (insurer != null && insurer!.isNotEmpty) return insurer!;
    if (note != null && note!.isNotEmpty) return note!;
    return '保险';
  }
}

/// 保险子类型（§5.1 / §5.2）：1:1 附属表挂在一条 expense/subtype=insurance 流水上，不复制金额。
class InsuranceRepository {
  final AppDatabase db;
  final Clock clock;
  final LedgerRepository ledger;

  InsuranceRepository({required this.db, required this.clock, required this.ledger});

  Stream<List<InsuranceView>> watchAll() {
    final stream = db.customSelect(
      '''
      SELECT i.transaction_id, i.policy_no, i.insurer, i.coverage_amount_cents,
             i.coverage_start, i.coverage_end,
             t.amount_cents, t.local_date, t.category_id, t.tags_json, t.note
      FROM insurances i
      JOIN transactions t ON t.id = i.transaction_id
      WHERE t.deleted_at IS NULL
      ORDER BY i.transaction_id DESC
      ''',
      readsFrom: {db.insurances, db.transactions},
    );
    return stream.watch().map((rows) => [
          for (final r in rows)
            InsuranceView(
              transactionId: r.read<int>('transaction_id'),
              policyNo: r.readNullable<String>('policy_no'),
              insurer: r.readNullable<String>('insurer'),
              coverageAmountCents: r.readNullable<int>('coverage_amount_cents'),
              coverageStart: r.readNullable<String>('coverage_start'),
              coverageEnd: r.readNullable<String>('coverage_end'),
              amountCents: r.read<int>('amount_cents'),
              localDate: r.read<String>('local_date'),
              categoryId: r.readNullable<int>('category_id'),
              tagsJson: r.read<String>('tags_json'),
              note: r.readNullable<String>('note'),
            ),
        ]);
  }

  static final RegExp _dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// 新建保险：写 expense/subtype=insurance 流水 + insurances 附属行。
  Future<int> create({
    required int amountCents,
    String? insurer,
    String? policyNo,
    int? coverageAmountCents,
    String? coverageStart,
    String? coverageEnd,
    DateTime? occurredAt,
    String? note,
    int? categoryId,
    List<String> tags = const [],
  }) async {
    if (amountCents <= 0) throw ArgumentError('金额必须大于 0');
    Money.cents(amountCents);
    if (coverageAmountCents != null) {
      if (coverageAmountCents <= 0) throw ArgumentError('保额必须大于 0');
      Money.cents(coverageAmountCents);
    }
    if (coverageStart != null && !_dateRe.hasMatch(coverageStart)) throw ArgumentError('保障开始日期格式应为 YYYY-MM-DD');
    if (coverageEnd != null && !_dateRe.hasMatch(coverageEnd)) throw ArgumentError('保障结束日期格式应为 YYYY-MM-DD');
    if (coverageStart != null && coverageEnd != null && coverageStart.compareTo(coverageEnd) > 0) {
      throw ArgumentError('保障结束日期不能早于开始日期');
    }
    return db.transaction(() async {
      final txnId = await ledger.createTransaction(
        kind: 'expense',
        subtype: 'insurance',
        amountCents: amountCents,
        occurredAt: occurredAt ?? clock.now(),
        categoryId: categoryId,
        tags: tags,
        note: note,
      );
      await db.into(db.insurances).insert(InsurancesCompanion.insert(
            transactionId: Value(txnId),
            policyNo: Value(policyNo?.trim().isEmpty == true ? null : policyNo?.trim()),
            insurer: Value(insurer?.trim().isEmpty == true ? null : insurer?.trim()),
            coverageAmountCents: Value(coverageAmountCents),
            coverageStart: Value(coverageStart),
            coverageEnd: Value(coverageEnd),
          ));
      return txnId;
    });
  }

  /// 仅更新传入的非空字段（未传字段保持不变；用于 OCR/PDF 识别结果确认写入）。
  Future<void> update(int transactionId, {String? policyNo, String? insurer, int? coverageAmountCents, String? coverageStart, String? coverageEnd}) async {
    if (coverageAmountCents != null) {
      if (coverageAmountCents <= 0) throw ArgumentError('保额必须大于 0');
      Money.cents(coverageAmountCents);
    }
    if (coverageStart != null && !_dateRe.hasMatch(coverageStart)) throw ArgumentError('保障开始日期格式应为 YYYY-MM-DD');
    if (coverageEnd != null && !_dateRe.hasMatch(coverageEnd)) throw ArgumentError('保障结束日期格式应为 YYYY-MM-DD');
    final comp = InsurancesCompanion(
      policyNo: policyNo == null ? const Value.absent() : Value(policyNo.trim().isEmpty ? null : policyNo.trim()),
      insurer: insurer == null ? const Value.absent() : Value(insurer.trim().isEmpty ? null : insurer.trim()),
      coverageAmountCents: coverageAmountCents == null ? const Value.absent() : Value(coverageAmountCents),
      coverageStart: coverageStart == null ? const Value.absent() : Value(coverageStart),
      coverageEnd: coverageEnd == null ? const Value.absent() : Value(coverageEnd),
    );
    final rows = await (db.update(db.insurances)..where((i) => i.transactionId.equals(transactionId))).write(comp);
    if (rows == 0) throw StateError('保单不存在');
  }

  /// 删除（软删进入回收站；附属表保留）。
  Future<void> remove(int transactionId) async {
    await ledger.softDeleteTransaction(transactionId);
  }

  static List<String> decodeTags(String json) {
    try {
      final d = jsonDecode(json);
      if (d is List) return [for (final e in d) e.toString()];
    } catch (_) {}
    return const [];
  }
}
