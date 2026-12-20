import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// A-07 / A-08 AI 审计日志与回滚：按实体/动作筛选；展示 before/after；回滚前比对版本，冲突时部分回滚。
class AiAuditPage extends StatefulWidget {
  const AiAuditPage({super.key});

  @override
  State<AiAuditPage> createState() => _AiAuditPageState();
}

class _AiAuditPageState extends State<AiAuditPage> {
  AppServices? _s;
  Future<List<AiAuditLog>>? _future;
  String? _entityType;
  String? _action;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = _load(s);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _load(_s!);
      setState(() {
        _future = next;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<List<AiAuditLog>> _load(AppServices s) {
    return s.aiAudit.listAudits(entityType: _entityType, action: _action);
  }

  Future<void> _rollback(AiAuditLog log, {List<String>? fields}) async {
    final s = _s!;
    final out = await s.aiAudit.rollback(log.id, fields: fields);
    if (!mounted) return;
    if (out.status == 'conflict' && fields == null && out.restorableFields.isNotEmpty) {
      final chosen = await _pickFields(out.restorableFields);
      if (chosen != null && chosen.isNotEmpty) {
        await _rollback(log, fields: chosen);
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(out.message)));
    s.notifyChanged();
  }

  Future<List<String>?> _pickFields(List<String> restorable) async {
    final chosen = <String>{...restorable};
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final t = PaperTheme.of(ctx);
          return AlertDialog(
            title: Text(AppStrings.of(context).tr('内容已被修改')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.of(context).tr('该内容在 AI 写入后已被修改，可选部分回滚或放弃；未被后续修改的字段仍可恢复。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                const SizedBox(height: 10),
                for (final f in restorable)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: chosen.contains(f),
                    title: Text(f, style: const TextStyle(fontSize: 13)),
                    onChanged: (v) => setLocal(() => v == true ? chosen.add(f) : chosen.remove(f)),
                  ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, null), child: Text(AppStrings.of(context).tr('放弃'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, chosen.toList()), child: Text(AppStrings.of(context).tr('部分回滚'))),
            ],
          );
        },
      ),
    );
  }

  void _showDetail(AiAuditLog log) {
    final t = PaperTheme.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${log.action} · ${log.entityType} #${log.entityId}', style: const TextStyle(fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('actor=${log.actor} · ${localDate(DateTime.fromMillisecondsSinceEpoch(log.createdAt))}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
              const SizedBox(height: 8),
              Text('before', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.text2)),
              Text(_pretty(log.beforeJson), style: TextStyle(fontSize: 12, color: t.colors.text2)),
              const SizedBox(height: 8),
              Text('after', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.text2)),
              Text(_pretty(log.afterJson), style: TextStyle(fontSize: 12, color: t.colors.text2)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('关闭'))),
        ],
      ),
    );
  }

  static String _pretty(String? json) {
    if (json == null) return '—';
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(json));
    } catch (_) {
      return json;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('AI 审计日志'), subtitle: AppStrings.of(context).tr('记录 AI 的每次写入，可追溯、可回滚'), showBack: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in [
                    (null, AppStrings.of(context).tr('全部实体')),
                    ('transaction', AppStrings.of(context).tr('账目')),
                    ('journal', AppStrings.of(context).tr('日记')),
                    ('todo', AppStrings.of(context).tr('待办')),
                    ('diet', AppStrings.of(context).tr('饮食')),
                    ('exercise', AppStrings.of(context).tr('运动')),
                    ('budget', AppStrings.of(context).tr('预算')),
                  ])
                    PaperPill(
                      label: item.$2,
                      selected: _entityType == item.$1,
                      onTap: () {
                        setState(() {
                          _entityType = item.$1;
                          _future = _load(_s!);
                        });
                      },
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final item in [(null, AppStrings.of(context).tr('全部动作')), ('create', 'create'), ('update', 'update')])
                    PaperPill(
                      label: item.$2,
                      selected: _action == item.$1,
                      onTap: () {
                        setState(() {
                          _action = item.$1;
                          _future = _load(_s!);
                        });
                      },
                    ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<AiAuditLog>>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有 AI 写入记录'),
                      hint: AppStrings.of(context).tr('AI 记账、写日记、改待办等操作会记录在这里'),
                      icon: Icons.history,
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final a = list[i];
                      final time = DateTime.fromMillisecondsSinceEpoch(a.createdAt);
                      final hh = time.hour.toString().padLeft(2, '0');
                      final mm = time.minute.toString().padLeft(2, '0');
                      return PaperCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        onTap: () => _showDetail(a),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                PaperBadge(label: a.action, kind: a.action == 'create' ? BadgeKind.accent : BadgeKind.neutral),
                                const SizedBox(width: 6),
                                Text('${a.entityType} #${a.entityId}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const Spacer(),
                                Text('${localDate(time)} $hh:$mm', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(_summary(a), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text('actor: ${a.actor}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                const Spacer(),
                                TextButton(
                                  onPressed: a.actor == 'ai' ? () => _rollback(a) : null,
                                  child: Text(AppStrings.of(context).tr('回滚'), style: TextStyle(fontSize: 12, color: a.actor == 'ai' ? t.colors.accentStrong : t.colors.hint)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _summary(AiAuditLog a) {
    final json = a.afterJson ?? a.beforeJson;
    if (json == null) return '—';
    try {
      final m = (jsonDecode(json) as Map).cast<String, dynamic>();
      if (m.containsKey('content')) return m['content'].toString();
      if (m.containsKey('title')) return m['title'].toString();
      if (m.containsKey('amount_cents')) return 'amount_cents = ${m['amount_cents']}';
      if (m.containsKey('limit_cents')) return 'limit_cents = ${m['limit_cents']}';
      return m.keys.join(', ');
    } catch (_) {
      return json;
    }
  }
}
