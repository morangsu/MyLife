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

/// J-01 日记列表：一天一篇，按日期浏览；优化 8：心情/精力、字数、连续记录统计与那年今日。
/// Round 35：总览卡（强调色）/ 那年今日（次级底色）/ 日记记录列表（日期徽章 + 卡片）三层区分。
class JournalListPage extends StatefulWidget {
  const JournalListPage({super.key});

  @override
  State<JournalListPage> createState() => _JournalListPageState();
}

class _JournalListPageState extends State<JournalListPage> {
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
                  final now = s.clock.now();
                  final dates = {for (final j in list) j.localDate};
                  final streak = JournalRepository.currentStreak(dates, now);
                  final longest = JournalRepository.longestStreak(dates);
                  final totalWords = list.fold<int>(0, (a, j) => a + JournalRepository.wordCount(j.content));
                  final monthPrefix = monthKey(now);
                  final monthCount = list.where((j) => j.localDate.startsWith('$monthPrefix-')).length;
                  final suffix = '-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
                  final todayStr = localDate(now);
                  final onThisDay = list.where((j) => j.localDate.endsWith(suffix) && j.localDate.compareTo(todayStr) < 0).toList();

                  Widget stat(String label, String value, String unit) => Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: TextStyle(fontSize: 11, color: t.colors.text2)),
                            const SizedBox(height: 2),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(value, style: TextStyle(fontSize: 22, height: 1.1, fontWeight: FontWeight.w800, color: t.colors.accentStrong)),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(unit, style: TextStyle(fontSize: 10.5, color: t.colors.hint)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );

                  Widget card(Journal j) {
                    final tags = TagService.decode(j.tagsJson);
                    final moodEmoji = j.mood != null ? JournalRepository.moodEmojis[j.mood] : null;
                    final dt = DateTime.tryParse(j.localDate);
                    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
                    final dayStr = dt != null ? dt.day.toString().padLeft(2, '0') : j.localDate;
                    final monStr = dt != null ? '${dt.month}月' : '';
                    final weekStr = dt != null ? weekdays[dt.weekday - 1] : '';
                    return PaperCard(
                      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                      onTap: () => context.push('/journal/${j.localDate}'),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 50,
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: t.colors.surface2,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              children: [
                                Text(dayStr, style: TextStyle(fontSize: 19, height: 1.1, fontWeight: FontWeight.w800, color: t.colors.accentStrong)),
                                Text(monStr, style: TextStyle(fontSize: 10.5, color: t.colors.text2)),
                                if (moodEmoji != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(moodEmoji, style: const TextStyle(fontSize: 14))),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(j.localDate, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text)),
                                    if (weekStr.isNotEmpty) ...[
                                      const SizedBox(width: 6),
                                      Text(weekStr, style: TextStyle(fontSize: 11, color: t.colors.text3)),
                                    ],
                                    if (j.energy != null) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(color: t.colors.surface2, borderRadius: BorderRadius.circular(999)),
                                        child: Text('${AppStrings.of(context).tr('精力')} ${j.energy}/5', style: TextStyle(fontSize: 10, color: t.colors.text2)),
                                      ),
                                    ],
                                    const Spacer(),
                                    if (j.aiGenerated) ...[
                                      const PaperBadge(label: 'AI', kind: BadgeKind.accent),
                                      const SizedBox(width: 6),
                                    ],
                                    Text('${JournalRepository.wordCount(j.content)} 字', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  j.content.isEmpty ? AppStrings.of(context).tr('（空白）') : j.content,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13, color: t.colors.text2, height: 1.6),
                                ),
                                if (tags.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        for (final tag in tags)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(color: t.colors.accentSoft, borderRadius: BorderRadius.circular(999)),
                                            child: Text('#$tag', style: TextStyle(fontSize: 10.5, color: t.colors.accentStrong)),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                    children: [
                      // 1) 总览卡：主题强调底色，与下方日记条目明显区分
                      PaperCard(
                        color: t.colors.accentSoft,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.auto_stories_outlined, size: 17, color: t.colors.accentStrong),
                                const SizedBox(width: 6),
                                Text(AppStrings.of(context).tr('日记总览'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.accentStrong)),
                                const Spacer(),
                                PaperBadge(label: streak > 0 ? '${AppStrings.of(context).tr('连续')} $streak ${AppStrings.of(context).tr('天')}' : AppStrings.of(context).tr('记录生活'), kind: streak > 0 ? BadgeKind.accent : BadgeKind.neutral),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                stat(AppStrings.of(context).tr('累计'), '${list.length}', AppStrings.of(context).tr('篇')),
                                stat(AppStrings.of(context).tr('总字数'), '$totalWords', AppStrings.of(context).tr('字')),
                                stat(AppStrings.of(context).tr('最长连续'), '$longest', AppStrings.of(context).tr('天')),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('${AppStrings.of(context).tr('本月')} $monthCount ${AppStrings.of(context).tr('篇')} · ${AppStrings.of(context).tr('当前连续')} $streak ${AppStrings.of(context).tr('天')}', style: TextStyle(fontSize: 11, color: t.colors.text2)),
                          ],
                        ),
                      ),
                      if (onThisDay.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        // 2) 那年今日：次级底色 + 回忆徽章
                        PaperCard(
                          color: t.colors.surface2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.history, size: 16, color: t.colors.accentStrong),
                                  const SizedBox(width: 6),
                                  Text(AppStrings.of(context).tr('那年今日'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t.colors.text)),
                                  const Spacer(),
                                  PaperBadge(label: AppStrings.of(context).tr('回忆'), kind: BadgeKind.neutral),
                                ],
                              ),
                              const SizedBox(height: 6),
                              for (final j in onThisDay)
                                InkWell(
                                  onTap: () => context.push('/journal/${j.localDate}'),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: [
                                        Text(j.localDate, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.text2)),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            j.content.isEmpty ? '（空白）' : j.content.replaceAll('\n', ' '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12, color: t.colors.hint),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      // 3) 日记记录标题 + 条目列表
                      Row(
                        children: [
                          Text(AppStrings.of(context).tr('日记记录'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.colors.text)),
                          const SizedBox(width: 8),
                          PaperBadge(label: '${AppStrings.of(context).tr('共')} ${list.length} ${AppStrings.of(context).tr('篇')}', kind: BadgeKind.neutral),
                          const Spacer(),
                          Text(AppStrings.of(context).tr('按日期倒序'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (var i = 0; i < list.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        card(list[i]),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
