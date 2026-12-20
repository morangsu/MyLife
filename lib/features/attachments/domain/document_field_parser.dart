import 'dart:convert';

import '../../ocr/domain/receipt_parser.dart';
part 'document_field_parser_rules.dart';

/// PDF/图片 OCR 后的发票/保单候选字段（仅作确认前提案，用户在识别结果对话框确认后写入）。
class ExtractedDocFields {
  final String? invoiceNo;
  final String? seller;
  final String? buyer;
  final int? taxAmountCents;
  final String? policyNo;
  final String? insurer;
  final int? coverageAmountCents;
  final String? coverageStart;
  final String? coverageEnd;
  const ExtractedDocFields({this.invoiceNo, this.seller, this.buyer, this.taxAmountCents, this.policyNo, this.insurer, this.coverageAmountCents, this.coverageStart, this.coverageEnd});
  bool get isEmpty => invoiceNo == null && seller == null && buyer == null && taxAmountCents == null && policyNo == null && insurer == null && coverageAmountCents == null && coverageStart == null && coverageEnd == null;
  List<String> linesFor(String ownerType) {
    final out = <String>[];
    if (ownerType == 'invoice') {
      if (invoiceNo != null) out.add('发票号码：$invoiceNo');
      if (seller != null) out.add('销售方：$seller');
      if (buyer != null) out.add('购买方：$buyer');
      if (taxAmountCents != null) out.add('税额：${(taxAmountCents! / 100).toStringAsFixed(2)} 元');
    } else {
      if (policyNo != null) out.add('保单号：$policyNo');
      if (insurer != null) out.add('保险公司：$insurer');
      if (coverageAmountCents != null) out.add('保额：${(coverageAmountCents! / 100).toStringAsFixed(2)} 元');
      if (coverageStart != null || coverageEnd != null) out.add('保障期间：${coverageStart ?? '—'} ~ ${coverageEnd ?? '—'}');
    }
    return out;
  }
}

/// 本地规则字段提取（不联网、不做承诺准确率；失败仅返回能识别的字段）。
class DocumentFieldParser {
  static ExtractedDocFields parse(String ownerType, String text) {
    if (ownerType == 'invoice') return _invoice(text);
    if (ownerType == 'insurance') return _insurance(text);
    return const ExtractedDocFields();
  }

  static ExtractedDocFields _invoice(String text) => _parseInvoiceImpl(text);
  static ExtractedDocFields _insurance(String text) => _parseInsuranceImpl(text);
}
