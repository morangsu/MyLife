part of 'ai_chat_page.dart';

/// AI 对话页：用户/AI 气泡 UI（从页面拆出）。
extension AiChatPageBubbles on _AiChatPageState {
  Widget userBubbleImpl(PaperTheme t, String text) {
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

  Widget aiBubbleImpl(PaperTheme t, _ChatEntry e, int entryIndex) {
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
                                applyState(() => _entries[idx] = _ChatEntry(fromUser: false, text: e.text, fallback: e.fallback, usage: e.usage));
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
