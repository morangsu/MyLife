import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../../health/domain/health_models.dart';
import '../../semantic/domain/embedder.dart';
part 'search_page_actions.dart';
part 'search_page_sections.dart';

/// TL-03 / TL-04 全局搜索：关键词搜索与语义检索（BGE 端侧向量，M1b）。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  AppServices? _s;
  Future<_Results>? _keywordFuture;
  Future<List<SemanticHit>>? _semanticFuture;
  String _query = '';
  bool _semanticMode = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _s ??= context.services;
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<_Results> _search(AppServices s, String q) => SearchPageActions(this).searchImpl(s, q);
  void _run(String q) => SearchPageActions(this).runImpl(q);
  void _switchMode(bool semantic) => SearchPageActions(this).switchModeImpl(semantic);
  Future<void> _openHit(SemanticHit hit) => SearchPageActions(this).openHitImpl(hit);

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('全局搜索'), showBack: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: _run,
                decoration: InputDecoration(
                  hintText: _semanticMode ? AppStrings.of(context).tr('用自然语言描述要查找的记录…') : AppStrings.of(context).tr('搜索账目、待办、日记、饮食、运动…'),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: IconButton(
                    onPressed: () {
                      _ctrl.clear();
                      _run('');
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                children: [
                  PaperPill(label: AppStrings.of(context).tr('关键词'), selected: !_semanticMode, onTap: () => _switchMode(false)),
                  PaperPill(label: AppStrings.of(context).tr('语义检索'), icon: Icons.auto_awesome_outlined, selected: _semanticMode, onTap: () => _switchMode(true)),
                  PaperPill(label: AppStrings.of(context).tr('语索引管理'), icon: Icons.tune, onTap: () => context.push('/semantic')),
                  PaperPill(label: AppStrings.of(context).tr('标签管理'), icon: Icons.sell_outlined, onTap: () => context.push('/tags')),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _query.trim().isEmpty
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final tag in [AppStrings.of(context).tr('餐饮'), AppStrings.of(context).tr('房租'), AppStrings.of(context).tr('日常')])
                              PaperPill(label: tag, onTap: () {
                                _ctrl.text = tag;
                                _run(tag);
                              }),
                          ],
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Text(
                            _semanticMode
                                ? AppStrings.of(context).tr('语义检索：BGE-small-zh-v1.5 端侧编码（内置模型），按语义相似度召回账目/待办/日记片段；无需精确关键词。')
                                : AppStrings.of(context).tr('关键词搜索：按备注、分类、标签、金额、待办标题、日记正文匹配。'),
                            style: TextStyle(fontSize: 12, color: t.colors.accentStrong),
                          ),
                        ),
                      ],
                    )
                  : (_semanticMode ? _buildSemantic() : _buildKeyword()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeyword() => SearchPageSections(this).buildKeywordImpl();
  Widget _buildSemantic() => SearchPageSections(this).buildSemanticImpl();
}
