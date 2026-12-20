/// AI 工具注册表：单一真相源（RFC-012 / RFC-016 / RFC-021，设计 §4.4）。
/// 能力矩阵、可写字段白名单、副作用与 postCommitHooks 全部以此常量为准。
/// 红线：不注册任何 delete / auth / permission 类工具；AI 永不执行物理/软删除。
class AiToolSpec {
  final String name;
  final String description;
  final String entityType;
  final String action; // create | update | read
  final List<String> allowedFields;
  final List<String> sideEffects;
  final List<String> postCommitHooks;
  final bool readOnly;

  const AiToolSpec({
    required this.name,
    required this.description,
    required this.entityType,
    required this.action,
    this.allowedFields = const [],
    this.sideEffects = const [],
    this.postCommitHooks = const [],
    this.readOnly = false,
  });
}

/// 通用禁止字段（所有工具叠加，RFC-005/016/RFC-021）。
const Set<String> aiForbiddenFields = {
  'id',
  'created_at',
  'updated_at',
  'deleted_at',
  'source',
  'ai_generated',
  'status',
  'refund_of_id',
  'credit_card_bill_id',
  'repayment_txn_id',
  'subtype',
  'sync_state',
  'tombstone_ack_at',
  'version',
  'embedding',
};

/// 红线关键词：字段名包含这些词的永不允许进入白名单。
const List<String> aiRedLineKeywords = ['auth', 'permission', 'token', 'secret', 'password', 'key'];

const List<AiToolSpec> aiToolRegistry = [
  AiToolSpec(
    name: 'createTransaction',
    description: 'AI 记账：仅普通收支（subtype 固定 plain），禁止 transfer / 关联字段 / 复杂子类型',
    entityType: 'transaction',
    action: 'create',
    allowedFields: ['kind', 'amount_cents', 'category_id', 'tags_json', 'note', 'occurred_at', 'local_date'],
    sideEffects: ['validateDateConsistency', 'validateCategory', 'tagServiceSync', 'budgetCheck'],
    postCommitHooks: ['enqueueEmbedding'],
  ),
  AiToolSpec(
    name: 'updateTransactionAmount',
    description: '修改流水金额；不得作用于回本项（RFC-007），不改 kind/subtype/关联字段',
    entityType: 'transaction',
    action: 'update',
    allowedFields: ['amount_cents'],
    sideEffects: ['recalcBudget', 'recalcBudgetAlert'],
    postCommitHooks: ['enqueueEmbedding'],
  ),
  AiToolSpec(
    name: 'upsertBudget',
    description: '新增或修改预算上限（经 BudgetDao 统一校验，RFC-001）；重置去抖标记',
    entityType: 'budget',
    action: 'update',
    allowedFields: ['limit_cents', 'month', 'category_id'],
    sideEffects: ['budgetResetAlert', 'budgetCheck'],
    postCommitHooks: [],
  ),
  AiToolSpec(
    name: 'createJournal',
    description: 'AI 写日记草稿；当天已有日记时追加合并（不新建，RFC-021）',
    entityType: 'journal',
    action: 'create',
    allowedFields: ['content', 'local_date', 'tags_json'],
    sideEffects: ['journalUpsertForDate', 'tagServiceSync'],
    postCommitHooks: ['enqueueEmbedding'],
  ),
  AiToolSpec(
    name: 'createTodo',
    description: 'AI 新增待办；done=false、reminded=NULL 由系统置，AI 不可指定',
    entityType: 'todo',
    action: 'create',
    allowedFields: ['title', 'due_at', 'tags_json', 'note'],
    sideEffects: ['validateDateConsistency', 'tagServiceSync', 'scheduleReminder'],
    postCommitHooks: [],
  ),
  AiToolSpec(
    name: 'updateTodo',
    description: 'AI 修改待办标题/截止日/标签/备注；改 due_at 会重置 reminded 并重排通知',
    entityType: 'todo',
    action: 'update',
    allowedFields: ['title', 'due_at', 'tags_json', 'note'],
    sideEffects: ['validateDateConsistency', 'resetReminded', 'rescheduleReminder', 'tagServiceSync'],
    postCommitHooks: [],
  ),
  AiToolSpec(
    name: 'createDietEntry',
    description: 'AI 记录饮食：新增一条饮食记录（餐次、食物名、可选份量克数/热量/蛋白质/碳水/脂肪；内置/自定义食物可按名称+份量自动估算，估算仅供参考）',
    entityType: 'diet',
    action: 'create',
    allowedFields: ['local_date', 'meal_type', 'food_name', 'amount_grams', 'kcal', 'protein_g', 'carbs_g', 'fat_g', 'note', 'tags_json'],
    sideEffects: ['validateDateConsistency', 'tagServiceSync'],
    postCommitHooks: ['enqueueEmbedding'],
  ),
  AiToolSpec(
    name: 'createExerciseEntry',
    description: 'AI 记录运动：新增一条运动记录（活动名、时长分钟、可选 MET/消耗千卡/距离；内置运动预设可按名称+时长+体重自动估算消耗，估算仅供参考）',
    entityType: 'exercise',
    action: 'create',
    allowedFields: ['local_date', 'activity_name', 'duration_min', 'met', 'calories_burned', 'distance_km', 'note', 'tags_json'],
    sideEffects: ['validateDateConsistency', 'tagServiceSync'],
    postCommitHooks: ['enqueueEmbedding'],
  ),
  AiToolSpec(
    name: 'semanticSearch',
    description: '跨模块语义检索（只读；M1b 接入 BGE 后可用）',
    entityType: 'read',
    action: 'read',
    readOnly: true,
  ),
  AiToolSpec(
    name: 'getContext',
    description: '读取业务上下文（只读）',
    entityType: 'read',
    action: 'read',
    readOnly: true,
  ),
  AiToolSpec(
    name: 'suggestCategory',
    description: '本地只读分类建议：按备注与历史流水给出分类候选（仅建议、不写入；args: note, kind）',
    entityType: 'read',
    action: 'read',
    readOnly: true,
  ),
];

AiToolSpec? aiToolByName(String name) {
  for (final spec in aiToolRegistry) {
    if (spec.name == name) return spec;
  }
  return null;
}

/// 校验字段是否允许 AI 写入；返回拒绝原因，null 表示允许。
String? aiFieldRejection(AiToolSpec spec, String field) {
  if (aiForbiddenFields.contains(field)) return '通用禁止字段: $field';
  final lower = field.toLowerCase();
  for (final kw in aiRedLineKeywords) {
    if (lower.contains(kw)) return '红线字段: $field';
  }
  if (!spec.allowedFields.contains(field)) return '不在白名单: $field';
  return null;
}

/// 只读 / 写工具拆分校验：工具名不得包含 delete 等红线词。
bool aiToolNameIsRedLine(String name) {
  final lower = name.toLowerCase();
  return lower.contains('delete') || lower.contains('auth') || lower.contains('permission') || lower.contains('login');
}
