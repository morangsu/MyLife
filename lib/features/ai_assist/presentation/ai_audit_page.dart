import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
part 'ai_audit_page_parts.dart';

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

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<List<AiAuditLog>> _load(AppServices s) {
    return s.aiAudit.listAudits(entityType: _entityType, action: _action);
  }

  Future<void> _rollback(AiAuditLog log, {List<String>? fields}) => AiAuditPageParts(this).rollbackImpl(log, fields: fields);
  Future<List<String>?> _pickFields(List<String> restorable) => AiAuditPageParts(this).pickFieldsImpl(restorable);
  void _showDetail(AiAuditLog log) => AiAuditPageParts(this).showDetailImpl(log);
  Widget _buildEntityFilter(BuildContext context, PaperTheme t) => AiAuditPageParts(this).buildEntityFilterImpl(context, t);
  Widget _buildActionFilter(BuildContext context, PaperTheme t) => AiAuditPageParts(this).buildActionFilterImpl(context, t);
  Widget _buildAuditList(BuildContext context, PaperTheme t, List<AiAuditLog> list) => AiAuditPageParts(this).buildAuditListImpl(context, t, list);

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
            _buildEntityFilter(context, t),
            _buildActionFilter(context, t),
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
                  return _buildAuditList(context, t, list);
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
