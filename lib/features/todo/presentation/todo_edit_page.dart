import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
part 'todo_edit_page_actions.dart';
part 'todo_edit_page_body.dart';

/// T-02 新建/编辑待办：标题必填；截止日填则用于提醒；改 due_at 同事务 reminded=NULL 并重排通知。
class TodoEditPage extends StatefulWidget {
  const TodoEditPage({super.key, this.id});

  final int? id;

  @override
  State<TodoEditPage> createState() => _TodoEditPageState();
}

class _TodoEditPageState extends State<TodoEditPage> {
  AppServices? _s;
  final _titleCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  DateTime? _due;
  String? _repeatRule;
  bool _loading = false;
  bool _loaded = false;

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      if (widget.id != null && !_loaded) {
        _loaded = true;
        _load(s, widget.id!);
      }
    }
  }

  Future<void> _load(AppServices s, int id) => _TodoEditPageActions(this).loadImpl(s, id);

  Future<void> _pickDue() => _TodoEditPageActions(this).pickDueImpl();

  Future<void> _save() => _TodoEditPageActions(this).saveImpl();

  Future<void> _addSub() => _TodoEditPageActions(this).addSubImpl();

  static String _repeatLabel(String r) {
    switch (r) {
      case 'daily':
        return '每天';
      case 'weekly':
        return '每周';
      case 'monthly':
        return '每月';
      case 'yearly':
        return '每年';
      default:
        return '不重复';
    }
  }

  @override
  void dispose() {
    _subCtrl.dispose();
    super.dispose();
  }

  Future<void> _archive() => _TodoEditPageActions(this).archiveImpl();

  @override
  Widget build(BuildContext context) => _TodoEditPageBody(this).buildImpl(context);
}
