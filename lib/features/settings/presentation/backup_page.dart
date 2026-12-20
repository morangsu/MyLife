import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
part 'backup_page_actions.dart';
part 'backup_page_body.dart';

/// S-03 / S-04 备份导出与恢复导入。
/// M1a：zip（data.json + images/），默认明文但导出前必须明示敏感；恢复两阶段 ID 重映射，同一事务。
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  AppServices? _s;
  Future<List<File>>? _files;
  bool _busy = false;

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _files = s.backup.listBackups();
    }
  }

  Future<void> _export() => _BackupPageActions(this).exportImpl();

  Future<void> _restore(File file, {bool merge = false}) =>
      _BackupPageActions(this).restoreImpl(file, merge: merge);

  @override
  Widget build(BuildContext context) => _BackupPageBody(this).buildImpl(context);
}
