part of 'health_repository.dart';

/// 健康仓库：饮食/运动按 ID/日期读取与软删除（从主文件拆出）。
extension HealthRepositoryLogs on HealthRepository {
  Future<DietLog?> dietLogByIdImpl(int id) =>
      (db.select(db.dietLogs)..where((d) => d.id.equals(id))).getSingleOrNull();

  Future<List<DietLog>> dietLogsForDateImpl(String date) => (db.select(db.dietLogs)
        ..where((d) => d.localDate.equals(date) & d.deletedAt.isNull())
        ..orderBy([(d) => OrderingTerm.asc(d.id)]))
      .get();

  Future<void> softDeleteDietLogImpl(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.dietLogs)..where((d) => d.id.equals(id))).write(DietLogsCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
    scheduleMicrotask(() => onEmbeddingNeeded?.call('diet', id));
  }

  // ---------- 运动记录 ----------

  Future<ExerciseLog?> exerciseLogByIdImpl(int id) =>
      (db.select(db.exerciseLogs)..where((e) => e.id.equals(id))).getSingleOrNull();

  Future<List<ExerciseLog>> exerciseLogsForDateImpl(String date) => (db.select(db.exerciseLogs)
        ..where((e) => e.localDate.equals(date) & e.deletedAt.isNull())
        ..orderBy([(e) => OrderingTerm.asc(e.id)]))
      .get();

  Future<void> softDeleteExerciseLogImpl(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.exerciseLogs)..where((e) => e.id.equals(id))).write(ExerciseLogsCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
    scheduleMicrotask(() => onEmbeddingNeeded?.call('exercise', id));
  }

  // ---------- 汇总 ----------
}
