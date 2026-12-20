import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ai_chat_history.dart';
import '../data/ai_config_store.dart';
import '../domain/ai_chat_models.dart';
import '../domain/ai_cost.dart';

class _ChatEntry {
  final bool fromUser;
  final String text;
  final List<AiActionOutcome> actions;
  final List<AiToolCall> pending;
  final bool fallback;
  final AiUsage? usage;

  const _ChatEntry({
    required this.fromUser,
    required this.text,
    this.actions = const [],
    this.pending = const [],
    this.fallback = false,
    this.usage,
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
  bool _cancelling = false;
  AiCancelToken? _cancelToken;
  String _streamingText = '';
  AiConfig _aiConfig = const AiConfig();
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
      _refreshConfig(s);
    }
  }

  Future<void> _refreshConfig(AppServices s) async {
    try {
      final cfg = await s.aiConfigStore.loadConfig();
      if (mounted) setState(() => _aiConfig = cfg);
    } catch (_) {}
  }

  Future<void> _restoreHistory(AppServices s) async {
    try {
      final list = await s.aiHistory.load();
      if (!mounted || list.isEmpty) return;
      setState(() {
        _entries.addAll([
          for (final e in list)
            _ChatEntry(
              fromUser: e.fromUser,
              text: e.text,
              actions: e.actions,
              pending: e.pending,
              fallback: e.fallback,
              usage: e.usage,
            ),
        ]);
      });
      _scrollBottom();
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      await _s!.aiHistory.save([
        for (final e in _entries)
          AiChatHistoryEntry(
            fromUser: e.fromUser,
            text: e.text,
            actions: e.actions,
            pending: e.pending,
            fallback: e.fallback,
            usage: e.usage,
          ),
      ]);
    } catch (_) {}
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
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
    try {
      _aiConfig = await s.aiConfigStore.loadConfig();
    } catch (_) {}
    final token = AiCancelToken();
    setState(() {
      _entries.add(_ChatEntry(fromUser: true, text: text));
      _sending = true;
      _cancelling = false;
      _cancelToken = token;
      _streamingText = '';
    });
    _scrollBottom();
    await _persist();
    try {
      await for (final ev in s.aiChat.sendStream(text, history: history, cancelToken: token)) {
        if (!mounted) return;
        if (ev is AiChatStreamDelta) {
          setState(() => _streamingText += ev.text);
          _scrollBottom();
        } else if (ev is AiChatStreamDone) {
          final reply = ev.reply;
          setState(() {
            _entries.add(_ChatEntry(
              fromUser: false,
              text: reply.reply,
              actions: reply.actions,
              pending: reply.pendingActions,
              fallback: reply.fallback,
              usage: reply.usage,
            ));
            _sending = false;
            _cancelling = false;
            _cancelToken = null;
            _streamingText = '';
          });
          await _persist();
          _scrollBottom();
          return;
        } else if (ev is AiChatStreamCancelled) {
          final partial = (ev.partialText.isNotEmpty ? ev.partialText : _streamingText).trim();
          final content = partial.isEmpty ? AppStrings.of(context).tr('已取消生成。') : '$partial\n\n（已取消生成）';
          setState(() {
            _entries.add(_ChatEntry(fromUser: false, text: content, fallback: true));
            _sending = false;
            _cancelling = false;
            _cancelToken = null;
            _streamingText = '';
          });
          await _persist();
          _scrollBottom();
          return;
        }
      }
      if (!mounted) return;
      if (_sending) {
        setState(() {
          _entries.add(_ChatEntry(fromUser: false, text: AppStrings.of(context).tr('AI 未返回完整结果，请重试。'), fallback: true));
          _sending = false;
          _cancelling = false;
          _cancelToken = null;
          _streamingText = '';
        });
        await _persist();
      }
    } catch (e) {
      if (!mounted) return;
      final partial = _streamingText.trim();
      final cancelled = token.isCancelled;
      final msg = cancelled
          ? (partial.isEmpty ? AppStrings.of(context).tr('已取消生成。') : '$partial\n\n（已取消生成）')
          : '${AppStrings.of(context).tr('AI 调用失败：')}$e';
      setState(() {
        _entries.add(_ChatEntry(fromUser: false, text: msg, fallback: true));
        _sending = false;
        _cancelling = false;
        _cancelToken = null;
        _streamingText = '';
      });
      await _persist();
      _scrollBottom();
    }
  }

  void _cancel() {
    if (!_sending || _cancelling) return;
    setState(() => _cancelling = true);
    _cancelToken?.cancel();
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
      _entries[index] = _ChatEntry(
        fromUser: false,
        text: entry.text,
        actions: outcomes,
        pending: const [],
        fallback: entry.fallback,
        usage: entry.usage,
      );
    });
    await _persist();
    _scrollBottom();
  }

  Future<void> _undo(int entryIndex, int actionIndex) async {
    final s = context.services;
    if (entryIndex < 0 || entryIndex >= _entries.length) return;
    final entry = _entries[entryIndex];
    if (actionIndex < 0 || actionIndex >= entry.actions.length) return;
    final action = entry.actions[actionIndex];
    final auditId = action.auditId;
    if (auditId == null || action.undone) return;
    final out = await s.aiAudit.rollback(auditId);
    if (!mounted) return;
    var undone = out.status == 'rolled_back';
    if (out.status == 'conflict' && out.restorableFields.isNotEmpty) {
      final chosen = await _pickFields(out.restorableFields);
      if (chosen == null || chosen.isEmpty) return;
      final partial = await s.aiAudit.rollback(auditId, fields: chosen);
      s.notifyChanged();
      _snack(partial.message);
      undone = partial.status == 'rolled_back' || partial.status == 'partial';
    } else {
      s.notifyChanged();
      _snack(out.message);
    }
    if (undone && mounted) {
      _markActionUndone(entryIndex, actionIndex);
      await _persist();
    }
  }

  void _markActionUndone(int entryIndex, int actionIndex) {
    if (entryIndex < 0 || entryIndex >= _entries.length) return;
    final e = _entries[entryIndex];
    if (actionIndex < 0 || actionIndex >= e.actions.length) return;
    final actions = [...e.actions];
    actions[actionIndex] = actions[actionIndex].copyWith(undone: true);
    setState(() {
      _entries[entryIndex] = _ChatEntry(
        fromUser: e.fromUser,
        text: e.text,
        actions: actions,
        pending: e.pending,
        fallback: e.fallback,
        usage: e.usage,
      );
    });
  }

  Future<List<String>?> _pickFields(List<String> restorable) {
    final chosen = <String>{...restorable};
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(AppStrings.of(context).tr('内容已被修改')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppStrings.of(context).tr('该内容在 AI 写入后已被修改，可选部分回滚或放弃。'), style: TextStyle(fontSize: 12)),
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
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: Text(AppStrings.of(context).tr('放弃'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, chosen.toList()), child: Text(AppStrings.of(context).tr('部分回滚'))),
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
              title: AppStrings.of(context).tr('AI 助手'),
              subtitle: AppStrings.of(context).tr('云端 AI · 工具白名单 · 可撤销'),
              showBack: true,
              actions: [
                IconButton(onPressed: () => context.push('/ai/audit'), icon: const Icon(Icons.history), tooltip: AppStrings.of(context).tr('AI 审计日志')),
                IconButton(onPressed: () => context.push('/ai/settings'), icon: const Icon(Icons.settings_outlined), tooltip: AppStrings.of(context).tr('AI 设置')),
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
                              Text(AppStrings.of(context).tr('我可以帮你'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 8),
                              Text(AppStrings.of(context).tr('· 记账：说“午饭 30”，生成一笔 AI 支出（可即时撤销）'), style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              Text(AppStrings.of(context).tr('· 写日记草稿：当天已有日记时追加合并，不重复新建'), style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              Text(AppStrings.of(context).tr('· 看待办、改待办截止日、设预算上限'), style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              Text(AppStrings.of(context).tr('· 检索/整理你本地的账目、待办、日记片段'), style: TextStyle(fontSize: 13, height: 1.8, color: t.colors.text2)),
                              const SizedBox(height: 10),
                              Text(AppStrings.of(context).tr('账号、登录、密钥、授权开关与删除等操作不会由 AI 执行，请你自己在界面完成。'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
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
                          if (_streamingText.isNotEmpty) {
                            return _aiBubble(t, _ChatEntry(fromUser: false, text: _streamingText), -1);
                          }
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                                const SizedBox(width: 10),
                                Text(_cancelling ? AppStrings.of(context).tr('正在取消…') : AppStrings.of(context).tr('AI 正在思考…'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ],
                            ),
                          );
                        }
                        final e = _entries[i];
                        return e.fromUser ? _userBubble(t, e.text) : _aiBubble(t, e, i);
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in [AppStrings.of(context).tr('午饭 30'), AppStrings.of(context).tr('本月餐饮花了多少'), AppStrings.of(context).tr('写今天的日记'), AppStrings.of(context).tr('整理账目')])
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
                      decoration: InputDecoration(hintText: AppStrings.of(context).tr('和 AI 说点什么…（如：午饭 30）')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_sending)
                    OutlinedButton(onPressed: _cancelling ? null : _cancel, child: Text(_cancelling ? AppStrings.of(context).tr('取消中…') : AppStrings.of(context).tr('取消请求')))
                  else
                    FilledButton(onPressed: () => _send(), child: Text(AppStrings.of(context).tr('发送'))),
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

  Widget _aiBubble(PaperTheme t, _ChatEntry e, int entryIndex) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10, right: 30),
        child: PaperCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.text.isEmpty ? AppStrings.of(context).tr('（无回复文本）') : e.text, style: TextStyle(fontSize: 13, height: 1.7, color: t.colors.text)),
              if (e.usage != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${AppStrings.of(context).tr('用量 ')}${e.usage!.totalTokens}${AppStrings.of(context).tr(' tokens · 估算 ')}${formatAiCostYuan(estimateAiCostYuan(promptTokens: e.usage!.promptTokens, completionTokens: e.usage!.completionTokens, inputPricePerMillion: _aiConfig.inputPricePerMillion, outputPricePerMillion: _aiConfig.outputPricePerMillion))}',
                  style: TextStyle(fontSize: 11, color: t.colors.hint),
                ),
              ],
              if (e.pending.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: t.colors.accentSoft, borderRadius: BorderRadius.circular(10)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${AppStrings.of(context).tr('AI 想要执行 ')}${e.pending.length}${AppStrings.of(context).tr(' 项写入（二次确认已开启）')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.accentStrong)),
                      const SizedBox(height: 4),
                      for (final c in e.pending) Text('· ${c.tool}', style: TextStyle(fontSize: 12, color: t.colors.text2)),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () {
                              final idx = entryIndex >= 0 ? entryIndex : _entries.indexOf(e);
                              if (idx >= 0) {
                                setState(() => _entries[idx] = _ChatEntry(fromUser: false, text: e.text, fallback: e.fallback, usage: e.usage));
                                _persist();
                              }
                            },
                            child: Text(AppStrings.of(context).tr('取消'), style: const TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            onPressed: () {
                              final idx = entryIndex >= 0 ? entryIndex : _entries.indexOf(e);
                              if (idx >= 0) _confirmPending(idx);
                            },
                            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                            child: Text(AppStrings.of(context).tr('确认执行'), style: const TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              for (var ai = 0; ai < e.actions.length; ai++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: t.colors.surface2,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(e.actions[ai].ok ? Icons.check_circle_outline : Icons.error_outline, size: 16, color: e.actions[ai].ok ? t.colors.success : t.colors.danger),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(e.actions[ai].message + (e.actions[ai].undone ? AppStrings.of(context).tr('（已撤销）') : ''), style: TextStyle(fontSize: 12, color: e.actions[ai].ok ? t.colors.text2 : t.colors.danger)),
                        ),
                        if (e.actions[ai].ok && e.actions[ai].auditId != null && !e.actions[ai].undone)
                          TextButton(
                            onPressed: entryIndex >= 0 ? () => _undo(entryIndex, ai) : null,
                            style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 6)),
                            child: Text(AppStrings.of(context).tr('撤销'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
