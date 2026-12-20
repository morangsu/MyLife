import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/credit/data/credit_repository.dart';
import 'package:my_life/features/health/data/health_repository.dart';
import 'package:my_life/features/health/domain/health_models.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 20, 9));
  });

  tearDown(() async => db.close());

  test('健康目标：身高持久化、BMI 计算与校验', () async {
    final repo = HealthRepository(db, clock, TagService(db), AppSettingsService(db, clock));
    await repo.saveTargets(const HealthTargets(weightKg: 65, heightCm: 170, targetKcal: 2000));
    final loaded = await repo.loadTargets();
    expect(loaded.heightCm, 170);
    expect(loaded.bmi, closeTo(22.49, 0.02));
    expect(bmiCategory(loaded.bmi!), '正常');
    expect(const HealthTargets(weightKg: 65).bmi, isNull);
    await expectLater(
      repo.saveTargets(const HealthTargets(weightKg: 65, heightCm: 300)),
      throwsArgumentError,
    );
    await repo.saveTargets(const HealthTargets(weightKg: 65, heightCm: null, targetKcal: 2000));
    expect((await repo.loadTargets()).bmi, isNull);
  });

  test('信用卡摘要：账单数、最近应还、待还合计与累计已还', () async {
    final repo = CreditRepository(db, clock);
    final cardId = await repo.createCard(
      bankName: '测试银行',
      billingDay: 5,
      dueDay: 25,
      creditLimitCents: 1000000,
    );
    final empty = await repo.cardSummary(cardId);
    expect(empty.hasBills, isFalse);
    expect(empty.outstandingCents, 0);
    await repo.createManualBill(cardId: cardId, month: '2026-11', dueDate: '2026-11-25', amountCents: 30000);
    await repo.createManualBill(cardId: cardId, month: '2026-12', dueDate: '2026-12-25', amountCents: 50000);
    final sum = await repo.cardSummary(cardId);
    expect(sum.billCount, 2);
    expect(sum.latestStatementCents, 50000);
    expect(sum.outstandingCents, 80000);
    expect(sum.paidTotalCents, 0);
  });
}
