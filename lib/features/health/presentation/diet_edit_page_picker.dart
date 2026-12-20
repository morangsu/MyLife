part of 'diet_edit_page.dart';

/// 饮食编辑页：食物选择底部弹窗（从页面拆出）。
class _FoodPickerSheet extends StatefulWidget {
  const _FoodPickerSheet({required this.s});
  final AppServices s;

  @override
  State<_FoodPickerSheet> createState() => _FoodPickerSheetState();
}

class _FoodPickerSheetState extends State<_FoodPickerSheet> {
  List<FoodOption> _all = const [];
  bool _loading = true;
  String _q = '';
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await widget.s.health.listFoods();
    if (mounted) setState(() { _all = list; _loading = false; });
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final q = _q.trim().toLowerCase();
    final list = q.isEmpty ? _all : _all.where((f) => f.name.toLowerCase().contains(q) || (f.brand ?? '').toLowerCase().contains(q) || f.category.toLowerCase().contains(q)).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.78,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  Text(AppStrings.of(context).tr('选择食物'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.colors.text)),
                  const Spacer(),
                  TextButton(onPressed: () => context.push('/health/foods'), child: Text(AppStrings.of(context).tr('管理食物库'))),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                controller: _ctrl,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(hintText: AppStrings.of(context).tr('搜索食物名称/分类'), prefixIcon: Icon(Icons.search, size: 18)),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : list.isEmpty
                      ? EmptyState(title: AppStrings.of(context).tr('没有匹配的食物'), hint: AppStrings.of(context).tr('可在「管理食物库」添加自定义食物'), icon: Icons.search_off,)
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                          itemCount: list.length,
                          itemBuilder: (context, i) {
                            final f = list[i];
                            final meta = f.hasNutrition
                                ? '${f.category}${AppStrings.of(context).tr(' · 每100g ')}${f.kcalPer100g == null ? '—' : _fmt(f.kcalPer100g!)}${AppStrings.of(context).tr(' 千卡')}${f.servingLabel != null && f.servingGrams != null ? '${AppStrings.of(context).tr(' · ')}${f.servingLabel}${AppStrings.of(context).tr('约')}${_fmt(f.servingGrams!)}g' : ''}'
                                : '${f.category}${AppStrings.of(context).tr(' · 未填营养值')}';
                            return InkWell(
                              onTap: () => Navigator.pop(context, f),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(f.brand == null || f.brand!.isEmpty ? f.name : '${f.name} · ${f.brand}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                          const SizedBox(height: 2),
                                          Text(meta, style: TextStyle(fontSize: 11.5, color: t.colors.hint)),
                                        ],
                                      ),
                                    ),
                                    if (f.builtin) PaperBadge(label: AppStrings.of(context).tr('内置')) else PaperBadge(label: AppStrings.of(context).tr('自定义')),
                                  ],
                                ),
                              ),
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
