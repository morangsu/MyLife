import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/journal_repository.dart';
part 'journal_list_page_parts.dart';

/// J-01 日记列表：一天一篇，按日期浏览；优化 8：心情/精力、字数、连续记录统计与那年今日。
/// Round 35：总览卡（强调色）/ 那年今日（次级底色）/ 日记记录列表（日期徽章 + 卡片）三层区分。
class JournalListPage extends StatefulWidget {
  const JournalListPage({super.key});

  @override
  State<JournalListPage> createState() => _JournalListPageState();
}

class _JournalListPageState extends State<JournalListPage> {
  Widget _buildDiaryList(BuildContext context, PaperTheme t, List<Journal> list, AppServices s) =>
      JournalListPageParts(this).buildDiaryListImpl(context, t, list, s);

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton(
          onPressed: () => context.push('/journal/edit?date=${localDate(s.clock.now())}'),
          tooltip: AppStrings.of(context).tr('写日记'),
          child: const Icon(Icons.add),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('日记'),
              subtitle: AppStrings.of(context).tr('一天一篇 · 心情/精力 · 连续记录'),
              actions: [
                IconButton(
                  onPressed: () => context.push('/health'),
                  icon: const Icon(Icons.monitor_heart_outlined),
                  tooltip: AppStrings.of(context).tr('健康'),
                ),
              ],
            ),
            Expanded(
              child: StreamBuilder<List<Journal>>(
                stream: s.journal.watchAll(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有日记'),
                      hint: AppStrings.of(context).tr('写一篇吧，按日期存储，一天一篇'),
                      icon: Icons.menu_book_outlined,
                      action: FilledButton(
                        onPressed: () => context.push('/journal/edit?date=${localDate(s.clock.now())}'),
                        child: Text(AppStrings.of(context).tr('写日记')),
                      ),
                    );
                  }
                  return _buildDiaryList(context, t, list, s);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
