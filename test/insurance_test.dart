import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/insurance/data/insurance_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late InsuranceRepository insurance;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    insurance = InsuranceRepository(db: db, clock: clock, ledger: ledger);
  });

  tearDown(() async => db.close());

  test('新建保险（最小字段）：expense/subtype=insurance 流水 + 附属行；名称回退备注', () async {
    final id = await insurance.create(amountCents: 5000, note: '百万医疗险');
    final txn = (await ledger.getById(id))!;
    expect(txn.kind, 'expense');
    expect(txn.subtype, 'insurance');
    expect(txn.amountCents, 5000);
    expect(txn.note, '百万医疗险');
    expect(txn.source, 'manual');

    final views = await insurance.watchAll().first;
    expect(views, hasLength(1));
    final v = views.first;
    expect(v.transactionId, id);
    expect(v.name, '百万医疗险');
    expect(v.insurer, isNull);
    expect(v.policyNo, isNull);
    expect(v.coverageAmountCents, isNull);
    expect(v.coverageStart, isNull);
    expect(v.coverageEnd, isNull);
  });

  test('新建保险（完整字段）：保险公司优先为名称；保单号/保额/期间/分类/标签', () async {
    final catId = await ledger.addCategory('保险');
    final id = await insurance.create(
      amountCents: 39900,
      insurer: '平安保险',
      policyNo: ' P123456 ',
      coverageAmountCents: 600000000,
      coverageStart: '2026-01-01',
      coverageEnd: '2026-12-31',
      categoryId: catId,
      tags: ['家庭'],
      note: '百万医疗险',
    );
    final txn = (await ledger.getById(id))!;
    expect(txn.subtype, 'insurance');
    expect(txn.categoryId, catId);
    expect(txn.tagsJson, contains('家庭'));
    final v = (await insurance.watchAll().first).single;
    expect(v.name, '平安保险');
    expect(v.policyNo, 'P123456');
    expect(v.coverageAmountCents, 600000000);
    expect(v.coverageStart, '2026-01-01');
    expect(v.coverageEnd, '2026-12-31');
  });

  test('空白保险公司/保单号存为 null', () async {
    final id = await insurance.create(amountCents: 1000, insurer: '   ', policyNo: ' ');
    final v = (await insurance.watchAll().first).firstWhere((x) => x.transactionId == id);
    expect(v.insurer, isNull);
    expect(v.policyNo, isNull);
    expect(v.name, '保险');
  });

  test('校验：金额/保额必须 >0；日期格式；结束不得早于开始', () async {
    expect(() => insurance.create(amountCents: 0), throwsArgumentError);
    expect(() => insurance.create(amountCents: -1), throwsArgumentError);
    expect(() => insurance.create(amountCents: 100, coverageAmountCents: 0), throwsArgumentError);
    expect(() => insurance.create(amountCents: 100, coverageAmountCents: -5), throwsArgumentError);
    expect(() => insurance.create(amountCents: 100, coverageStart: '2026/01/01'), throwsArgumentError);
    expect(() => insurance.create(amountCents: 100, coverageEnd: '20260101'), throwsArgumentError);
    expect(
      () => insurance.create(amountCents: 100, coverageStart: '2026-12-31', coverageEnd: '2026-01-01'),
      throwsArgumentError,
    );
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('remove = 软删流水（进回收站），附属行保留，列表不再显示', () async {
    final id = await insurance.create(amountCents: 5000, note: '意外险');
    await insurance.remove(id);
    expect((await ledger.getById(id))!.deletedAt, isNotNull);
    expect(await db.select(db.insurances).get(), hasLength(1));
    expect(await insurance.watchAll().first, isEmpty);
  });
}
