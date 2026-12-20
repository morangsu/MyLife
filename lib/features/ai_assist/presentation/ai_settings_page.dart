import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/security/url_safety.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ai_config_store.dart';
import '../domain/ai_cost.dart';
import '../data/ai_usage_store.dart';
part 'ai_settings_page_parts.dart';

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

  Future<void> _load(AppServices s) => AiSettingsPageParts(this).loadImpl(s);
  void _snack(String msg) => AiSettingsPageParts(this).snackImpl(msg);
  Future<void> _save() => AiSettingsPageParts(this).saveImpl();
  double _estimatedUsageCost() => AiSettingsPageParts(this).estimatedUsageCostImpl();
  Future<void> _clearHistory() => AiSettingsPageParts(this).clearHistoryImpl();
  Future<void> _clearUsage() => AiSettingsPageParts(this).clearUsageImpl();
  Future<void> _clearKey() => AiSettingsPageParts(this).clearKeyImpl();

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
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
                  : _buildSettingsList(context, t),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsList(BuildContext context, PaperTheme t) => AiSettingsPageParts(this).buildSettingsListImpl(context, t);
}
