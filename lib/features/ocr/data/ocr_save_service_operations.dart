part of 'ocr_save_service.dart';

/// OCR 保存服务：文件哈希、查重、图片存储与票据落库（从主文件拆出）。
extension OcrSaveOperations on OcrSaveService {
  Future<String?> fileSha256Impl(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      final f = File(path);
      if (!await f.exists()) return null;
      return sha256.convert(await f.readAsBytes()).toString();
    } catch (_) {
      return null;
    }
  }

  Future<List<DuplicateCandidate>> findDuplicatesImpl({
    required int amountCents,
    required String localDate,
    String? merchant,
    String? invoiceNo,
    String? imagePath,
    String? imageSha256,
  }) async {
    final hash = imageSha256 ?? await fileSha256(imagePath);
    final normMerchant = OcrSaveService.normalizeMerchant(merchant);
    final normInvoice = (invoiceNo ?? '').trim().toLowerCase();

    // 活跃支出候选：同金额 + 同日期；再并入「发票号相同」或「图片哈希相同」的活跃支出。
    final sameAmountDate = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.kind.equals('expense') &
              t.amountCents.equals(amountCents) &
              t.localDate.equals(localDate)))
        .get();
    final invoiceRows = await db.select(db.invoices).get();
    final invByTxn = <int, Invoice>{for (final i in invoiceRows) i.transactionId: i};
    final extraIds = <int>{};
    for (final i in invoiceRows) {
      if (normInvoice.isNotEmpty && (i.invoiceNo ?? '').trim().toLowerCase() == normInvoice) {
        extraIds.add(i.transactionId);
      }
      if (hash != null && hash.isNotEmpty && i.imageSha256 == hash) {
        extraIds.add(i.transactionId);
      }
    }
    final candidates = <int, Transaction>{for (final t in sameAmountDate) t.id: t};
    if (extraIds.isNotEmpty) {
      final extras = await (db.select(db.transactions)
            ..where((t) => t.deletedAt.isNull() & t.kind.equals('expense') & t.id.isIn(extraIds)))
          .get();
      for (final t in extras) {
        candidates[t.id] = t;
      }
    }

    final out = <DuplicateCandidate>[];
    for (final t in candidates.values) {
      final inv = invByTxn[t.id];
      String? reason;
      if (hash != null && hash.isNotEmpty && inv?.imageSha256 == hash) {
        reason = '同一张票据图片';
      } else if (normInvoice.isNotEmpty && (inv?.invoiceNo ?? '').trim().toLowerCase() == normInvoice) {
        reason = '发票号相同';
      } else if (normMerchant != null) {
        final candSeller = OcrSaveService.normalizeMerchant(inv?.seller) ?? OcrSaveService.normalizeMerchant(t.note);
        if (candSeller != null && candSeller == normMerchant) reason = '商户 + 金额 + 日期相同';
      } else if (normInvoice.isEmpty) {
        if (t.amountCents == amountCents && t.localDate == localDate) reason = '金额 + 日期相同';
      }
      if (reason == null) continue;
      out.add(DuplicateCandidate(
        id: t.id,
        title: t.note?.isNotEmpty == true ? t.note! : '支出',
        amountCents: t.amountCents,
        localDate: t.localDate,
        reason: reason,
      ));
    }
    return out;
  }

  Future<Directory> docsDirImpl() async => docsDirProvider != null ? docsDirProvider!() : getApplicationDocumentsDirectory();

  Future<String?> storeImageImpl(String? sourcePath) async {
    if (sourcePath == null || sourcePath.isEmpty) return null;
    try {
      final base = await _docsDir();
      final dir = Directory('${base.path}/images');
      if (!await dir.exists()) await dir.create(recursive: true);
      final ext = sourcePath.lastIndexOf('.') > sourcePath.lastIndexOf('/')
          ? sourcePath.substring(sourcePath.lastIndexOf('.'))
          : '.jpg';
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final encrypted = await mediaCipher.encryptBytes(await source.readAsBytes());
      final name = 'ocr_${clock.now().millisecondsSinceEpoch}$ext.enc';
      await File('${dir.path}/$name').writeAsBytes(encrypted, flush: true);
      return 'images/$name'; // 加密后的 App 私有相对路径（§10.1）
    } catch (_) {
      return null;
    }
  }

  Future<int> saveReceiptImpl({
    required int amountCents,
    required String localDate,
    String? merchant,
    String? invoiceNo,
    String? imageSourcePath,
    int? categoryId,
  }) async {
    final d = parseLocalDate(localDate);
    final occurredAt = DateTime(d.year, d.month, d.day, 12);
    final imageSha256 = await fileSha256(imageSourcePath);
    final imagePath = await _storeImage(imageSourcePath);
    final hasInvoice = invoiceNo != null && invoiceNo.trim().isNotEmpty;
    final id = await ledger.createTransaction(
      kind: 'expense',
      subtype: hasInvoice ? 'invoice' : 'plain',
      amountCents: amountCents,
      occurredAt: occurredAt,
      categoryId: categoryId,
      note: merchant,
      source: 'ocr',
    );
    if (hasInvoice || imagePath != null || imageSha256 != null) {
      await db.into(db.invoices).insert(InvoicesCompanion.insert(
            transactionId: Value(id),
            invoiceNo: Value(hasInvoice ? invoiceNo.trim() : null),
            seller: Value(merchant),
            imagePath: Value(imagePath),
            imageSha256: Value(imageSha256),
          ));
    }
    return id;
  }
}
