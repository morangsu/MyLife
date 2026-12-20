import '../../../core/money/money.dart';

/// 票据字段提取结果（纯本地规则，§6.2）。提取不到的字段为 null，由用户补填。
class ReceiptFields {
  final int? amountCents;
  final String? localDate; // YYYY-MM-DD
  final String? merchant;
  final String? invoiceNo;
  final String? taxNo;

  const ReceiptFields({this.amountCents, this.localDate, this.merchant, this.invoiceNo, this.taxNo});

  bool get isEmpty =>
      amountCents == null && localDate == null && merchant == null && invoiceNo == null && taxNo == null;
}

/// 票据 OCR 文本的纯本地字段提取（正则/模板，不联网）。
class ReceiptParser {
  ReceiptParser._();

  static final _dateRe = RegExp(r'(\d{4})\s*[-/年.]\s*(\d{1,2})\s*[-/月.]\s*(\d{1,2})\s*日?');
  static final _labeledAmountRe = RegExp(
      r'(?:合计金额|实付金额|应付金额|合计|总计|实付|应付|金额|小计|总价)[^0-9]{0,8}([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![0-9.])');
  static final _symbolAmountRe = RegExp(r'[¥￥]\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![0-9.])');
  static final _codeAmountRe = RegExp(r'(?:RMB|CNY)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![0-9.])', caseSensitive: false);
  static final _invoiceRe = RegExp(r'(?:发票号码|发票号|票据号|No\.?)\s*[:：]?\s*([0-9]{6,20})', caseSensitive: false);
  static final _taxNoRe = RegExp(r'(?:纳税人识别号|统一社会信用代码|税号)\s*[:：]?\s*([0-9A-Z]{15,20})');
  static final _merchantHintRe = RegExp(r'有限公司|超市|商店|餐厅|饭店|咖啡|药房|酒店|商场|便利店|菜市场|面馆|小吃|书店|加油站');

  static ReceiptFields parse(String text) {
    if (text.trim().isEmpty) return const ReceiptFields();
    return parseLines(text.split(RegExp(r'\r?\n')));
  }

  static ReceiptFields parseLines(List<String> lines) {
    final clean = [for (final l in lines) l.trim()].where((l) => l.isNotEmpty).toList();
    if (clean.isEmpty) return const ReceiptFields();
    final full = clean.join('\n');

    // 日期
    String? date;
    for (final l in clean) {
      final m = _dateRe.firstMatch(l);
      if (m != null) {
        final y = int.parse(m.group(1)!);
        final mo = int.parse(m.group(2)!);
        final d = int.parse(m.group(3)!);
        if (y >= 2000 && y <= 2100 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
          date = '$y-${mo.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
          break;
        }
      }
    }

    // 金额：优先"合计/实付/金额"等标签后的数字；否则货币符号/币种前缀
    final labeled = <int>[];
    final symbol = <int>[];
    for (final l in clean) {
      for (final m in _labeledAmountRe.allMatches(l)) {
        final cents = _toCents(m.group(1)!);
        if (cents != null) labeled.add(cents);
      }
      for (final m in _symbolAmountRe.allMatches(l)) {
        final cents = _toCents(m.group(1)!);
        if (cents != null) symbol.add(cents);
      }
      for (final m in _codeAmountRe.allMatches(l)) {
        final cents = _toCents(m.group(1)!);
        if (cents != null) symbol.add(cents);
      }
    }
    int? amount;
    final pool = labeled.isNotEmpty ? labeled : symbol;
    if (pool.isNotEmpty) {
      amount = pool.reduce((a, b) => a > b ? a : b);
    }

    // 发票号 / 税号
    String? invoiceNo;
    final inv = _invoiceRe.firstMatch(full);
    if (inv != null) invoiceNo = inv.group(1);
    String? taxNo;
    final tax = _taxNoRe.firstMatch(full.toUpperCase());
    if (tax != null) taxNo = tax.group(1);

    // 商户：含商户关键词的行优先；否则第一行非金额/非日期/非标签的文本行
    String? merchant;
    for (final l in clean) {
      if (_merchantHintRe.hasMatch(l)) {
        merchant = l;
        break;
      }
    }
    if (merchant == null) {
      for (final l in clean) {
        if (_dateRe.hasMatch(l)) continue;
        if (_labeledAmountRe.hasMatch(l) || _symbolAmountRe.hasMatch(l)) continue;
        if (_invoiceRe.hasMatch(l) || _taxNoRe.hasMatch(l)) continue;
        if (RegExp(r'^(小票|收据|发票|购物清单|欢迎光临|谢谢惠顾)$').hasMatch(l)) continue;
        final noDigits = l.replaceAll(RegExp(r'[0-9\s.,:：¥￥-]'), '');
        if (noDigits.runes.length >= 2) {
          merchant = l;
          break;
        }
      }
    }
    if (merchant != null && merchant.runes.length > 30) {
      merchant = String.fromCharCodes(merchant.runes.take(30));
    }

    return ReceiptFields(
      amountCents: amount,
      localDate: date,
      merchant: merchant,
      invoiceNo: invoiceNo,
      taxNo: taxNo,
    );
  }

  static int? _toCents(String raw) {
    final normalized = raw.replaceAll(',', '');
    try {
      if (normalized.contains('.')) return Money.parse(normalized).cents;
      final yuan = int.tryParse(normalized);
      if (yuan == null || yuan < 0 || yuan > Money.maxCents ~/ 100) return null;
      return yuan * 100;
    } on FormatException {
      return null;
    }
  }
}
