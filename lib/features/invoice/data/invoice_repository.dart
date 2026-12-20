import 'package:drift/drift.dart';

import '../../../core/database/database.dart';
import '../../ledger/data/ledger_repository.dart';

class InvoiceView {
  final int transactionId;
  final String? invoiceNo;
  final String? seller;
  final String? buyer;
  final int? taxAmountCents;
  final String? imagePath;
  final int amountCents;
  final String localDate;
  final String? note;

  const InvoiceView({
    required this.transactionId,
    required this.invoiceNo,
    required this.seller,
    required this.buyer,
    required this.taxAmountCents,
    required this.imagePath,
    required this.amountCents,
    required this.localDate,
    required this.note,
  });

  String get title {
    if (seller != null && seller!.isNotEmpty) return seller!;
    if (invoiceNo != null && invoiceNo!.isNotEmpty) return invoiceNo!;
    return '发票';
  }
}

/// 发票管理：invoices 与 transactions 1:1（金额/日期取自流水，不复制）；删除=软删流水进回收站。
class InvoiceRepository {
  final AppDatabase db;
  final LedgerRepository ledger;
  InvoiceRepository({required this.db, required this.ledger});

  static InvoiceView _map(QueryRow r) => InvoiceView(
        transactionId: r.read<int>('transaction_id'),
        invoiceNo: r.readNullable<String>('invoice_no'),
        seller: r.readNullable<String>('seller'),
        buyer: r.readNullable<String>('buyer'),
        taxAmountCents: r.readNullable<int>('tax_amount_cents'),
        imagePath: r.readNullable<String>('image_path'),
        amountCents: r.read<int>('amount_cents'),
        localDate: r.read<String>('local_date'),
        note: r.readNullable<String>('note'),
      );

  static const String _selectCols = '''
      SELECT i.transaction_id, i.invoice_no, i.seller, i.buyer, i.tax_amount_cents, i.image_path,
             t.amount_cents, t.local_date, t.note
      FROM invoices i
      JOIN transactions t ON t.id = i.transaction_id
      WHERE t.deleted_at IS NULL
      ORDER BY i.transaction_id DESC
  ''';

  Stream<List<InvoiceView>> watchAll() {
    final stream = db.customSelect(_selectCols, readsFrom: {db.invoices, db.transactions});
    return stream.watch().map((rows) => [for (final r in rows) _map(r)]);
  }

  Future<InvoiceView?> getByTransaction(int transactionId) async {
    final rows = await db.customSelect(
      '''
      SELECT i.transaction_id, i.invoice_no, i.seller, i.buyer, i.tax_amount_cents, i.image_path,
             t.amount_cents, t.local_date, t.note
      FROM invoices i
      JOIN transactions t ON t.id = i.transaction_id
      WHERE i.transaction_id = ? AND t.deleted_at IS NULL
      ''',
      variables: [Variable<int>(transactionId)],
      readsFrom: {db.invoices, db.transactions},
    ).get();
    if (rows.isEmpty) return null;
    return _map(rows.first);
  }

  /// 修改发票信息（发票号/销售方/购买方/税额/图片路径；空串按 null 存）。
  Future<void> update(
    int transactionId, {
    String? invoiceNo,
    String? seller,
    String? buyer,
    int? taxAmountCents,
    String? imagePath,
    bool clearTax = false,
  }) async {
    if (taxAmountCents != null && taxAmountCents < 0) throw ArgumentError('税额不能为负');
    final rows = await (db.update(db.invoices)..where((i) => i.transactionId.equals(transactionId))).write(
      InvoicesCompanion(
        invoiceNo: Value(_clean(invoiceNo)),
        seller: Value(_clean(seller)),
        buyer: Value(_clean(buyer)),
        taxAmountCents: clearTax ? const Value(null) : Value(taxAmountCents),
        imagePath: Value(_clean(imagePath)),
      ),
    );
    if (rows == 0) throw StateError('发票不存在');
  }

  /// 删除（软删对应流水，进入回收站；invoices 附属行保留）。
  Future<void> remove(int transactionId) => ledger.softDeleteTransaction(transactionId);

  static String? _clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
