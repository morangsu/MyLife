import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/database/sqlite_vector_loader.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/chunking.dart';

/// 语义索引管理：查看 chunks 数量、重建索引（BGE 端侧模型）。
class SemanticIndexPage extends StatefulWidget {
  const SemanticIndexPage({super.key});

  @override
  State<SemanticIndexPage> createState() => _SemanticIndexPageState();
}

class _SemanticIndexPageState extends State<SemanticIndexPage> {
  AppServices? _s;
  Future<_SemanticStats>? _future;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = _load(s);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _load(_s!);
      setState(() {
        _future = next;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<_SemanticStats> _load(AppServices s) async {
    return _SemanticStats(
      chunks: await s.semantic.countEmbeddings(),
      entities: await s.semantic.countIndexableEntities(),
      model: s.embedder.modelVersion,
      dimension: s.embedder.dimension,
    );
  }

  Future<void> _rebuild() async {
    setState(() => _busy = true);
    try {
      final n = await _s!.semantic.reindexAll();
      _s!.notifyChanged();
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('语义索引重建完成：')}$n ${AppStrings.of(context).tr('个 chunks')}')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('重建失败：')}$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('语义索引'), subtitle: AppStrings.of(context).tr('BGE-small-zh-v1.5 int8 · 512 维'), showBack: true),
            Expanded(
              child: FutureBuilder<_SemanticStats>(
                future: _future,
                builder: (context, snap) {
                  final stats = snap.data;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        child: Row(
                          children: [
                            Expanded(child: StatBlock(value: stats == null ? '—' : '${stats.chunks}', label: AppStrings.of(context).tr('向量 chunks'))),
                            Expanded(child: StatBlock(value: stats == null ? '—' : '${stats.entities}', label: AppStrings.of(context).tr('活跃可索引实体'))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppStrings.of(context).tr('模型与检索'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            const SizedBox(height: 6),
                            Text('模型：${stats?.model ?? s.embedder.modelVersion}（${stats?.dimension ?? s.embedder.dimension} 维，内置 assets/models）', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                            Text('检索后端：${sqliteVectorAvailable ? 'sqlite-vector 扩展（SQL 全量扫描，失败自动降级 Dart 余弦）' : 'Dart 内存余弦（降级）'}', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                            Text('查询前缀：$bgeQueryPrefix（仅 query 侧添加，passage 侧不加；换模型需重建索引）', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                            Text(AppStrings.of(context).tr('召回：Dart 侧余弦全量扫描（sqlite_vector 扩展未接入前的降级路径，数据量个人级可控）'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                            Text(AppStrings.of(context).tr('索引范围：账目 / 待办 / 日记（软删除实体不参与检索）'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        color: t.colors.accentSoft,
                        child: Text(AppStrings.of(context).tr('写入流水/待办/日记后会自动异步更新对应向量（AI 写入同样触发 enqueueEmbedding）。首次使用或换模型后请重建索引；重建需要加载 24MB 模型，耗时取决于数据量。'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : _rebuild,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(_busy ? AppStrings.of(context).tr('重建中…（首次加载模型约 1 秒）') : AppStrings.of(context).tr('重建语义索引')),
                      ),
                    ],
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

class _SemanticStats {
  final int chunks;
  final int entities;
  final String model;
  final int dimension;
  const _SemanticStats({required this.chunks, required this.entities, required this.model, required this.dimension});
}
