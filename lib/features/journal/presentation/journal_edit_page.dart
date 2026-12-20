import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/journal_repository.dart';
part 'journal_edit_page_parts.dart';

/// J-02 日记编辑：纯文字；该日已有日记则打开已有（覆盖编辑，不新建）。
/// 优化 2：输入防抖自动保存草稿（AppSettings），重新进入可恢复；离开前提示未保存改动。
class JournalEditPage extends StatefulWidget {
  const JournalEditPage({super.key, this.date});

  final String? date;

  @override
  State<JournalEditPage> createState() => _JournalEditPageState();
}

class _JournalEditPageState extends State<JournalEditPage> with WidgetsBindingObserver {
  AppServices? _s;
  final _contentCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  late String _date;
  bool _loaded = false;
  bool _loading = false;
  bool _saving = false;
  bool _dirty = false;
  bool _saved = false;
  bool _draftRestored = false;
  String? _mood;
  int? _energy;
  Timer? _draftTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _contentCtrl.addListener(_onChanged);
    _tagsCtrl.addListener(_onChanged);
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (_dirty && !_saved) {
      // 离开页面时尽力把未保存改动落为草稿（fire-and-forget）。
      final s = _s;
      if (s != null && _loaded) {
        final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        unawaited(s.journal.saveDraft(_date, content: _contentCtrl.text, tags: tags, mood: _mood, energy: _energy).catchError((_) {}));
      }
    }
    _contentCtrl.removeListener(_onChanged);
    _tagsCtrl.removeListener(_onChanged);
    _contentCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _flushDraft();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _date = widget.date ?? localDate(s.clock.now());
      if (!_loaded) {
        _loaded = true;
        _load(s);
      }
    }
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _load(AppServices s) => JournalEditPageParts(this).loadImpl(s);
  void _onChanged() => JournalEditPageParts(this).onChangedImpl();
  Future<void> _flushDraft() => JournalEditPageParts(this).flushDraftImpl();
  void _setMeta(VoidCallback fn) => JournalEditPageParts(this).setMetaImpl(fn);
  Future<void> _save() => JournalEditPageParts(this).saveImpl();
  Future<void> _confirmLeave() => JournalEditPageParts(this).confirmLeaveImpl();
  Widget _buildEditorBody(BuildContext context, PaperTheme t) => JournalEditPageParts(this).buildEditorBodyImpl(context, t);

  static String _moodLabel(String k) {
    switch (k) {
      case 'happy':
        return '开心';
      case 'calm':
        return '平静';
      case 'tired':
        return '疲惫';
      case 'sad':
        return '难过';
      case 'excited':
        return '兴奋';
      case 'angry':
        return '生气';
      default:
        return k;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return PopScope<Object?>(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _confirmLeave();
      },
      child: Scaffold(
        backgroundColor: t.colors.bg,
        body: SafeArea(
          child: _buildEditorBody(context, t),
        ),
      ),
    );
  }
}
