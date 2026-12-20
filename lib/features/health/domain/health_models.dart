/// 健康模块：每日目标、汇总与餐次标签。
class HealthTargets {
  final double weightKg;
  final int targetKcal;
  final double? targetProteinG;
  final double? targetCarbsG;
  final double? targetFatG;

  const HealthTargets({
    this.weightKg = 60,
    this.targetKcal = 2000,
    this.targetProteinG,
    this.targetCarbsG,
    this.targetFatG,
  });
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