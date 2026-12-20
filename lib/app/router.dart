import 'package:go_router/go_router.dart';

import '../features/credit/presentation/bill_detail_page.dart';
import '../features/health/presentation/diet_edit_page.dart';
import '../features/health/presentation/diet_list_page.dart';
import '../features/health/presentation/exercise_edit_page.dart';
import '../features/health/presentation/exercise_list_page.dart';
import '../features/health/presentation/food_library_page.dart';
import '../features/health/presentation/health_home_page.dart';
import '../features/health/presentation/health_settings_page.dart';
import '../features/credit/presentation/bills_page.dart';
import '../features/credit/presentation/card_edit_page.dart';
import '../features/credit/presentation/cards_page.dart';
import '../features/insurance/presentation/insurance_list_page.dart';
import '../features/insurance/presentation/insurance_new_page.dart';
import '../features/invoice/presentation/invoice_list_page.dart';
import '../features/journal/presentation/journal_edit_page.dart';
import '../features/journal/presentation/journal_list_page.dart';
import '../features/journal/presentation/journal_view_page.dart';
import '../features/ledger/presentation/budgets_page.dart';
import '../features/ledger/presentation/categories_page.dart';
import '../features/ledger/presentation/ledger_page.dart';
import '../features/ledger/presentation/reports_page.dart';
import '../features/ledger/presentation/transaction_detail_page.dart';
import '../features/ledger/presentation/transaction_edit_page.dart';
import '../features/ai_assist/presentation/ai_audit_page.dart';
import '../features/ai_assist/presentation/ai_chat_page.dart';
import '../features/ai_assist/presentation/ai_settings_page.dart';
import '../features/notifications/presentation/reminders_page.dart';
import '../features/ocr/presentation/receipt_scan_page.dart';
import '../features/recycle_bin/presentation/recycle_bin_page.dart';
import '../features/semantic/presentation/semantic_index_page.dart';
import '../features/subscription/presentation/subscription_list_page.dart';
import '../features/subscription/presentation/subscription_new_page.dart';
import '../features/repayment/presentation/repayment_detail_page.dart';
import '../features/repayment/presentation/repayment_list_page.dart';
import '../features/repayment/presentation/repayment_new_page.dart';
import '../features/settings/presentation/about_page.dart';
import '../features/settings/presentation/backup_page.dart';
import '../features/settings/presentation/cloud_sync_page.dart';
import '../features/settings/presentation/sync_key_scan_page.dart';
import '../features/settings/presentation/db_encryption_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/timeline/presentation/search_page.dart';
import '../features/timeline/presentation/tags_page.dart';
import '../features/timeline/presentation/timeline_page.dart';
import '../features/todo/presentation/todo_edit_page.dart';
import '../features/todo/presentation/todo_list_page.dart';
import 'app_shell.dart';

GoRouter buildRouter() {
  return GoRouter(
    initialLocation: '/timeline',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        // 五个分支顺序必须与 AppShell._dests 一致：记账 / 回本 / 时间轴（居中）/ 待办 / 日记
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/ledger', builder: (c, s) => const LedgerPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/repayment', builder: (c, s) => const RepaymentListPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/timeline', builder: (c, s) => const TimelinePage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/todo', builder: (c, s) => const TodoListPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/journal', builder: (c, s) => const JournalListPage()),
          ]),
        ],
      ),
      // 记账
      GoRoute(path: '/ledger/new', builder: (c, s) => const TransactionEditPage()),
      GoRoute(
        path: '/ledger/:id',
        builder: (c, s) => TransactionDetailPage(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/ledger/:id/edit',
        builder: (c, s) => TransactionEditPage(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/ledger/:id/refund',
        builder: (c, s) => TransactionEditPage(
          refundOfId: int.parse(s.pathParameters['id']!),
        ),
      ),
      GoRoute(path: '/budgets', builder: (c, s) => const BudgetsPage()),
      GoRoute(path: '/categories', builder: (c, s) => const CategoriesPage()),
      GoRoute(path: '/reports', builder: (c, s) => const ReportsPage()),
      // 回本
      GoRoute(path: '/repayment/new', builder: (c, s) => const RepaymentNewPage()),
      GoRoute(
        path: '/repayment/:id',
        builder: (c, s) => RepaymentDetailPage(id: int.parse(s.pathParameters['id']!)),
      ),
      // 待办
      GoRoute(path: '/todo/new', builder: (c, s) => const TodoEditPage()),
      GoRoute(
        path: '/todo/:id/edit',
        builder: (c, s) => TodoEditPage(id: int.parse(s.pathParameters['id']!)),
      ),
      // 日记
      GoRoute(
        path: '/journal/edit',
        builder: (c, s) => JournalEditPage(date: s.uri.queryParameters['date']),
      ),
      GoRoute(
        path: '/journal/:date',
        builder: (c, s) => JournalViewPage(date: s.pathParameters['date']!),
      ),
      // 信用卡
      GoRoute(path: '/credit', builder: (c, s) => const CreditCardsPage()),
      GoRoute(path: '/credit/new', builder: (c, s) => const CreditCardEditPage()),
      GoRoute(
        path: '/credit/:id',
        builder: (c, s) => CreditBillsPage(cardId: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/credit/:id/edit',
        builder: (c, s) => CreditCardEditPage(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/credit/bill/:billId',
        builder: (c, s) => BillDetailPage(billId: int.parse(s.pathParameters['billId']!)),
      ),
      // 时间轴 / 搜索 / 标签
      GoRoute(path: '/tags', builder: (c, s) => const TagsPage()),
      GoRoute(path: '/search', builder: (c, s) => const SearchPage()),
      // 设置
      GoRoute(path: '/settings', builder: (c, s) => const SettingsPage()),
      GoRoute(path: '/settings/backup', builder: (c, s) => const BackupPage()),
      GoRoute(path: '/settings/encryption', builder: (c, s) => const DbEncryptionPage()),
      GoRoute(path: '/settings/cloud-sync', builder: (c, s) => const CloudSyncPage()),
      GoRoute(
        path: '/settings/cloud-sync/scan',
        builder: (c, s) => const SyncKeyScanPage(),
      ),
      GoRoute(path: '/settings/about', builder: (c, s) => const AboutPage()),
      GoRoute(path: '/reminders', builder: (c, s) => const RemindersPage()),
      GoRoute(path: '/trash', builder: (c, s) => const RecycleBinPage()),
      GoRoute(path: '/ai', builder: (c, s) => const AiChatPage()),
      GoRoute(path: '/ai/settings', builder: (c, s) => const AiSettingsPage()),
      GoRoute(path: '/ai/audit', builder: (c, s) => const AiAuditPage()),
      GoRoute(path: '/semantic', builder: (c, s) => const SemanticIndexPage()),
      GoRoute(path: '/ocr', builder: (c, s) => ReceiptScanPage(initialImage: s.uri.queryParameters['image'])),
      GoRoute(path: '/subscriptions', builder: (c, s) => const SubscriptionListPage()),
      GoRoute(path: '/subscriptions/new', builder: (c, s) => const SubscriptionNewPage()),
      GoRoute(path: '/insurance', builder: (c, s) => const InsuranceListPage()),
      GoRoute(path: '/insurance/new', builder: (c, s) => const InsuranceNewPage()),
      GoRoute(path: '/invoices', builder: (c, s) => const InvoiceListPage()),
      // 健康：饮食/运动（本地食物库，无在线数据）
      GoRoute(path: '/health', builder: (c, s) => const HealthHomePage()),
      GoRoute(path: '/health/diet', builder: (c, s) => const DietListPage()),
      GoRoute(
        path: '/health/diet/new',
        builder: (c, s) => DietEditPage(initialDate: s.uri.queryParameters['date']),
      ),
      GoRoute(
        path: '/health/diet/edit/:id',
        builder: (c, s) => DietEditPage(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(path: '/health/exercise', builder: (c, s) => const ExerciseListPage()),
      GoRoute(
        path: '/health/exercise/new',
        builder: (c, s) => ExerciseEditPage(initialDate: s.uri.queryParameters['date']),
      ),
      GoRoute(
        path: '/health/exercise/edit/:id',
        builder: (c, s) => ExerciseEditPage(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(path: '/health/foods', builder: (c, s) => const FoodLibraryPage()),
      GoRoute(path: '/health/settings', builder: (c, s) => const HealthSettingsPage()),
    ],
  );
}
