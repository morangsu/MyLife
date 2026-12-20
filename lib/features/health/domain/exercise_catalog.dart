/// 常见运动 MET 参考值（估算用；不联网、不构成运动/医疗建议）。
class ExercisePreset {
  final String name;
  final String category;
  final double met;
  const ExercisePreset(this.name, this.category, this.met);
}

const List<ExercisePreset> exercisePresets = [
  ExercisePreset('走路', '有氧', 3.5),
  ExercisePreset('快走', '有氧', 4.3),
  ExercisePreset('跑步', '有氧', 8.0),
  ExercisePreset('骑行', '有氧', 6.8),
  ExercisePreset('游泳', '有氧', 7.0),
  ExercisePreset('跳绳', '有氧', 11.0),
  ExercisePreset('爬楼梯', '有氧', 6.0),
  ExercisePreset('力量训练', '力量', 5.0),
  ExercisePreset('瑜伽/拉伸', '柔韧', 2.5),
  ExercisePreset('篮球', '球类', 6.5),
  ExercisePreset('羽毛球', '球类', 5.5),
  ExercisePreset('足球', '球类', 7.0),
  ExercisePreset('家务劳动', '日常', 3.3),
  ExercisePreset('其他运动', '其他', 4.0),
];

ExercisePreset? exercisePresetByName(String name) {
  final n = name.trim();
  if (n.isEmpty) return null;
  for (final p in exercisePresets) {
    if (p.name == n) return p;
  }
  return null;
}

/// 估算消耗：MET × 体重(kg) × 时长(小时)，单位千卡（粗略估算）。
double estimateCaloriesBurned({required double met, required double weightKg, required int minutes}) {
  if (met <= 0 || weightKg <= 0 || minutes <= 0) return 0;
  return met * weightKg * (minutes / 60.0);
}