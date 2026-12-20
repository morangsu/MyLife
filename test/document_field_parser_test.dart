import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/features/attachments/domain/document_field_parser.dart';

void main() {
  test('发票 OCR 文本字段提取', () {
    final f = DocumentFieldParser.parse('invoice', '增值税电子普通发票\n发票号码：12345678\n购买方名称：测试公司\n销售方名称：测试商店有限公司\n税额：￥12.50\n价税合计：￥112.50');
    expect(f.invoiceNo, '12345678');
    expect(f.buyer, '测试公司');
    expect(f.seller, '测试商店有限公司');
    expect(f.taxAmountCents, 1250);
    expect(f.linesFor('invoice'), contains('发票号码：12345678'));
  });

  test('保单 OCR 文本字段提取（保额万元/期间）', () {
    final f = DocumentFieldParser.parse('insurance', '保险单\n保单号：POL-2026-001\n保险公司：平安保险股份有限公司\n保险金额：人民币 500,000.00 元\n保险期间：2026年01月01日 至 2026年12月31日');
    expect(f.policyNo, 'POL-2026-001');
    expect(f.insurer, '平安保险股份有限公司');
    expect(f.coverageAmountCents, 50000000);
    expect(f.coverageStart, '2026-01-01');
    expect(f.coverageEnd, '2026-12-31');
    final wan = DocumentFieldParser.parse('insurance', '保额：100万元');
    expect(wan.coverageAmountCents, 100000000);
  });

  test('无匹配文本返回空字段', () {
    expect(DocumentFieldParser.parse('invoice', '一些无关文字').isEmpty, isTrue);
    expect(DocumentFieldParser.parse('insurance', '').isEmpty, isTrue);
  });

  test('电子发票 OCR：购买方信息/销售方信息标题后的名称与表头税额', () {
    const text = '''电子发票（普通发票）
发票号码：24312000000123456789
开票日期：2026年12月18日
购买方信息
名称：上海星河科技有限公司
统一社会信用代码/纳税人识别号：91310000MA1ABCD12X
销售方信息
名称：北京云帆商贸有限公司
统一社会信用代码/纳税人识别号：91110108MA2EFGH34Y
项目名称
金额
税额
*办公用品*打印纸及文具一批
100.00
13.00
合计
¥100.00
¥13.00
价税合计（大写)
壹佰壹拾叁元整
(小写)¥113.00''';
    final f = DocumentFieldParser.parse('invoice', text);
    expect(f.invoiceNo, '24312000000123456789');
    expect(f.buyer, '上海星河科技有限公司');
    expect(f.seller, '北京云帆商贸有限公司');
    expect(f.taxAmountCents, 1300);
  });

  test('电子发票 OCR：单行合计两个金额列；价税合计减不含税金额兜底', () {
    final oneLine = DocumentFieldParser.parse('invoice', '合计 ¥100.00 ¥13.00');
    expect(oneLine.taxAmountCents, 1300);
    final diff = DocumentFieldParser.parse('invoice', '价税合计（小写）¥113.00\n不含税金额：100.00');
    expect(diff.taxAmountCents, 1300);
    expect(DocumentFieldParser.parse('invoice', '购买方信息\n销售方信息').buyer, isNull);
    expect(DocumentFieldParser.parse('invoice', '购买方信息\n销售方信息').seller, isNull);
  });

  test('保险单 OCR：标题与金额/期间分行', () {
    const text = '''机动车辆综合保险单
保单号：PICC2026BJ00123456
保险公司：中国平安财产保险股份有限公司
被保险人：李四（测试样例）
保险金额：人民币 500,000.00元
保险费：人民币 4,320.00 元
保险期间：2026年01月01日零时起至2026年12月31日二十四时止''';
    final f = DocumentFieldParser.parse('insurance', text);
    expect(f.policyNo, 'PICC2026BJ00123456');
    expect(f.insurer, '中国平安财产保险股份有限公司');
    expect(f.coverageAmountCents, 50000000);
    expect(f.coverageStart, '2026-01-01');
    expect(f.coverageEnd, '2026-12-31');
  });

  test('英文发票 OCR：Invoice No / Bill To / Seller / Tax', () {
    const text = '''INVOICE
Invoice No: INV-2026-0042
Bill To: Acme Trading Ltd.
Seller: Bright Office Supply Inc.
Subtotal: \$100.00
Tax: \$13.00
Total: \$113.00''';
    final f = DocumentFieldParser.parse('invoice', text);
    expect(f.invoiceNo, 'INV-2026-0042');
    expect(f.buyer, 'Acme Trading Ltd.');
    expect(f.seller, 'Bright Office Supply Inc.');
    expect(f.taxAmountCents, 1300);
  });

  test('英文发票：无 Tax 标签时用 Total - Subtotal 估算税额', () {
    const text = '''INVOICE
Invoice Number: A-998877
Customer: Northwind LLC
Vendor: Contoso Corp
Subtotal: 100.00
Total: 113.00''';
    final f = DocumentFieldParser.parse('invoice', text);
    expect(f.invoiceNo, 'A-998877');
    expect(f.buyer, 'Northwind LLC');
    expect(f.seller, 'Contoso Corp');
    expect(f.taxAmountCents, 1300);
  });

  test('英文保险单 OCR：Policy No / Insurer / Coverage / Period', () {
    const text = '''INSURANCE POLICY
Policy No: POL-2026-778899
Insurer: Northstar Insurance Company
Coverage Amount: \$500,000.00
Policy Period: 2026-01-01 to 2026-12-31''';
    final f = DocumentFieldParser.parse('insurance', text);
    expect(f.policyNo, 'POL-2026-778899');
    expect(f.insurer, 'Northstar Insurance Company');
    expect(f.coverageAmountCents, 50000000);
    expect(f.coverageStart, '2026-01-01');
    expect(f.coverageEnd, '2026-12-31');
  });
}