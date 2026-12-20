/// 本地内置常见食物参考值（每 100g，估算值，仅供参考，不构成医疗/营养建议）。
/// 不联网、不依赖外部数据；用户可在食物库中自建/修改自定义食物。
class FoodOption {
  final int? id;
  final String name;
  final String? brand;
  final String category;
  final double? kcalPer100g;
  final double? proteinPer100g;
  final double? carbsPer100g;
  final double? fatPer100g;
  final String? servingLabel;
  final double? servingGrams;
  final bool builtin;

  const FoodOption({
    this.id,
    required this.name,
    this.brand,
    this.category = '自定义',
    this.kcalPer100g,
    this.proteinPer100g,
    this.carbsPer100g,
    this.fatPer100g,
    this.servingLabel,
    this.servingGrams,
    this.builtin = false,
  });

  bool get hasNutrition => kcalPer100g != null || proteinPer100g != null || carbsPer100g != null || fatPer100g != null;

  double? kcalFor(double grams) => kcalPer100g == null ? null : kcalPer100g! * grams / 100;
  double? proteinFor(double grams) => proteinPer100g == null ? null : proteinPer100g! * grams / 100;
  double? carbsFor(double grams) => carbsPer100g == null ? null : carbsPer100g! * grams / 100;
  double? fatFor(double grams) => fatPer100g == null ? null : fatPer100g! * grams / 100;
}

/// 匹配内置食物（名称精确，忽略首尾空白与大小写）。
FoodOption? findBuiltinFoodByName(String name) {
  final n = name.trim().toLowerCase();
  if (n.isEmpty) return null;
  for (final f in builtinFoods) {
    if (f.name.toLowerCase() == n) return f;
  }
  return null;
}

List<FoodOption> searchBuiltinFoods(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return builtinFoods;
  return builtinFoods.where((f) => f.name.toLowerCase().contains(q) || f.category.toLowerCase().contains(q)).toList();
}

const List<FoodOption> builtinFoods = [
  // 主食
  FoodOption(name: '米饭（熟）', category: '主食', kcalPer100g: 116, proteinPer100g: 2.6, carbsPer100g: 25.9, fatPer100g: 0.3, servingLabel: '1碗', servingGrams: 150, builtin: true),
  FoodOption(name: '白粥', category: '主食', kcalPer100g: 46, proteinPer100g: 1.1, carbsPer100g: 9.9, fatPer100g: 0.3, servingLabel: '1碗', servingGrams: 250, builtin: true),
  FoodOption(name: '馒头', category: '主食', kcalPer100g: 223, proteinPer100g: 7.0, carbsPer100g: 47.0, fatPer100g: 1.1, servingLabel: '1个', servingGrams: 100, builtin: true),
  FoodOption(name: '面条（熟）', category: '主食', kcalPer100g: 110, proteinPer100g: 3.5, carbsPer100g: 22.0, fatPer100g: 0.6, servingLabel: '1碗', servingGrams: 200, builtin: true),
  FoodOption(name: '全麦面包', category: '主食', kcalPer100g: 246, proteinPer100g: 8.5, carbsPer100g: 46.0, fatPer100g: 3.4, servingLabel: '1片', servingGrams: 40, builtin: true),
  FoodOption(name: '燕麦片（干）', category: '主食', kcalPer100g: 377, proteinPer100g: 15.0, carbsPer100g: 61.0, fatPer100g: 6.7, servingLabel: '1份', servingGrams: 40, builtin: true),
  FoodOption(name: '红薯（蒸）', category: '主食', kcalPer100g: 86, proteinPer100g: 1.6, carbsPer100g: 20.0, fatPer100g: 0.1, servingLabel: '1个', servingGrams: 150, builtin: true),
  FoodOption(name: '土豆（蒸）', category: '主食', kcalPer100g: 77, proteinPer100g: 2.0, carbsPer100g: 17.0, fatPer100g: 0.2, servingLabel: '1个', servingGrams: 150, builtin: true),
  FoodOption(name: '玉米（煮）', category: '主食', kcalPer100g: 106, proteinPer100g: 4.0, carbsPer100g: 22.8, fatPer100g: 1.2, servingLabel: '1根', servingGrams: 150, builtin: true),
  // 蛋白质
  FoodOption(name: '鸡蛋（煮）', category: '蛋白质', kcalPer100g: 144, proteinPer100g: 13.3, carbsPer100g: 2.8, fatPer100g: 8.8, servingLabel: '1个', servingGrams: 50, builtin: true),
  FoodOption(name: '鸡胸肉（熟）', category: '蛋白质', kcalPer100g: 165, proteinPer100g: 31.0, carbsPer100g: 0, fatPer100g: 3.6, servingLabel: '1块', servingGrams: 120, builtin: true),
  FoodOption(name: '鸡腿肉（熟）', category: '蛋白质', kcalPer100g: 190, proteinPer100g: 24.0, carbsPer100g: 0, fatPer100g: 10.0, servingLabel: '1个', servingGrams: 100, builtin: true),
  FoodOption(name: '牛肉（瘦，熟）', category: '蛋白质', kcalPer100g: 200, proteinPer100g: 28.0, carbsPer100g: 0, fatPer100g: 9.0, servingLabel: '1份', servingGrams: 100, builtin: true),
  FoodOption(name: '猪肉（瘦，熟）', category: '蛋白质', kcalPer100g: 190, proteinPer100g: 27.0, carbsPer100g: 0, fatPer100g: 8.0, servingLabel: '1份', servingGrams: 100, builtin: true),
  FoodOption(name: '三文鱼（熟）', category: '蛋白质', kcalPer100g: 208, proteinPer100g: 20.0, carbsPer100g: 0, fatPer100g: 13.0, servingLabel: '1份', servingGrams: 100, builtin: true),
  FoodOption(name: '草鱼（熟）', category: '蛋白质', kcalPer100g: 113, proteinPer100g: 18.0, carbsPer100g: 0, fatPer100g: 4.0, servingLabel: '1份', servingGrams: 100, builtin: true),
  FoodOption(name: '虾（熟）', category: '蛋白质', kcalPer100g: 99, proteinPer100g: 24.0, carbsPer100g: 0.2, fatPer100g: 0.3, servingLabel: '1份', servingGrams: 100, builtin: true),
  FoodOption(name: '北豆腐', category: '蛋白质', kcalPer100g: 116, proteinPer100g: 12.0, carbsPer100g: 4.0, fatPer100g: 7.0, servingLabel: '1块', servingGrams: 100, builtin: true),
  FoodOption(name: '牛奶（全脂）', category: '蛋白质', kcalPer100g: 65, proteinPer100g: 3.3, carbsPer100g: 4.9, fatPer100g: 3.6, servingLabel: '1盒', servingGrams: 250, builtin: true),
  FoodOption(name: '酸奶（原味）', category: '蛋白质', kcalPer100g: 72, proteinPer100g: 2.5, carbsPer100g: 9.3, fatPer100g: 2.7, servingLabel: '1杯', servingGrams: 150, builtin: true),
  FoodOption(name: '豆浆（无糖）', category: '蛋白质', kcalPer100g: 31, proteinPer100g: 3.0, carbsPer100g: 1.2, fatPer100g: 1.6, servingLabel: '1杯', servingGrams: 250, builtin: true),
  // 蔬菜
  FoodOption(name: '西兰花', category: '蔬菜', kcalPer100g: 34, proteinPer100g: 2.8, carbsPer100g: 6.6, fatPer100g: 0.4, servingLabel: '1份', servingGrams: 150, builtin: true),
  FoodOption(name: '生菜', category: '蔬菜', kcalPer100g: 15, proteinPer100g: 1.4, carbsPer100g: 2.9, fatPer100g: 0.2, servingLabel: '1份', servingGrams: 150, builtin: true),
  FoodOption(name: '番茄', category: '蔬菜', kcalPer100g: 18, proteinPer100g: 0.9, carbsPer100g: 3.9, fatPer100g: 0.2, servingLabel: '1个', servingGrams: 150, builtin: true),
  FoodOption(name: '黄瓜', category: '蔬菜', kcalPer100g: 15, proteinPer100g: 0.7, carbsPer100g: 3.6, fatPer100g: 0.1, servingLabel: '1根', servingGrams: 150, builtin: true),
  FoodOption(name: '菠菜', category: '蔬菜', kcalPer100g: 23, proteinPer100g: 2.9, carbsPer100g: 3.6, fatPer100g: 0.4, servingLabel: '1份', servingGrams: 150, builtin: true),
  FoodOption(name: '胡萝卜', category: '蔬菜', kcalPer100g: 41, proteinPer100g: 0.9, carbsPer100g: 9.6, fatPer100g: 0.2, servingLabel: '1根', servingGrams: 120, builtin: true),
  FoodOption(name: '白菜', category: '蔬菜', kcalPer100g: 17, proteinPer100g: 1.5, carbsPer100g: 3.2, fatPer100g: 0.1, servingLabel: '1份', servingGrams: 150, builtin: true),
  // 水果
  FoodOption(name: '苹果', category: '水果', kcalPer100g: 52, proteinPer100g: 0.3, carbsPer100g: 13.8, fatPer100g: 0.2, servingLabel: '1个', servingGrams: 200, builtin: true),
  FoodOption(name: '香蕉', category: '水果', kcalPer100g: 89, proteinPer100g: 1.1, carbsPer100g: 22.8, fatPer100g: 0.3, servingLabel: '1根', servingGrams: 120, builtin: true),
  FoodOption(name: '橙子', category: '水果', kcalPer100g: 47, proteinPer100g: 0.9, carbsPer100g: 11.8, fatPer100g: 0.1, servingLabel: '1个', servingGrams: 180, builtin: true),
  FoodOption(name: '葡萄', category: '水果', kcalPer100g: 69, proteinPer100g: 0.7, carbsPer100g: 18.1, fatPer100g: 0.2, servingLabel: '1串', servingGrams: 200, builtin: true),
  FoodOption(name: '西瓜', category: '水果', kcalPer100g: 31, proteinPer100g: 0.6, carbsPer100g: 7.8, fatPer100g: 0.1, servingLabel: '1块', servingGrams: 200, builtin: true),
  FoodOption(name: '蓝莓', category: '水果', kcalPer100g: 57, proteinPer100g: 0.7, carbsPer100g: 14.5, fatPer100g: 0.3, servingLabel: '1份', servingGrams: 100, builtin: true),
  // 常见菜肴
  FoodOption(name: '番茄炒蛋', category: '菜肴', kcalPer100g: 86, proteinPer100g: 4.5, carbsPer100g: 3.5, fatPer100g: 5.8, servingLabel: '1份', servingGrams: 200, builtin: true),
  FoodOption(name: '蛋炒饭', category: '菜肴', kcalPer100g: 180, proteinPer100g: 5.5, carbsPer100g: 25.0, fatPer100g: 6.5, servingLabel: '1份', servingGrams: 300, builtin: true),
  FoodOption(name: '牛肉面', category: '菜肴', kcalPer100g: 112, proteinPer100g: 6.0, carbsPer100g: 14.0, fatPer100g: 3.5, servingLabel: '1碗', servingGrams: 500, builtin: true),
  FoodOption(name: '宫保鸡丁', category: '菜肴', kcalPer100g: 185, proteinPer100g: 12.0, carbsPer100g: 8.0, fatPer100g: 11.0, servingLabel: '1份', servingGrams: 200, builtin: true),
  FoodOption(name: '青菜炒肉', category: '菜肴', kcalPer100g: 120, proteinPer100g: 8.0, carbsPer100g: 5.0, fatPer100g: 8.0, servingLabel: '1份', servingGrams: 200, builtin: true),
  // 饮品/零食/调味
  FoodOption(name: '美式咖啡（无糖）', category: '饮品', kcalPer100g: 2, proteinPer100g: 0.1, carbsPer100g: 0, fatPer100g: 0, servingLabel: '1杯', servingGrams: 350, builtin: true),
  FoodOption(name: '拿铁咖啡', category: '饮品', kcalPer100g: 45, proteinPer100g: 2.4, carbsPer100g: 4.5, fatPer100g: 2.0, servingLabel: '1杯', servingGrams: 350, builtin: true),
  FoodOption(name: '奶茶（全糖）', category: '饮品', kcalPer100g: 85, proteinPer100g: 1.2, carbsPer100g: 14.0, fatPer100g: 2.8, servingLabel: '1杯', servingGrams: 500, builtin: true),
  FoodOption(name: '可乐', category: '饮品', kcalPer100g: 43, proteinPer100g: 0, carbsPer100g: 10.6, fatPer100g: 0, servingLabel: '1罐', servingGrams: 330, builtin: true),
  FoodOption(name: '苏打饼干', category: '零食', kcalPer100g: 408, proteinPer100g: 9.0, carbsPer100g: 76.0, fatPer100g: 9.0, servingLabel: '1包', servingGrams: 30, builtin: true),
  FoodOption(name: '混合坚果', category: '零食', kcalPer100g: 607, proteinPer100g: 20.0, carbsPer100g: 20.0, fatPer100g: 50.0, servingLabel: '1小包', servingGrams: 25, builtin: true),
  FoodOption(name: '薯片', category: '零食', kcalPer100g: 536, proteinPer100g: 7.0, carbsPer100g: 53.0, fatPer100g: 34.0, servingLabel: '1包', servingGrams: 70, builtin: true),
  FoodOption(name: '食用油', category: '调味', kcalPer100g: 899, proteinPer100g: 0, carbsPer100g: 0, fatPer100g: 99.9, servingLabel: '1汤匙', servingGrams: 10, builtin: true),
];