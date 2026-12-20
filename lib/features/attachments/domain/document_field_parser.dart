import 'dart:convert';

import '../../ocr/domain/receipt_parser.dart';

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
  static final RegExp _date = RegExp(r'([0-9]{4}) *[-/.年] *([0-9]{1,2}) *[-/.月] *([0-9]{1,2}) *日?');

  static ExtractedDocFields parse(String ownerType, String text) {
    if (ownerType == 'invoice') return _invoice(text);
    if (ownerType == 'insurance') return _insurance(text);
    return const ExtractedDocFields();
  }

  static ExtractedDocFields _invoice(String text) {
    final base = ReceiptParser.parse(text);
    final buyer = _partyName(text, '购买方', '购方', '销售方', '销方') ??
        _englishParty(text, 'Buyer|Billed To|Bill To|Customer', 'Seller|Sold By|Vendor|Supplier|Invoice|Date|Subtotal|Total|Tax|Items|Description');
    final explicitSeller = _partyName(text, '销售方', '销方', '购买方', '购方') ??
        _englishParty(text, 'Seller|Sold By|Vendor|Supplier', 'Buyer|Billed To|Bill To|Customer|Invoice|Date|Subtotal|Total|Tax|Items|Description');
    final fallbackMerchant = base.merchant;
    final seller = explicitSeller ??
        (fallbackMerchant != null && RegExp(r'有限公司|公司|商店|超市|餐厅|饭店|咖啡|药房|酒店|商场|便利店|菜市场|面馆|小吃|书店|加油站|Inc|Ltd|LLC|Corp|Corporation|Company|Store|Supermarket|Pharmacy|Hotel|Restaurant|Cafe|Coffee', caseSensitive: false).hasMatch(fallbackMerchant) ? fallbackMerchant : null);
    return ExtractedDocFields(
      invoiceNo: _englishInvoiceNo(text) ?? base.invoiceNo,
      seller: _cleanLabel(seller),
      buyer: _cleanLabel(buyer),
      taxAmountCents: _invoiceTax(text),
    );
  }

  /// 购买方/销售方名称：兼容单行“购买方名称：X”“购买方：X”，
  /// 以及“购买方信息”标题行后另起一行“名称：X”的电子发票排版。
  static String? _partyName(String text, String side, String shortSide, String otherSide, String otherShort) {
    final lines = const LineSplitter().convert(text).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final inlinePatterns = <RegExp>[
      RegExp('(?:$side|$shortSide)名称 *[:：]? *(.+)'),
      RegExp('(?:$side|$shortSide)(?:信息)? *[:：] *(.+)'),
    ];
    for (final re in inlinePatterns) {
      for (final line in lines) {
        final v = _cleanLabel(re.firstMatch(line)?.group(1));
        if (_validParty(v)) return v;
      }
    }
    final otherRe = RegExp('^(?:$otherSide|$otherShort)');
    final boundaryRe = RegExp(r'^(?:项目名称|货物或应税劳务|合计|价税合计|备注|开票人)');
    for (var i = 0; i < lines.length; i++) {
      if (!RegExp('^(?:$side|$shortSide)(?:信息)?\$').hasMatch(lines[i])) continue;
      for (var j = i + 1; j < lines.length && j <= i + 6; j++) {
        final l = lines[j];
        if (otherRe.hasMatch(l) || boundaryRe.hasMatch(l)) break;
        final v = _cleanLabel(RegExp(r'^名称 *[:：]? *(.+)$').firstMatch(l)?.group(1));
        if (_validParty(v)) return v;
      }
    }
    return null;
  }

  static bool _validParty(String? s) {
    if (s == null || s.length < 2 || s.length > 40) return false;
    return !RegExp(r'^(?:信息|名称|纳税人|统一社会信用代码|Information|Name)$', caseSensitive: false).hasMatch(s);
  }

  static String? _englishParty(String text, String labels, String otherLabels) {
    final lines = const LineSplitter().convert(text).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final direct = RegExp('(?:' + labels + ')(?: Name)? *[:：] *(.+)', caseSensitive: false);
    for (final line in lines) {
      final v = _cleanLabel(direct.firstMatch(line)?.group(1));
      if (_validParty(v)) return v;
    }
    final header = RegExp('^(?:' + labels + ')(?: Information)?' + r'$', caseSensitive: false);
    final other = RegExp('^(?:' + otherLabels + ')', caseSensitive: false);
    final nameLine = RegExp('^Name *[:：]? *(.+)', caseSensitive: false);
    for (var i = 0; i < lines.length; i++) {
      if (!header.hasMatch(lines[i])) continue;
      for (var j = i + 1; j < lines.length && j <= i + 6; j++) {
        if (other.hasMatch(lines[j])) break;
        final v = _cleanLabel(nameLine.firstMatch(lines[j])?.group(1));
        if (_validParty(v)) return v;
      }
    }
    return null;
  }

  static String? _englishInvoiceNo(String text) {
    final m = RegExp(r'(?:Invoice|Receipt|Bill)[ ]*(?:No[.]?|Number|#)[ ]*[:：#]?[ ]*([A-Za-z0-9][A-Za-z0-9-]{3,29})', caseSensitive: false).firstMatch(text);
    final v = m?.group(1)?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  /// 税额：优先显式标签；否则从“合计”行/后续两行的金额列（金额、税额）提取，
  /// 最后用“价税合计（小写） - 不含税合计金额”兜底。避免把仅作表头的“税额”行误配。
  static int? _invoiceTax(String text) {
    final explicit = RegExp(r'(?:税额合计|合计税额|Tax Total|Total Tax|Tax Amount) *[:：]? *(?:¥|￥|人民币|RMB|[$])? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(text);
    if (explicit != null) {
      final c = _amountCents(explicit.group(1)!);
      if (c != null) return c;
    }
    final lines = const LineSplitter().convert(text).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    for (final line in lines) {
      final m = RegExp(r'(?:税额|Tax(?: Amount)?) *[:：] *(?:¥|￥|人民币|RMB|[$])? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(line);
      if (m != null) {
        final c = _amountCents(m.group(1)!);
        if (c != null) return c;
      }
    }
    for (var i = 0; i < lines.length; i++) {
      if (!RegExp(r'^合计(?![税金])').hasMatch(lines[i])) continue;
      final vals = <int>[];
      void take(String s) {
        for (final m in RegExp(r'(?:¥|￥)? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)(?![0-9.])').allMatches(s)) {
          final c = _amountCents(m.group(1)!);
          if (c != null) vals.add(c);
        }
      }
      take(lines[i].replaceFirst(RegExp(r'^合计'), ''));
      for (var j = i + 1; j < lines.length && j <= i + 4 && vals.length < 2; j++) {
        final n = lines[j];
        if (RegExp(r'^(?:价税合计|小写|大写|备注|开票人)').hasMatch(n) || !RegExp(r'^[ ¥￥0-9,.]+$').hasMatch(n)) break;
        take(n);
      }
      if (vals.length >= 2) return vals[1];
    }
    int? total;
    for (var i = 0; i < lines.length && total == null; i++) {
      if (!lines[i].contains('价税合计')) continue;
      final block = lines.sublist(i, i + 3 > lines.length ? lines.length : i + 3).join(' ');
      final tm = RegExp(r'(?:[（(]小写[)）]|[¥￥]) *([0-9][0-9,]*(?:[.][0-9]{1,2})?)').firstMatch(block);
      if (tm != null) total = _amountCents(tm.group(1)!);
    }
    final netM = RegExp(r'(?:合计金额|金额合计|不含税金额) *[:：]? *(?:¥|￥|人民币|RMB)? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)').firstMatch(text);
    if (total != null && netM != null) {
      final net = _amountCents(netM.group(1)!);
      if (net != null && total >= net) return total - net;
    }
    int? englishTotal;
    int? englishNet;
    for (final line in lines) {
      final t = RegExp(r'^(?:Grand Total|Total(?: Due)?|Amount Due)[ ]*[:：]?[ ]*(?:¥|￥|RMB|[$])?[ ]*([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(line);
      if (t != null) englishTotal ??= _amountCents(t.group(1)!);
      final n = RegExp(r'^(?:Subtotal|Net Amount|Amount Excluding Tax|Taxable Amount)[ ]*[:：]?[ ]*(?:¥|￥|RMB|[$])?[ ]*([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(line);
      if (n != null) englishNet ??= _amountCents(n.group(1)!);
    }
    if (englishTotal != null && englishNet != null && englishTotal >= englishNet) return englishTotal - englishNet;
    return null;
  }

  static ExtractedDocFields _insurance(String text) {
    String? pick(RegExp re) {
      final m = re.firstMatch(text);
      if (m == null) return null;
      final raw = m.group(1)?.trim();
      if (raw == null || raw.isEmpty) return null;
      return raw.length > 40 ? raw.substring(0, 40).trim() : raw;
    }
    var policyNo = pick(RegExp(r'(?:保单号|保单号码|保险合同号|合同号|保单编号|Policy[ ]*(?:No[.]?|Number|#))[ ]*[:：]?[ ]*([A-Za-z0-9-]{4,32})', caseSensitive: false));
    var insurer = pick(RegExp(r'(?:保险公司|保险人|承保公司|承保人|Insurer|Insurance Company|Underwriter)[ ]*[:：]?[ ]*(.+)', caseSensitive: false));
    if (insurer == null) {
      for (final line in const LineSplitter().convert(text)) {
        final m = RegExp(r'[一-龥A-Za-z0-9]{2,30}(?:保险股份有限公司|保险有限公司|保险集团|保险公司)').firstMatch(line);
        if (m != null) {
          insurer = m.group(0);
          break;
        }
      }
    }
    int? coverage;
    final covM = RegExp(r'(?:保险金额|基本保险金额|保障金额|保额|Sum Insured|Insured Amount|Coverage Amount|Coverage Limit)[ ]*[:：]?[ ]*(?:人民币|RMB|¥|￥|[$])?[ ]*([0-9][0-9,]*(?:[.][0-9]{1,2})?)[ ]*(万)?', caseSensitive: false).firstMatch(text);
    if (covM != null) coverage = _amountCents(covM.group(1)!, wan: covM.group(2) == '万');
    String? start;
    String? end;
    final period = RegExp(r'(?:保险期间|保障期间|保险期限|合同有效期|Policy Period|Coverage Period|Period of Insurance)[ ]*[:：]?[ ]*(.{0,100})', caseSensitive: false).firstMatch(text);
    if (period != null) {
      final dates = _date.allMatches(period.group(1) ?? '').toList();
      if (dates.length >= 2) {
        start = _fmtDate(dates[0]);
        end = _fmtDate(dates[1]);
      }
    }
    return ExtractedDocFields(policyNo: policyNo, insurer: _cleanLabel(insurer), coverageAmountCents: coverage, coverageStart: start, coverageEnd: end);
  }

  static String? _cleanLabel(String? s) {
    if (s == null) return null;
    final t = s.trim().replaceAll(RegExp(r'[，,;；]+$'), '').trim();
    return t.isEmpty ? null : t;
  }

  static String _fmtDate(RegExpMatch m) {
    final y = m.group(1)!;
    final mo = int.parse(m.group(2)!).toString().padLeft(2, '0');
    final d = int.parse(m.group(3)!).toString().padLeft(2, '0');
    return '$y-$mo-$d';
  }

  static int? _amountCents(String raw, {bool wan = false}) {
    final clean = raw.replaceAll(',', '').trim();
    if (clean.isEmpty) return null;
    final parts = clean.split('.');
    final yuan = int.tryParse(parts.first);
    if (yuan == null) return null;
    final frac = parts.length > 1 ? parts[1] : '';
    final cents = int.tryParse('${frac}00'.substring(0, 2)) ?? 0;
    var total = yuan * 100 + cents;
    if (wan) total *= 10000;
    return total;
  }
}
