import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ai_chat_history.dart';
import '../domain/ai_chat_models.dart';

class _ChatEntry {
  final bool fromUser;
  final String text;
  final List<AiActionOutcome> actions;
  final List<AiToolCall> pending;
  final bool fallback;

  const _ChatEntry({
    required this.fromUser,
    required this.text,
    this.actions = const [],
    this.pending = const [],
    this.fallback = false,
  });
}

/// A-01 ~ A-06 AI 助手对话：自然语言 → 云端 AI（OpenAI 兼容后端）→ 工具白名单执行 + 即时撤销。
class AiChatPage extends StatefulWidget {
  const AiChatPage({super.key});

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<_ChatEntry> _entries = [];
  bool _sending = false;
  AppServices? _s;
  bool _historyLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      if (!_historyLoaded) {
        _historyLoaded = true;
        _restoreHistory(s);
      }
    }
  }

  Future<void> _restoreHistory(AppServices s) async {
    try {
      final list = await s.aiHistory.load();
      if (!mounted || list.isEmpty) return;
      setState(() {
        _entries.addAll([for (final e in list) _ChatEntry(fromUser: e.fromUser, text: e.text)]);
      });
      _scrollBottom();
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      await _s!.aiHistory.save([for (final e in _entries) AiChatHistoryEntry(fromUser: e.fromUser, text: e.text)]);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  Future<void> _send([String? preset]) async {
    final s = context.services;
    final text = (preset ?? _ctrl.text).trim();
    if (text.isEmpty || _sending) return;
    _ctrl.clear();
    final history = <AiChatMessage>[
      for (final e in _entries) AiChatMessage(role: e.fromUser ? 'user' : 'assistant', content: e.text),
    ];
    setState(() {
      _entries.add(_ChatEntry(fromUser: true, text: text));
      _sending = true;
    });
    _scrollBottom();
    _persist();
    final reply = await s.aiChat.send(text, history: history);
    if (!mounted) return;
    setState(() {
      _entries.add(_ChatEntry(
        fromUser: false,
        text: reply.reply,
        actions: reply.actions,
        pending: reply.pendingActions,
        fallback: reply.fallback,
      ));
      _sending = false;
    });
    _persist();
    _scrollBottom();
  }

  Future<void> _confirmPending(int index) async {
    final s = _s!;
    if (index < 0 || index >= _entries.length) return;
    final entry = _entries[index];
    if (entry.pending.isEmpty) return;
    final outcomes = await s.aiChat.executeActions(entry.pending);
    s.notifyChanged();
    if (!mounted) return;
    setState(() {
      _entries[index] = _ChatEntry(fromUser: false, text: entry.text, actions: outcomes, fallback: entry.fallback);
    });
    _scrollBottom();
  }

  Future<void> _undo(AiActionOutcome action) async {
    final s = context.services;
    final auditId = action.auditId;
    if (auditId == null) return;
    final out = await s.aiAudit.rollback(auditId);
    if (!mounted) return;
    if (out.status == 'conflict' && out.restorableFields.isNotEmpty) {
      final chosen = await _pickFields(out.restorableFields);
      if (chosen != null && chosen.isNotEmpty) {
        final partial = await s.aiAudit.rollback(auditId, fields: chosen);
        s.notifyChanged();
        _snack(partial.message);
        return;
      }
      if (chosen == null) return;
    }
    s.notifyChanged();
    _snack(out.message);
  }

  Future<List<String>?> _pickFields(List<String> restorable) {
    final chosen = <String>{...restorable};
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('内容已被修改'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('该内容在 AI 写入后已被修改，可选部分回滚或放弃。', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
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
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('放弃')),
            FilledButton(onPressed: () => Navigator.pop(ctx, chosen.toList()), child: const Text('部分回滚')),
          ],
        ),
      ),
    );
  }

  void _snack(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: 'AI 助手',
              subtitle: '云端 AI · 工具白名单 · 可撤销',
              showBack: true,
              actions: [
                IconButton(onPressed: () => context.push('/ai/audit'), icon: const Icon(Icons.history), tooltip: 'AI 审计日志'),
                IconButton(onPressed: () => context.push('/ai/settings'), icon: const Icon(Icons.settings_outlined), tooltip: 'AI 设置'),
              ],
            ),
            Expanded(
              child: _entries.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      children: [
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('我可以帮你', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 8),
                              Text('· 记账：说“午饭 30”，生成一笔 AI 支出（可即时撤销）', style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              Text('· 写日记草稿：当天已有日记时追加合并，不重复新建', style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              Text('· 看待办、改待办截止日、设预算上限', style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              Text('· 检索/整理你本地的账目、待办、日记片段', style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              const SizedBox(height: 10),
                              Text('账号、登录、密钥、授权开关与删除等操作不会由 AI 执行，请你自己在界面完成。', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: _entries.length + (_sending ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (i >= _entries.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                                const SizedBox(width: 10),
                                Text('AI 正在思考…', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ],
                            ),
                          );
                        }
                        final e = _entries[i];
                        return e.fromUser ? _userBubble(t, e.text) : _aiBubble(t, e);
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in const ['午饭 30', '本月餐饮花了多少', '写今天的日记', '整理账目'])
                    PaperPill(label: q, onTap: _sending ? null : () => _send(q)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(hintText: '和 AI 说点什么…（如：午饭 30）'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _sending ? null : () => _send(), child: const Text('发送')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _userBubble(PaperTheme t, String text) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(top: 10, left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: t.colors.accentSoft,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Text(text, style: TextStyle(fontSize: 13, height: 1.6, color: t.colors.accentStrong)),
      ),
    );
  }

  Widget _aiBubble(PaperTheme t, _ChatEntry e) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10, right: 30),
        child: PaperCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.text.isEmpty ? '（无回复文本）' : e.text, style: TextStyle(fontSize: 13, height: 1.7, color: t.colors.text)),
              if (e.pending.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: t.colors.accentSoft, borderRadius: BorderRadius.circular(10)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('AI 想要执行 ${e.pending.length} 项写入（二次确认已开启）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.accentStrong)),
                      const SizedBox(height: 4),
                      for (final c in e.pending) Text('· ${c.tool}', style: TextStyle(fontSize: 12, color: t.colors.text2)),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () {
                              final idx = _entries.indexOf(e);
                              if (idx >= 0) setState(() => _entries[idx] = _ChatEntry(fromUser: false, text: e.text));
                            },
                            child: const Text('取消', style: TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            onPressed: () {
                              final idx = _entries.indexOf(e);
                              if (idx >= 0) _confirmPending(idx);
                            },
                            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                            child: const Text('确认执行', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              for (final a in e.actions) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: t.colors.surface2,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(a.ok ? Icons.check_circle_outline : Icons.error_outline, size: 16, color: a.ok ? t.colors.success : t.colors.danger),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(a.message, style: TextStyle(fontSize: 12, color: a.ok ? t.colors.text2 : t.colors.danger)),
                      ),
                      if (a.ok && a.auditId != null)
                        TextButton(
                          onPressed: () => _undo(a),
                          style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 6)),
                          child: const Text('撤销', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
