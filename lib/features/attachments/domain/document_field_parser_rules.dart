part of 'document_field_parser.dart';

/// 发票/保单字段提取规则（从主文件拆出）。

final RegExp _docDate = RegExp(r'([0-9]{4}) *[-/.年] *([0-9]{1,2}) *[-/.月] *([0-9]{1,2}) *日?');

ExtractedDocFields _parseInvoiceImpl(String text) {
  final base = ReceiptParser.parse(text);
  final buyer = _partyNameImpl(text, '购买方', '购方', '销售方', '销方') ??
      _englishPartyImpl(text, 'Buyer|Billed To|Bill To|Customer', 'Seller|Sold By|Vendor|Supplier|Invoice|Date|Subtotal|Total|Tax|Items|Description');
  final explicitSeller = _partyNameImpl(text, '销售方', '销方', '购买方', '购方') ??
      _englishPartyImpl(text, 'Seller|Sold By|Vendor|Supplier', 'Buyer|Billed To|Bill To|Customer|Invoice|Date|Subtotal|Total|Tax|Items|Description');
  final fallbackMerchant = base.merchant;
  final seller = explicitSeller ??
      (fallbackMerchant != null && RegExp(r'有限公司|公司|商店|超市|餐厅|饭店|咖啡|药房|酒店|商场|便利店|菜市场|面馆|小吃|书店|加油站|Inc|Ltd|LLC|Corp|Corporation|Company|Store|Supermarket|Pharmacy|Hotel|Restaurant|Cafe|Coffee', caseSensitive: false).hasMatch(fallbackMerchant) ? fallbackMerchant : null);
  return ExtractedDocFields(
    invoiceNo: _englishInvoiceNoImpl(text) ?? base.invoiceNo,
    seller: _cleanLabelImpl(seller),
    buyer: _cleanLabelImpl(buyer),
    taxAmountCents: _invoiceTaxImpl(text),
  );
}

/// 购买方/销售方名称：兼容单行“购买方名称：X”“购买方：X”，
/// 以及“购买方信息”标题行后另起一行“名称：X”的电子发票排版。
String? _partyNameImpl(String text, String side, String shortSide, String otherSide, String otherShort) {
  final lines = const LineSplitter().convert(text).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  final inlinePatterns = <RegExp>[
    RegExp('(?:$side|$shortSide)名称 *[:：]? *(.+)'),
    RegExp('(?:$side|$shortSide)(?:信息)? *[:：] *(.+)'),
  ];
  for (final re in inlinePatterns) {
    for (final line in lines) {
      final v = _cleanLabelImpl(re.firstMatch(line)?.group(1));
      if (_validPartyImpl(v)) return v;
    }
  }
  final otherRe = RegExp('^(?:$otherSide|$otherShort)');
  final boundaryRe = RegExp(r'^(?:项目名称|货物或应税劳务|合计|价税合计|备注|开票人)');
  for (var i = 0; i < lines.length; i++) {
    if (!RegExp('^(?:$side|$shortSide)(?:信息)?\$').hasMatch(lines[i])) continue;
    for (var j = i + 1; j < lines.length && j <= i + 6; j++) {
      final l = lines[j];
      if (otherRe.hasMatch(l) || boundaryRe.hasMatch(l)) break;
      final v = _cleanLabelImpl(RegExp(r'^名称 *[:：]? *(.+)$').firstMatch(l)?.group(1));
      if (_validPartyImpl(v)) return v;
    }
  }
  return null;
}

bool _validPartyImpl(String? s) {
  if (s == null || s.length < 2 || s.length > 40) return false;
  return !RegExp(r'^(?:信息|名称|纳税人|统一社会信用代码|Information|Name)$', caseSensitive: false).hasMatch(s);
}

String? _englishPartyImpl(String text, String labels, String otherLabels) {
  final lines = const LineSplitter().convert(text).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  final direct = RegExp('(?:' + labels + ')(?: Name)? *[:：] *(.+)', caseSensitive: false);
  for (final line in lines) {
    final v = _cleanLabelImpl(direct.firstMatch(line)?.group(1));
    if (_validPartyImpl(v)) return v;
  }
  final header = RegExp('^(?:' + labels + ')(?: Information)?' + r'$', caseSensitive: false);
  final other = RegExp('^(?:' + otherLabels + ')', caseSensitive: false);
  final nameLine = RegExp('^Name *[:：]? *(.+)', caseSensitive: false);
  for (var i = 0; i < lines.length; i++) {
    if (!header.hasMatch(lines[i])) continue;
    for (var j = i + 1; j < lines.length && j <= i + 6; j++) {
      if (other.hasMatch(lines[j])) break;
      final v = _cleanLabelImpl(nameLine.firstMatch(lines[j])?.group(1));
      if (_validPartyImpl(v)) return v;
    }
  }
  return null;
}

String? _englishInvoiceNoImpl(String text) {
  final m = RegExp(r'(?:Invoice|Receipt|Bill)[ ]*(?:No[.]?|Number|#)[ ]*[:：#]?[ ]*([A-Za-z0-9][A-Za-z0-9-]{3,29})', caseSensitive: false).firstMatch(text);
  final v = m?.group(1)?.trim();
  return v == null || v.isEmpty ? null : v;
}

/// 税额：优先显式标签；否则从“合计”行/后续两行的金额列（金额、税额）提取，
/// 最后用“价税合计（小写） - 不含税合计金额”兜底。避免把仅作表头的“税额”行误配。
int? _invoiceTaxImpl(String text) {
  final explicit = RegExp(r'(?:税额合计|合计税额|Tax Total|Total Tax|Tax Amount) *[:：]? *(?:¥|￥|人民币|RMB|[$])? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(text);
  if (explicit != null) {
    final c = _amountCentsImpl(explicit.group(1)!);
    if (c != null) return c;
  }
  final lines = const LineSplitter().convert(text).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  for (final line in lines) {
    final m = RegExp(r'(?:税额|Tax(?: Amount)?) *[:：] *(?:¥|￥|人民币|RMB|[$])? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(line);
    if (m != null) {
      final c = _amountCentsImpl(m.group(1)!);
      if (c != null) return c;
    }
  }
  for (var i = 0; i < lines.length; i++) {
    if (!RegExp(r'^合计(?![税金])').hasMatch(lines[i])) continue;
    final vals = <int>[];
    void take(String s) {
      for (final m in RegExp(r'(?:¥|￥)? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)(?![0-9.])').allMatches(s)) {
        final c = _amountCentsImpl(m.group(1)!);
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
    if (tm != null) total = _amountCentsImpl(tm.group(1)!);
  }
  final netM = RegExp(r'(?:合计金额|金额合计|不含税金额) *[:：]? *(?:¥|￥|人民币|RMB)? *([0-9][0-9,]*(?:[.][0-9]{1,2})?)').firstMatch(text);
  if (total != null && netM != null) {
    final net = _amountCentsImpl(netM.group(1)!);
    if (net != null && total >= net) return total - net;
  }
  int? englishTotal;
  int? englishNet;
  for (final line in lines) {
    final t = RegExp(r'^(?:Grand Total|Total(?: Due)?|Amount Due)[ ]*[:：]?[ ]*(?:¥|￥|RMB|[$])?[ ]*([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(line);
    if (t != null) englishTotal ??= _amountCentsImpl(t.group(1)!);
    final n = RegExp(r'^(?:Subtotal|Net Amount|Amount Excluding Tax|Taxable Amount)[ ]*[:：]?[ ]*(?:¥|￥|RMB|[$])?[ ]*([0-9][0-9,]*(?:[.][0-9]{1,2})?)', caseSensitive: false).firstMatch(line);
    if (n != null) englishNet ??= _amountCentsImpl(n.group(1)!);
  }
  if (englishTotal != null && englishNet != null && englishTotal >= englishNet) return englishTotal - englishNet;
  return null;
}

ExtractedDocFields _parseInsuranceImpl(String text) {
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
  if (covM != null) coverage = _amountCentsImpl(covM.group(1)!, wan: covM.group(2) == '万');
  String? start;
  String? end;
  final period = RegExp(r'(?:保险期间|保障期间|保险期限|合同有效期|Policy Period|Coverage Period|Period of Insurance)[ ]*[:：]?[ ]*(.{0,100})', caseSensitive: false).firstMatch(text);
  if (period != null) {
    final dates = _docDate.allMatches(period.group(1) ?? '').toList();
    if (dates.length >= 2) {
      start = _fmtDateImpl(dates[0]);
      end = _fmtDateImpl(dates[1]);
    }
  }
  return ExtractedDocFields(policyNo: policyNo, insurer: _cleanLabelImpl(insurer), coverageAmountCents: coverage, coverageStart: start, coverageEnd: end);
}

String? _cleanLabelImpl(String? s) {
  if (s == null) return null;
  final t = s.trim().replaceAll(RegExp(r'[，,;；]+$'), '').trim();
  return t.isEmpty ? null : t;
}

String _fmtDateImpl(RegExpMatch m) {
  final y = m.group(1)!;
  final mo = int.parse(m.group(2)!).toString().padLeft(2, '0');
  final d = int.parse(m.group(3)!).toString().padLeft(2, '0');
  return '$y-$mo-$d';
}

int? _amountCentsImpl(String raw, {bool wan = false}) {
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
