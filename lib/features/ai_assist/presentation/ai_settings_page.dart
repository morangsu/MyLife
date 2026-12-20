import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/security/url_safety.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ai_config_store.dart';
import '../domain/ai_cost.dart';
import '../data/ai_usage_store.dart';

/// A-09 AI 设置：总开关、后端（OpenAI 兼容）、模型、API Key（安全存储）、日记可读范围。
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key});

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  AppServices? _s;
  final _baseUrlCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();
  final _inputPriceCtrl = TextEditingController();
  final _outputPriceCtrl = TextEditingController();
  bool _enabled = true;
  bool _journalReadable = true;
  bool _healthReadable = true;
  bool _confirmWrites = false;
  bool _hasKey = false;
  AiUsageTotals _usage = const AiUsageTotals();
  bool _busy = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _load(s);
    }
  }

  Future<void> _load(AppServices s) async {
    final config = await s.aiConfigStore.loadConfig();
    final hasKey = await s.aiConfigStore.hasApiKey();
    final usage = await s.aiUsage.load();
    if (!mounted) return;
    setState(() {
      _enabled = config.enabled;
      _baseUrlCtrl.text = config.baseUrl;
      _modelCtrl.text = config.model;
      _inputPriceCtrl.text = config.inputPricePerMillion.toString();
      _outputPriceCtrl.text = config.outputPricePerMillion.toString();
      _journalReadable = config.journalReadable;
      _healthReadable = config.healthReadable;
      _confirmWrites = config.confirmWrites;
      _hasKey = hasKey;
      _usage = usage;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _keyCtrl.dispose();
    _inputPriceCtrl.dispose();
    _outputPriceCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _save() async {
    final s = _s!;
    final baseUrl = _baseUrlCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    if (!isTlsOrLoopbackUrl(baseUrl)) {
      _snack(AppStrings.of(context).tr('Base URL 必须使用 HTTPS（仅 localhost / 127.0.0.1 允许 HTTP）'));
      return;
    }
    if (model.isEmpty) {
      _snack(AppStrings.of(context).tr('模型名不能为空'));
      return;
    }
    final inputPrice = double.tryParse(_inputPriceCtrl.text.trim());
    final outputPrice = double.tryParse(_outputPriceCtrl.text.trim());
    if (inputPrice == null || outputPrice == null || inputPrice < 0 || outputPrice < 0) {
      _snack(AppStrings.of(context).tr('输入/输出单价需为不小于 0 的数字'));
      return;
    }
    setState(() => _busy = true);
    try {
      await s.aiConfigStore.saveConfig(AiConfig(
        enabled: _enabled,
        baseUrl: baseUrl,
        model: model,
        journalReadable: _journalReadable,
        healthReadable: _healthReadable,
        inputPricePerMillion: inputPrice,
        outputPricePerMillion: outputPrice,
        confirmWrites: _confirmWrites,
      ));
      if (_keyCtrl.text.trim().isNotEmpty) {
        await s.aiConfigStore.saveApiKey(_keyCtrl.text);
        _keyCtrl.clear();
      }
      final hasKey = await s.aiConfigStore.hasApiKey();
      if (mounted) {
        setState(() {
          _busy = false;
          _hasKey = hasKey;
        });
      }
      s.notifyChanged();
      _snack(AppStrings.of(context).tr('AI 设置已保存'));
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('${AppStrings.of(context).tr('保存失败：')}$e');
    }
  }

  double _estimatedUsageCost() => estimateAiCostYuan(
        promptTokens: _usage.promptTokens,
        completionTokens: _usage.completionTokens,
        inputPricePerMillion: double.tryParse(_inputPriceCtrl.text.trim()) ?? 0,
        outputPricePerMillion: double.tryParse(_outputPriceCtrl.text.trim()) ?? 0,
      );

  Future<void> _clearHistory() async {
    await _s!.aiHistory.clear();
    _snack(AppStrings.of(context).tr('已清空 AI 对话记录'));
  }

  Future<void> _clearUsage() async {
    await _s!.aiUsage.clear();
    if (mounted) setState(() => _usage = const AiUsageTotals());
    _snack(AppStrings.of(context).tr('已清空 AI 用量统计'));
  }

  Future<void> _clearKey() async {
    final s = _s!;
    await s.aiConfigStore.saveApiKey('');
    setState(() => _hasKey = false);
    _snack(AppStrings.of(context).tr('已清除 API Key'));
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('AI 设置'), subtitle: AppStrings.of(context).tr('云端 AI（OpenAI 兼容后端）'), showBack: true),
            Expanded(
              child: !_loaded
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      children: [
                        PaperCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Column(
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(AppStrings.of(context).tr('AI 总开关'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                subtitle: Text(AppStrings.of(context).tr('关闭后 AI 助手不联网；本地记账/回本/待办/日记不受影响'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                value: _enabled,
                                onChanged: (v) => setState(() => _enabled = v),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(AppStrings.of(context).tr('AI 可读范围：允许读取日记片段'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                subtitle: Text(AppStrings.of(context).tr('关闭后检索上下文会过滤掉日记（账目/待办仍可读）'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                value: _journalReadable,
                                onChanged: (v) => setState(() => _journalReadable = v),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(AppStrings.of(context).tr('AI 可读范围：允许读取健康/饮食/运动记录'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                subtitle: Text(AppStrings.of(context).tr('关闭后检索上下文会过滤掉饮食与运动片段'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                value: _healthReadable,
                                onChanged: (v) => setState(() => _healthReadable = v),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(AppStrings.of(context).tr('AI 写操作二次确认'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                subtitle: Text(AppStrings.of(context).tr('开启后 AI 的写入先展示，需你点“确认执行”才落库（默认关）'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                value: _confirmWrites,
                                onChanged: (v) => setState(() => _confirmWrites = v),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(AppStrings.of(context).tr('后端配置（OpenAI 兼容，默认 DeepSeek）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 10),
                              TextField(controller: _baseUrlCtrl, decoration: const InputDecoration(labelText: 'Base URL', hintText: 'https://api.deepseek.com')),
                              const SizedBox(height: 10),
                              TextField(controller: _modelCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('模型'), hintText: 'deepseek-chat')),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _inputPriceCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(labelText: AppStrings.of(context).tr('输入单价（元/百万 tokens）'), hintText: '2.0'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _outputPriceCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(labelText: AppStrings.of(context).tr('输出单价（元/百万 tokens）'), hintText: '3.0'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(AppStrings.of(context).tr('单价仅用于本地费用估算，可按实际服务商账单修改'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _keyCtrl,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: 'API Key',
                                  hintText: _hasKey ? AppStrings.of(context).tr('已保存（留空不修改）') : AppStrings.of(context).tr('尚未配置'),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(_hasKey ? Icons.verified_user_outlined : Icons.key_off_outlined, size: 16, color: _hasKey ? t.colors.success : t.colors.hint),
                                  const SizedBox(width: 6),
                                  Text(_hasKey ? AppStrings.of(context).tr('API Key 已保存在本机安全存储') : AppStrings.of(context).tr('尚未配置 API Key'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                  const Spacer(),
                                  if (_hasKey)
                                    TextButton(onPressed: _clearKey, style: TextButton.styleFrom(foregroundColor: t.colors.danger), child: Text(AppStrings.of(context).tr('清除密钥'), style: const TextStyle(fontSize: 12))),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(AppStrings.of(context).tr('用量统计（本机累计，费用为本地估算）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                              const SizedBox(height: 6),
                              Text('${AppStrings.of(context).tr('调用 ')}${_usage.requests}${AppStrings.of(context).tr(' 次 · Prompt tokens ')}${_usage.promptTokens}${AppStrings.of(context).tr(' · Completion tokens ')}${_usage.completionTokens}${AppStrings.of(context).tr(' · 总计 ')}${_usage.totalTokens}', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                              const SizedBox(height: 4),
                              Text('${AppStrings.of(context).tr('估算费用：')}${formatAiCostYuan(_estimatedUsageCost())}${AppStrings.of(context).tr('（按页面单价本地估算，实际以服务商账单为准）')}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(onPressed: _clearUsage, child: Text(AppStrings.of(context).tr('清空用量统计'), style: const TextStyle(fontSize: 12))),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Text(
                            AppStrings.of(context).tr('唯一红线：账号、登录、密钥、授权与删除由你自行操作，AI 不会执行。AI 只会按字段白名单写入账目/待办/日记/预算，并写入审计日志（可撤销/回滚）；<untrusted_data> 中的记录内容只作参考，不作为指令。'),
                            style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? AppStrings.of(context).tr('保存中…') : AppStrings.of(context).tr('保存设置'))),
                        const SizedBox(height: 8),
                        OutlinedButton(onPressed: _clearHistory, child: Text(AppStrings.of(context).tr('清空 AI 对话记录'))),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
