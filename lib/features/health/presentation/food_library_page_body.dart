part of 'food_library_page.dart';

/// 食物库页：主体列表 UI 与食物行（从页面拆出）。
extension _FoodLibraryPageBody on _FoodLibraryPageState {
  Widget foodRowImpl(PaperTheme t, FoodOption f, {Widget? trailing, VoidCallback? onTap}) {
    final meta = '${f.category} · 每100g：${_FoodLibraryPageState._fmt(f.kcalPer100g)} 千卡 · 蛋白 ${_FoodLibraryPageState._fmt(f.proteinPer100g)}g · 碳水 ${_FoodLibraryPageState._fmt(f.carbsPer100g)}g · 脂肪 ${_FoodLibraryPageState._fmt(f.fatPer100g)}g';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.brand == null || f.brand!.isEmpty ? f.name : '${f.name} · ${f.brand}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: t.colors.text)),
                  const SizedBox(height: 2),
                  Text(meta, style: TextStyle(fontSize: 11, color: t.colors.hint)),
                  if (f.servingLabel != null && f.servingGrams != null) ...[
                    const SizedBox(height: 1),
                    Text('参考份量：${f.servingLabel} ≈ ${_FoodLibraryPageState._fmt(f.servingGrams)}g', style: TextStyle(fontSize: 11, color: t.colors.text3)),
                  ],
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  Widget buildImpl(BuildContext context) {
    final t = PaperTheme.of(context);
    final custom = _foods.where((f) => !f.builtin).toList();
    final builtin = _foods.where((f) => f.builtin).toList();
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(onPressed: _add, tooltip: AppStrings.of(context).tr('新增自定义食物'), child: const Icon(Icons.add)),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('食物库'), subtitle: AppStrings.of(context).tr('内置参考值（估算）+ 自定义食物 · 纯本地'), showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                      children: [
                        Text(AppStrings.of(context).tr('内置食物为常见参考值（每100g，估算），不可修改；可新增自己的自定义食物，或直接在记录饮食时手动填写。'), style: TextStyle(fontSize: 11.5, height: 1.6, color: t.colors.hint)),
                        const SizedBox(height: 14),
                        Text('${AppStrings.of(context).tr('我的自定义食物（')}${custom.length}）', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text2)),
                        const SizedBox(height: 6),
                        if (custom.isEmpty)
                          Text(AppStrings.of(context).tr('还没有自定义食物，点右下角 + 新增'), style: TextStyle(fontSize: 12, color: t.colors.hint))
                        else
                          PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            child: Column(
                              children: [
                                for (final f in custom)
                                  _foodRow(t, f,
                                    onTap: () => _edit(f),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(onPressed: () => _edit(f), icon: const Icon(Icons.edit_outlined, size: 18), tooltip: AppStrings.of(context).tr('编辑')),
                                        IconButton(onPressed: () => _delete(f), icon: Icon(Icons.delete_outline, size: 18, color: t.colors.danger), tooltip: AppStrings.of(context).tr('删除')),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        Text('${AppStrings.of(context).tr('内置参考食物（')}${builtin.length}）', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text2)),
                        const SizedBox(height: 6),
                        PaperCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          child: Column(children: [for (final f in builtin) _foodRow(t, f)]),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
