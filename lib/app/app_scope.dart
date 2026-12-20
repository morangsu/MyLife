import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clock/clock.dart';
import '../core/database/app_settings_service.dart';
import 'app_lock.dart';
import '../core/database/database.dart';
import '../core/money/money.dart';
import '../core/tags/tag_service.dart';
import '../features/ai_assist/data/ai_audit_service.dart';
import '../features/ai_assist/data/ai_chat_history.dart';
import '../features/ai_assist/data/ai_chat_service.dart';
import '../features/ai_assist/data/ai_client.dart';
import '../features/ai_assist/data/ai_config_store.dart';
import '../features/attachments/data/attachment_service.dart';
import '../features/ai_assist/data/ai_tool_executor.dart';
import '../features/ai_assist/data/category_suggester.dart';
import '../features/ai_assist/data/ai_usage_store.dart';
import '../features/ai_assist/domain/ai_chat_models.dart';
import '../features/credit/data/credit_repository.dart';
import '../features/insurance/data/insurance_repository.dart';
import '../features/invoice/data/invoice_repository.dart';
import '../features/journal/data/journal_repository.dart';
import '../features/ledger/data/ledger_repository.dart';
import '../features/notifications/data/notification_service.dart';
import '../features/notifications/data/reminder_coordinator.dart';
import '../features/notifications/domain/catch_up_service.dart';
import '../features/ocr/data/ocr_save_service.dart';
import '../features/recycle_bin/data/recycle_bin_repository.dart';
import '../features/repayment/data/repayment_repository.dart';
import '../features/semantic/data/bge_embedder.dart';
import '../features/semantic/data/semantic_index_service.dart';
import '../features/semantic/domain/embedder.dart';
import '../features/settings/data/backup_service.dart';
import '../features/settings/data/cloud_sync_service.dart';
import '../features/settings/data/export_service.dart';
import '../features/sync/data/auto_sync_coordinator.dart';
import '../features/settings/data/db_encryption_service.dart';
import '../features/health/data/health_repository.dart';
import '../features/subscription/data/subscription_repository.dart';
import '../features/timeline/data/timeline_repository.dart';
import '../features/todo/data/todo_repository.dart';

/// 组合根（composition root）：创建数据库、时钟与各 feature 仓储并装配。
class AppServices {
  AppServices({required this.db, required this.clock, EncryptionKeyStore? keyStore, KeyValueStore? aiStore, KeyValueStore? syncStore, AttachmentService? attachmentService}) {
    appSettings = AppSettingsService(db, clock);
    timeline = TimelineRepository(db, clock);
    appLock = AppLockService(appSettings);
    tags = TagService(db);
    health = HealthRepository(db, clock, tags, appSettings);
    ledger = LedgerRepository(db, clock, tags);
    repayment = RepaymentRepository(db, clock);
    todo = TodoRepository(db, clock, tags);
    journal = JournalRepository(db, clock, tags);
    credit = CreditRepository(db, clock);
    subscriptions = SubscriptionRepository(db: db, clock: clock, ledger: ledger);
    insurances = InsuranceRepository(db: db, clock: clock, ledger: ledger);
    invoices = InvoiceRepository(db: db, ledger: ledger);
    attachments = attachmentService ?? AttachmentService(db: db, clock: clock);
    backup = BackupService(db, clock, attachments: attachments);
    export = ExportService(db, clock);
    dbEncryption = DbEncryptionService(keyStore ?? SecureEncryptionKeyStore());
    recycleBin = RecycleBinRepository(db, clock, attachments: attachments);
    notifications = LocalNotificationService();
    catchUp = CatchUpService(db: db, clock: clock, ledger: ledger);
    reminders = ReminderCoordinator(catchUp: catchUp, notifications: notifications);
    embedder = LazyBgeEmbedder();
    semantic = SemanticIndexService(db: db, clock: clock, embedder: embedder);
    ocr = OcrSaveService(db: db, clock: clock, ledger: ledger);
    aiAudit = AiAuditService(db: db, clock: clock, ledger: ledger, todo: todo, journal: journal);
    aiTools = AiToolExecutor(
      db: db,
      clock: clock,
      tags: tags,
      ledger: ledger,
      todo: todo,
      journal: journal,
      onPostCommit: (tool, hook, entityType, entityId) {
        if (hook == 'enqueueEmbedding') _scheduleEmbedding(entityType, entityId);
      },
    );
    ledger.onEmbeddingNeeded = _scheduleEmbedding;
    todo.onEmbeddingNeeded = _scheduleEmbedding;
    journal.onEmbeddingNeeded = _scheduleEmbedding;
    health.onEmbeddingNeeded = _scheduleEmbedding;
    aiConfigStore = AiConfigStore(aiStore ?? SecureKeyValueStore());
    aiHistory = AiChatHistoryStore(aiConfigStore.store);
    aiUsage = AiUsageStore(aiConfigStore.store);
    cloudSync = CloudSyncService(store: CloudSyncStore(syncStore ?? aiConfigStore.store), backup: backup);
    autoSync = AutoSyncCoordinator(
      settings: appSettings,
      clock: clock,
      revision: revision,
      runner: cloudSync.syncIncremental,
      cloudEnabled: () async => (await cloudSync.config()).enabled,
    );
    categorySuggester = CategorySuggester(db);
    aiChat = AiChatService(
      executor: aiTools,
      store: aiConfigStore,
      usageStore: aiUsage,
      clientFactory: (config, apiKey) => OpenAiCompatibleClient(
        baseUrl: config.baseUrl,
        apiKey: apiKey,
        model: config.model,
      ),
      contextProvider: (query) async {
        final hits = await semantic.search(query, limit: 5);
        return [for (final h in hits) ContextSnippet(entityType: h.entityType, text: h.chunkText)];
      },
      categorySuggester: categorySuggester,
    );
    ledger.onBudgetAlerts = (events) async {
      try {
        final cats = await db.select(db.categories).get();
        final catName = {for (final c in cats) c.id: c.name};
        final now = clock.now();
        for (final a in events) {
          final name = a.categoryId == 0 ? '总预算' : (catName[a.categoryId] ?? '分类 ${a.categoryId}');
          final key = (int.parse(monthKey(now).replaceAll('-', '')) % 1000) * 1000 + a.categoryId;
          await notifications.show(ReminderEvent(
            type: 'budget',
            entityId: a.categoryId,
            notificationId: 400000 + key,
            title: a.kind == 'over' ? '预算超支' : '预算接近上限',
            body: '$name：已用 ${Money.cents(a.spentCents).format(symbol: true)} / ${Money.cents(a.limitCents).format(symbol: true)}',
            at: now,
          ));
        }
      } catch (_) {}
    };
  }

  final AppDatabase db;
  final Clock clock;
  late final AppSettingsService appSettings;
  late final TimelineRepository timeline;
  late final AppLockService appLock;
  late final TagService tags;
  late final HealthRepository health;
  late final LedgerRepository ledger;
  late final RepaymentRepository repayment;
  late final TodoRepository todo;
  late final JournalRepository journal;
  late final CreditRepository credit;
  late final SubscriptionRepository subscriptions;
  late final InsuranceRepository insurances;
  late final InvoiceRepository invoices;
  late final BackupService backup;
  late final ExportService export;
  late final CloudSyncService cloudSync;
  late final AttachmentService attachments;
  late final AutoSyncCoordinator autoSync;
  late final DbEncryptionService dbEncryption;
  late final RecycleBinRepository recycleBin;
  late final LocalNotificationService notifications;
  late final CatchUpService catchUp;
  late final ReminderCoordinator reminders;
  late final AiAuditService aiAudit;
  late final AiToolExecutor aiTools;
  late final Embedder embedder;
  late final SemanticIndexService semantic;
  late final AiConfigStore aiConfigStore;
  late final AiChatHistoryStore aiHistory;
  late final AiUsageStore aiUsage;
  late final AiChatService aiChat;
  late final CategorySuggester categorySuggester;
  late final OcrSaveService ocr;

  /// 写入后异步向量化（失败不影响主流程；BGE 模型按需加载）。
  void _scheduleEmbedding(String entityType, int entityId) {
    scheduleMicrotask(() async {
      try {
        await semantic.indexEntity(entityType, entityId);
      } catch (_) {}
    });
  }

  /// 数据变更版本号：非 Stream 的汇总/列表页监听它刷新。
  final ValueNotifier<int> revision = ValueNotifier(0);
  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);
  final ValueNotifier<String> language = ValueNotifier<String>('system');

  void notifyChanged() => revision.value++;

  Future<void> dispose() async {
    autoSync.dispose();
    await db.close();
    revision.dispose();
    themeMode.dispose();
    language.dispose();
  }
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未挂载');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.services != services;
}

extension AppScopeContext on BuildContext {
  AppServices get services => AppScope.of(this);
}
