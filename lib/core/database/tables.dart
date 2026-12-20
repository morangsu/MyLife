import 'package:drift/drift.dart';

// 表结构严格对应《生活管理 App 技术设计文档》v0.8 §5.1 DDL。

class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  IntColumn get parentId => integer().nullable().references(Categories, #id)();
  TextColumn get color => text().nullable()();

  /// 实现补充：RFC-025「categories 只归档改名不物理删」所需的归档时间列
  /// （v0.8 DDL 未列出该列，归档后不再出现在选择器、历史记录保留）。
  IntColumn get archivedAt => integer().nullable()();
}

@TableIndex(name: 'idx_txn_date', columns: {#localDate})
@TableIndex(name: 'idx_txn_kind_subtype', columns: {#kind, #subtype})
@TableIndex(name: 'idx_txn_category', columns: {#categoryId})
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind =>
      text().check(kind.isIn(['income', 'expense', 'transfer']))();
  TextColumn get subtype => text()
      .withDefault(const Constant('plain'))
      .check(subtype.isIn([
    'plain',
    'repayable',
    'subscription',
    'insurance',
    'invoice',
    'credit_card_repayment',
  ]))();
  IntColumn get amountCents =>
      integer().check(amountCents.isBiggerThanValue(0))();
  TextColumn get currency => text().withDefault(const Constant('CNY'))();
  IntColumn get refundOfId =>
      integer().nullable().references(Transactions, #id)();
  IntColumn get creditCardBillId =>
      integer().nullable().references(CreditCardBills, #id)();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get note => text().nullable()();
  IntColumn get occurredAt => integer()();
  TextColumn get localDate => text()();
  TextColumn get source => text()
      .withDefault(const Constant('manual'))
      .check(source.isIn(['manual', 'ocr', 'ai', 'import']))();
  BoolColumn get aiGenerated => boolean().withDefault(const Constant(false))();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  List<String> get customConstraints => [
        "CHECK (subtype <> 'credit_card_repayment' OR kind = 'transfer')",
        "CHECK (refund_of_id IS NULL OR kind = 'income')",
      ];
}

class RepayableItems extends Table {
  IntColumn get transactionId => integer().references(Transactions, #id)();
  TextColumn get amortizeMode => text()
      .check(amortizeMode.isIn(['by_uses', 'by_time']))();
  IntColumn get expectedUses => integer().nullable()();
  IntColumn get expectedMonths => integer().nullable()();
  TextColumn get startDate => text()();
  TextColumn get status => text()
      .withDefault(const Constant('active'))
      .check(status.isIn(['active', 'done', 'cancelled']))();

  @override
  Set<Column> get primaryKey => {transactionId};
}

@TableIndex(name: 'idx_usage_txn', columns: {#transactionId})
class UsageLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId => integer().references(Transactions, #id)();
  IntColumn get usedAt => integer()();
  TextColumn get note => text().nullable()();
}

class Subscriptions extends Table {
  IntColumn get transactionId => integer().references(Transactions, #id)();
  TextColumn get billingCycle => text()
      .check(billingCycle.isIn(['monthly', 'quarterly', 'yearly', 'weekly']))();
  IntColumn get nextBillingAt => integer().nullable()();
  BoolColumn get autoRenew => boolean().withDefault(const Constant(true))();
  IntColumn get remindSentAt => integer().nullable()();
  TextColumn get status => text()
      .withDefault(const Constant('active'))
      .check(status.isIn(['active', 'cancelled']))();

  @override
  Set<Column> get primaryKey => {transactionId};
}

class Insurances extends Table {
  IntColumn get transactionId => integer().references(Transactions, #id)();
  TextColumn get policyNo => text().nullable()();
  TextColumn get insurer => text().nullable()();
  IntColumn get coverageAmountCents => integer().nullable()();
  TextColumn get coverageStart => text().nullable()();
  TextColumn get coverageEnd => text().nullable()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

class Invoices extends Table {
  IntColumn get transactionId => integer().references(Transactions, #id)();
  TextColumn get invoiceNo => text().nullable()();
  TextColumn get seller => text().nullable()();
  TextColumn get buyer => text().nullable()();
  IntColumn get taxAmountCents => integer().nullable()();
  TextColumn get imagePath => text().nullable()();
  /// 票据图片内容 SHA-256（十六进制；用于重复票据判定，不存原图哈希以外信息）。
  TextColumn get imageSha256 => text().nullable()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

class CreditCards extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bankName => text()();
  TextColumn get cardNickname => text().nullable()();
  TextColumn get last4 => text().nullable()();
  IntColumn get billingDay =>
      integer().check(billingDay.isBetweenValues(1, 31))();
  IntColumn get dueDay => integer().check(dueDay.isBetweenValues(1, 31))();
  IntColumn get creditLimitCents => integer().nullable()();
  IntColumn get remindDays => integer().withDefault(const Constant(3))();
  BoolColumn get remindEnabled => boolean().withDefault(const Constant(true))();
  TextColumn get status => text()
      .withDefault(const Constant('active'))
      .check(status.isIn(['active', 'archived']))();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

@TableIndex(name: 'idx_ccbill_due', columns: {#dueDate})
@TableIndex.sql(
    'CREATE UNIQUE INDEX idx_ccbill_active ON credit_card_bills (card_id, statement_month) WHERE deleted_at IS NULL')
class CreditCardBills extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get cardId => integer().references(CreditCards, #id)();
  TextColumn get statementMonth => text()();
  IntColumn get statementAmountCents => integer()
      .nullable()
      .check(statementAmountCents.isNull() |
          statementAmountCents.isBiggerThanValue(0))();
  TextColumn get dueDate => text()();
  IntColumn get minPaymentCents => integer()
      .nullable()
      .check(minPaymentCents.isNull() |
          minPaymentCents.isBiggerThanValue(0))();
  TextColumn get status => text()
      .withDefault(const Constant('pending'))
      .check(status.isIn(['pending', 'paid', 'partial', 'overdue']))();
  IntColumn get repaymentTxnId =>
      integer().nullable().references(Transactions, #id)();
  IntColumn get remindSentAt => integer().nullable()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

class Budgets extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get month => text()();
  IntColumn get categoryId => integer().withDefault(const Constant(0))();
  IntColumn get limitCents => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {month, categoryId}
      ];
}

class BudgetAlerts extends Table {
  TextColumn get month => text()();
  IntColumn get categoryId => integer().withDefault(const Constant(0))();
  IntColumn get nearNotified => integer().nullable()();
  IntColumn get overNotified => integer().nullable()();

  @override
  Set<Column> get primaryKey => {month, categoryId};
}

@TableIndex(name: 'idx_todo_due', columns: {#dueAt})
class Todos extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  BoolColumn get done => boolean().withDefault(const Constant(false))();
  IntColumn get dueAt => integer().nullable()();
  IntColumn get reminded => integer().nullable()();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get note => text().nullable()();
  /// 重复规则：null=不重复；完成后自动生成下一次待办（§优化 4）。
  TextColumn get repeatRule => text()
      .nullable()
      .check(repeatRule.isNull() | repeatRule.isIn(['daily', 'weekly', 'monthly', 'yearly']))();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

@TableIndex.sql(
    'CREATE UNIQUE INDEX idx_journal_date_active ON journals (local_date) WHERE deleted_at IS NULL')
class Journals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get localDate => text()();
  TextColumn get content => text()();
  /// 心情（emoji 短码，如 happy/calm/sad…；null=未选）与精力（1-5）。
  TextColumn get mood => text().nullable()();
  IntColumn get energy => integer()
      .nullable()
      .check(energy.isNull() | energy.isBetweenValues(1, 5))();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get source => text().withDefault(const Constant('manual'))();
  BoolColumn get aiGenerated => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
}

class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
}

class Embeddings extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entityType =>
      text().check(entityType.isIn(['transaction', 'todo', 'journal', 'diet', 'exercise']))();
  IntColumn get entityId => integer()();
  TextColumn get chunkHash => text()();
  TextColumn get chunkText => text()();
  BlobColumn get embedding => blob()();
  TextColumn get modelVersion => text()();
  IntColumn get updatedAt => integer()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {entityType, entityId, chunkHash}
      ];
}

class AiAuditLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get actor =>
      text().check(actor.isIn(['ai', 'ocr', 'user']))();
  TextColumn get action =>
      text().check(action.isIn(['create', 'update']))();
  TextColumn get entityType => text().check(entityType.isIn([
        'transaction',
        'journal',
        'todo',
        'diet',
        'exercise',
        'budget',
        'credit_card',
        'credit_card_bill',
      ]))();
  IntColumn get entityId => integer()();
  TextColumn get beforeJson => text().nullable()();
  TextColumn get afterJson => text().nullable()();
  IntColumn get createdAt => integer()();
}

class SyncStates extends Table {
  TextColumn get entityType => text()();
  IntColumn get entityId => integer()();
  IntColumn get version => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get tombstoneAckAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {entityType, entityId};
}

/// 全局键值设置（提醒提前天数、应用锁开关等本机偏好；不存密钥/令牌）。
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

/// 待办子任务（checklist）。
@TableIndex(name: 'idx_subtask_todo', columns: {#todoId})
class TodoSubtasks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get todoId => integer().references(Todos, #id)();
  TextColumn get title => text()();
  BoolColumn get done => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
}
/// 健康模块：本地食物库（用户自建；内置常见食物在 Dart 常量目录中，不写库）。
@TableIndex(name: 'idx_food_name', columns: {#name})
class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get brand => text().nullable()();
  RealColumn get kcalPer100g => real().nullable()();
  RealColumn get proteinPer100g => real().nullable()();
  RealColumn get carbsPer100g => real().nullable()();
  RealColumn get fatPer100g => real().nullable()();
  TextColumn get servingLabel => text().nullable()();
  RealColumn get servingGrams => real().nullable()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

/// 饮食记录（快照式保存营养值；foodId 仅逻辑关联本地食物库，不设外键以便回收站/恢复独立处理）。
@TableIndex(name: 'idx_diet_date', columns: {#localDate})
class DietLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get localDate => text()();
  TextColumn get mealType => text().check(mealType.isIn(['breakfast', 'lunch', 'dinner', 'snack']))();
  IntColumn get foodId => integer().nullable()();
  TextColumn get foodName => text()();
  RealColumn get amountGrams => real().nullable()();
  RealColumn get kcal => real().nullable()();
  RealColumn get proteinG => real().nullable()();
  RealColumn get carbsG => real().nullable()();
  RealColumn get fatG => real().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get source => text().withDefault(const Constant('manual')).check(source.isIn(['manual', 'ocr', 'ai', 'import']))();
  BoolColumn get aiGenerated => boolean().withDefault(const Constant(false))();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

/// 重要附件（Round 41b）：仅发票/保单的图片或 PDF；本地文件加密存于应用私有目录，元数据用于跨设备媒体同步。
@TableIndex(name: 'idx_attach_owner', columns: {#ownerType, #ownerId})
class Attachments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get ownerType => text().check(ownerType.isIn(['invoice', 'insurance']))();
  IntColumn get ownerId => integer()();
  TextColumn get sha256 => text()();
  TextColumn get fileName => text()();
  TextColumn get mime => text()();
  IntColumn get sizeBytes => integer().withDefault(const Constant(0))();
  TextColumn get localPath => text()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

/// 增量同步本地影子表（Round 41）：每行全局 ID、上次同步的规范化快照、逻辑版本与墓碑状态。
/// 仅本机使用，不进入备份/导出。
@TableIndex(name: 'idx_sync_entity', columns: {#entityType})
class SyncItems extends Table {
  TextColumn get entityType => text()();
  TextColumn get localKey => text()();
  TextColumn get gid => text().unique()();
  TextColumn get baseJson => text().nullable()();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  TextColumn get state => text().withDefault(const Constant('active')).check(state.isIn(['active', 'deleted']))();
  IntColumn get syncedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {entityType, localKey};
}

/// 运动记录（按 MET × 体重 × 时长估算消耗，允许手动覆盖）。
@TableIndex(name: 'idx_exercise_date', columns: {#localDate})
class ExerciseLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get localDate => text()();
  TextColumn get activityName => text()();
  TextColumn get category => text().nullable()();
  IntColumn get durationMin => integer().check(durationMin.isBiggerThanValue(0))();
  RealColumn get met => real().nullable()();
  RealColumn get caloriesBurned => real().nullable()();
  RealColumn get distanceKm => real().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get source => text().withDefault(const Constant('manual')).check(source.isIn(['manual', 'ocr', 'ai', 'import']))();
  BoolColumn get aiGenerated => boolean().withDefault(const Constant(false))();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}
