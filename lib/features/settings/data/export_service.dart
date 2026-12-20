import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../health/domain/health_models.dart';

enum ExportFormat { csv, markdown, beancount }

class _ExportData {
  final List<Transaction> txns;
  final Map<int, String> catName;
  final List<Journal> journals;
  final List<Todo> todos;
  final List<DietLog> diets;
  final List<ExerciseLog> exercises;
  final List<Attachment> attachments;
  const _ExportData(this.txns, this.catName, this.journals, this.todos, this.diets, this.exercises, this.attachments);
}

/// 导出（优化 7）：只读生成 CSV / Markdown / Beancount（仅活跃数据，不含回收站）。
class ExportService {
  final AppDatabase db;
  final Clock clock;
  final Future<Directory> Function()? docsDirProvider;
  ExportService(this.db, this.clock, {this.docsDirProvider});

  Future<_ExportData> _load() async {
    final txns = await (db.select(db.transactions)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.localDate), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final cats = await db.select(db.categories).get();
    final journals = await (db.select(db.journals)
          ..where((j) => j.deletedAt.isNull())
          ..orderBy([(j) => OrderingTerm.asc(j.localDate)]))
        .get();
    final todos = await (db.select(db.todos)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    final diets = await (db.select(db.dietLogs)
          ..where((d) => d.deletedAt.isNull())
          ..orderBy([(d) => OrderingTerm.asc(d.localDate), (d) => OrderingTerm.asc(d.id)]))
        .get();
    final exercises = await (db.select(db.exerciseLogs)
          ..where((e) => e.deletedAt.isNull())
          ..orderBy([(e) => OrderingTerm.asc(e.localDate), (e) => OrderingTerm.asc(e.id)]))
        .get();
    final attachments = await (db.select(db.attachments)..where((a) => a.deletedAt.isNull())..orderBy([(a) => OrderingTerm.asc(a.ownerType), (a) => OrderingTerm.asc(a.ownerId), (a) => OrderingTerm.asc(a.id)])).get();
    return _ExportData(txns, {for (final c in cats) c.id: c.name}, journals, todos, diets, exercises, attachments);
  }

  static String _csvCell(String? raw) {
    final s = raw ?? '';
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
      return '"' + s.replaceAll('"', '""') + '"';
    }
    return s;
  }

  String _csvFromData(_ExportData d) {
    final sb = StringBuffer('date,time,kind,subtype,amount_cents,amount,category,tags,note,source,ai_generated\n');
    for (final t in d.txns) {
      final dt = DateTime.fromMillisecondsSinceEpoch(t.occurredAt);
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      final cat = t.categoryId != null ? (d.catName[t.categoryId] ?? '分类${t.categoryId}') : '';
      final tags = TagService.decode(t.tagsJson).join(' ');
      final cells = <String>[
        _csvCell(t.localDate),
        '$hh:$mm',
        t.kind,
        t.subtype,
        '${t.amountCents}',
        (t.amountCents / 100).toStringAsFixed(2),
        _csvCell(cat),
        _csvCell(tags),
        _csvCell(t.note),
        t.source,
        t.aiGenerated ? '1' : '0',
      ];
      sb.writeln(cells.join(','));
    }
    return sb.toString();
  }

  String _beancountFromData(_ExportData d) {
    final sb = StringBuffer();
    sb.writeln('; MyLife 流水导出（${localDate(clock.now())}）');
    sb.writeln('; 仅含活跃流水；金额单位 CNY；转账（信用卡还款）映射到 Liabilities:CreditCard / Assets:Wallet');
    sb.writeln('option "operating_currency" "CNY"');
    sb.writeln();
    for (final t in d.txns) {
      final dt = DateTime.fromMillisecondsSinceEpoch(t.occurredAt);
      final date = localDate(dt);
      final amount = (t.amountCents / 100).toStringAsFixed(2);
      final cat = t.categoryId != null ? (d.catName[t.categoryId] ?? 'Category-${t.categoryId}') : '未分类';
      final rawNote = (t.note ?? '').replaceAll('"', '\\"').replaceAll('\n', ' ');
      final title = rawNote.isEmpty ? (t.kind == 'income' ? '收入' : (t.kind == 'transfer' ? '转账' : '支出')) : rawNote;
      final tags = TagService.decode(t.tagsJson);
      sb.writeln('$date * "$title"');
      sb.writeln('  category_name: "$cat"');
      sb.writeln('  mylife_kind: "${t.kind}"');
      sb.writeln('  mylife_source: "${t.source}"');
      if (tags.isNotEmpty) sb.writeln('  tags: "${tags.join(' ')}"');
      if (t.kind == 'expense') {
        sb.writeln('  Expenses:Category-${t.categoryId ?? 0}  $amount CNY');
        sb.writeln('  Assets:Wallet  -$amount CNY');
      } else if (t.kind == 'income') {
        sb.writeln('  Assets:Wallet  $amount CNY');
        sb.writeln('  Income:General  -$amount CNY');
      } else {
        sb.writeln('  Liabilities:CreditCard  $amount CNY');
        sb.writeln('  Assets:Wallet  -$amount CNY');
      }
      sb.writeln();
    }
    return sb.toString();
  }

  String _markdownFromData(_ExportData d) {
    final sb = StringBuffer();
    sb.writeln('# MyLife 数据导出');
    sb.writeln();
    sb.writeln('- 导出日期：${localDate(clock.now())}');
    sb.writeln('- 包含：日记 ${d.journals.length} 篇 / 待办 ${d.todos.length} 条 / 流水 ${d.txns.length} 条 / 饮食 ${d.diets.length} 条 / 运动 ${d.exercises.length} 条 / 重要附件 ${d.attachments.length} 个（仅活跃数据，不含回收站）');
    sb.writeln();
    sb.writeln('## 日记');
    sb.writeln();
    if (d.journals.isEmpty) sb.writeln('（暂无日记）');
    for (final j in d.journals) {
      sb.writeln('### ${j.localDate}');
      sb.writeln();
      final tags = TagService.decode(j.tagsJson);
      final meta = <String>[
        if (tags.isNotEmpty) '标签：${tags.map((e) => '#$e').join(' ')}',
        if (j.mood != null) '心情：${j.mood}',
        if (j.energy != null) '精力：${j.energy}/5',
      ];
      if (meta.isNotEmpty) {
        sb.writeln('> ${meta.join(' · ')}');
        sb.writeln();
      }
      sb.writeln(j.content);
      sb.writeln();
    }
    sb.writeln('## 待办');
    sb.writeln();
    if (d.todos.isEmpty) sb.writeln('（暂无待办）');
    for (final t in d.todos) {
      final due = t.dueAt != null ? '（截止 ${localDate(DateTime.fromMillisecondsSinceEpoch(t.dueAt!))}）' : '';
      final rep = t.repeatRule != null ? '（重复：${t.repeatRule}）' : '';
      final checked = t.done ? 'x' : ' ';
      sb.writeln('- [$checked] ${t.title}$due$rep');
      if (t.note != null && t.note!.trim().isNotEmpty) {
        sb.writeln('  - ${t.note!.trim().replaceAll('\n', ' ')}');
      }
    }
    sb.writeln();
    sb.writeln('## 流水');
    sb.writeln();
    sb.writeln('| 日期 | 类型 | 金额 | 分类 | 备注 | 来源 |');
    sb.writeln('|---|---|---:|---|---|---|');
    for (final t in d.txns) {
      final kindLabel = t.kind == 'expense' ? '支出' : (t.kind == 'income' ? '收入' : '转账');
      final cat = t.categoryId != null ? (d.catName[t.categoryId] ?? '') : '';
      final note = (t.note ?? '').replaceAll('|', '\\|').replaceAll('\n', ' ');
      final catEsc = cat.replaceAll('|', '\\|');
      sb.writeln('| ${t.localDate} | $kindLabel | ${Money.cents(t.amountCents).format(symbol: true)} | $catEsc | $note | ${t.source} |');
    }
    String fmt(double? v) => v == null ? '—' : (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1));
    sb.writeln();
    sb.writeln('## 饮食记录');
    sb.writeln();
    if (d.diets.isEmpty) {
      sb.writeln('（暂无饮食记录）');
    } else {
      sb.writeln('| 日期 | 餐次 | 食物 | 份量g | 热量千卡 | 蛋白g | 碳水g | 脂肪g | 备注 | 来源 |');
      sb.writeln('|---|---|---|---:|---:|---:|---:|---:|---|---|');
      for (final x in d.diets) {
        final note = (x.note ?? '').replaceAll('|', '\\|').replaceAll('\n', ' ');
        sb.writeln('| ${x.localDate} | ${mealTypeLabel(x.mealType)} | ${x.foodName.replaceAll('|', '\\|')} | ${fmt(x.amountGrams)} | ${fmt(x.kcal)} | ${fmt(x.proteinG)} | ${fmt(x.carbsG)} | ${fmt(x.fatG)} | $note | ${x.source} |');
      }
    }
    sb.writeln();
    sb.writeln('## 运动记录');
    sb.writeln();
    if (d.exercises.isEmpty) {
      sb.writeln('（暂无运动记录）');
    } else {
      sb.writeln('| 日期 | 运动 | 时长分钟 | MET | 消耗千卡 | 距离km | 备注 | 来源 |');
      sb.writeln('|---|---|---:|---:|---:|---:|---|---|');
      for (final x in d.exercises) {
        final note = (x.note ?? '').replaceAll('|', '\\|').replaceAll('\n', ' ');
        sb.writeln('| ${x.localDate} | ${x.activityName.replaceAll('|', '\\|')} | ${x.durationMin} | ${fmt(x.met)} | ${fmt(x.caloriesBurned)} | ${fmt(x.distanceKm)} | $note | ${x.source} |');
      }
    }
    if (d.attachments.isNotEmpty) {
      sb.writeln();
      sb.writeln('## 重要附件');
      sb.writeln();
      sb.writeln('> 仅导出元数据；加密文件保存在应用私有目录（并在加密云同步媒体中保留）。');
      sb.writeln();
      sb.writeln('| 归属 | 类型 | 文件名 | 大小(字节) |');
      sb.writeln('|---|---|---|---:|');
      for (final a in d.attachments) {
        final owner = a.ownerType == 'invoice' ? '发票 #${a.ownerId}' : '保单 #${a.ownerId}';
        final kind = a.mime == 'application/pdf' ? 'PDF' : (a.mime.startsWith('image/') ? '图片' : a.mime);
        sb.writeln('| $owner | $kind | ${a.fileName.replaceAll('|', '\\|')} | ${a.sizeBytes} |');
      }
    }
    return sb.toString();
  }

  Future<String> build(ExportFormat format) async {
    final d = await _load();
    switch (format) {
      case ExportFormat.csv:
        return _csvFromData(d);
      case ExportFormat.markdown:
        return _markdownFromData(d);
      case ExportFormat.beancount:
        return _beancountFromData(d);
    }
  }

  /// 写入应用文档目录 exports/ 并返回文件。
  Future<File> exportToFile(ExportFormat format) async {
    final base = docsDirProvider != null ? await docsDirProvider!() : await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'exports'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = format == ExportFormat.csv ? 'csv' : (format == ExportFormat.markdown ? 'md' : 'beancount');
    final content = await build(format);
    final file = File(p.join(dir.path, 'mylife_${format.name}_${clock.now().millisecondsSinceEpoch}.$ext'));
    await file.writeAsString(content, flush: true);
    return file;
  }
}
