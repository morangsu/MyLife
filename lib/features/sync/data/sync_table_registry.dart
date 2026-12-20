/// 可增量同步的业务表注册表（不含本地派生/元数据表：embeddings/ai_audit_logs/sync_states/app_settings/sync_items）。
/// 凭据与媒体文件不在数据表内，另行处理。
class SyncTableSpec {
  final String entity;
  final bool autoId;
  final List<String> pk; // autoId=false 时的本地主键列（SQL 列名）
  final Map<String, String> refs; // 引用列 -> 目标实体（目标均为 autoId 表）
  final List<String> naturalKey; // 规范行自然键列（引用列用 gid）
  final List<String> fallbackKey; // 自然键因本地编辑失配时的唯一候选回退键（仅在唯一时采用）
  final bool keyWithDeletedFlag;
  final Set<String> localOnlyFields; // 不同步的本机字段
  const SyncTableSpec({
    required this.entity,
    required this.autoId,
    this.pk = const [],
    this.refs = const {},
    this.naturalKey = const [],
    this.fallbackKey = const [],
    this.keyWithDeletedFlag = false,
    this.localOnlyFields = const {},
  });
}

/// 顺序即新建/更新应用顺序（父表在前）；物理删除按反序。
const List<SyncTableSpec> syncTableSpecs = [
  SyncTableSpec(entity: 'categories', autoId: true, refs: {'parent_id': 'categories'}, naturalKey: ['name']),
  SyncTableSpec(entity: 'tags', autoId: true, naturalKey: ['name']),
  SyncTableSpec(entity: 'foods', autoId: true, naturalKey: ['name', 'brand', 'created_at'], fallbackKey: ['created_at'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'credit_cards', autoId: true, naturalKey: ['bank_name', 'last4', 'card_nickname'], fallbackKey: ['created_at'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'todos', autoId: true, naturalKey: ['created_at', 'title', 'due_at'], fallbackKey: ['created_at'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'transactions', autoId: true, refs: {'refund_of_id': 'transactions', 'credit_card_bill_id': 'credit_card_bills', 'category_id': 'categories'}, naturalKey: ['occurred_at', 'kind', 'amount_cents', 'local_date', 'note'], fallbackKey: ['created_at', 'occurred_at', 'kind', 'local_date'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'credit_card_bills', autoId: true, refs: {'card_id': 'credit_cards', 'repayment_txn_id': 'transactions'}, naturalKey: ['card_id', 'statement_month'], fallbackKey: ['created_at'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'repayable_items', autoId: false, pk: ['transaction_id'], refs: {'transaction_id': 'transactions'}, naturalKey: ['transaction_id']),
  SyncTableSpec(entity: 'usage_logs', autoId: true, refs: {'transaction_id': 'transactions'}, naturalKey: ['transaction_id', 'used_at', 'note'], fallbackKey: ['transaction_id', 'used_at']),
  SyncTableSpec(entity: 'subscriptions', autoId: false, pk: ['transaction_id'], refs: {'transaction_id': 'transactions'}, naturalKey: ['transaction_id']),
  SyncTableSpec(entity: 'insurances', autoId: false, pk: ['transaction_id'], refs: {'transaction_id': 'transactions'}, naturalKey: ['transaction_id']),
  SyncTableSpec(entity: 'invoices', autoId: false, pk: ['transaction_id'], refs: {'transaction_id': 'transactions'}, naturalKey: ['transaction_id'], localOnlyFields: {'image_path'}),
  SyncTableSpec(entity: 'todo_subtasks', autoId: true, refs: {'todo_id': 'todos'}, naturalKey: ['todo_id', 'title', 'created_at'], fallbackKey: ['todo_id', 'created_at'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'budgets', autoId: true, refs: {'category_id': 'categories'}, naturalKey: ['month', 'category_id']),
  SyncTableSpec(entity: 'budget_alerts', autoId: false, pk: ['month', 'category_id'], refs: {'category_id': 'categories'}, naturalKey: ['month', 'category_id']),
  SyncTableSpec(entity: 'journals', autoId: true, naturalKey: ['local_date'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'diet_logs', autoId: true, refs: {'food_id': 'foods'}, naturalKey: ['local_date', 'meal_type', 'food_name', 'created_at'], fallbackKey: ['created_at'], keyWithDeletedFlag: true),
  SyncTableSpec(entity: 'exercise_logs', autoId: true, naturalKey: ['local_date', 'activity_name', 'duration_min', 'created_at'], fallbackKey: ['created_at'], keyWithDeletedFlag: true),
];

SyncTableSpec? syncTableByEntity(String entity) {
  for (final s in syncTableSpecs) {
    if (s.entity == entity) return s;
  }
  return null;
}

int syncTableOrder(String entity) => syncTableSpecs.indexWhere((e) => e.entity == entity);