/// 健康模块：每日目标、汇总与餐次标签。
class HealthTargets {
  final double weightKg;
  final int targetKcal;
  final double? targetProteinG;
  final double? targetCarbsG;
  final double? targetFatG;

  /// 身高（cm，可空）；填写后才计算 BMI。
  final double? heightCm;

  const HealthTargets({
    this.heightCm,
    this.weightKg = 60,
    this.targetKcal = 2000,
    this.targetProteinG,
    this.targetCarbsG,
    this.targetFatG,
  });

  /// BMI = 体重(kg) / 身高(m)^2；缺少身高或体重无效时返回 null。
  double? get bmi {
    final h = heightCm;
    if (h == null || h <= 0 || weightKg <= 0) return null;
    final m = h / 100;
    return weightKg / (m * m);
  }
}

String bmiCategory(double bmi) {
  if (bmi < 18.5) return '偏瘦';
  if (bmi < 24) return '正常';
  if (bmi < 28) return '超重';
  return '肥胖';
}

class DietDaySummary {
  final String date;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final int entryCount;
  const DietDaySummary({required this.date, required this.kcal, required this.proteinG, required this.carbsG, required this.fatG, required this.entryCount});
}

class ExerciseDaySummary {
  final String date;
  final int minutes;
  final double kcal;
  final int entryCount;
  const ExerciseDaySummary({required this.date, required this.minutes, required this.kcal, required this.entryCount});
}

class HealthDaySummary {
  final String date;
  final DietDaySummary diet;
  final ExerciseDaySummary exercise;
  const HealthDaySummary({required this.date, required this.diet, required this.exercise});
}

const List<String> mealTypes = ['breakfast', 'lunch', 'dinner', 'snack'];

String mealTypeLabel(String mealType) {
  switch (mealType) {
    case 'breakfast':
      return '早餐';
    case 'lunch':
      return '午餐';
    case 'dinner':
      return '晚餐';
    case 'snack':
      return '加餐';
    default:
      return '饮食';
  }
}

String mealTypeIconEmoji(String mealType) {
  switch (mealType) {
    case 'breakfast':
      return '🌅';
    case 'lunch':
      return '☀️';
    case 'dinner':
      return '🌙';
    default:
      return '🍎';
  }
}