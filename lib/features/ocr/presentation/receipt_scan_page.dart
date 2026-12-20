import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ocr_engine.dart';
import '../data/ocr_result.dart';
import '../data/ocr_save_service.dart';
import '../domain/receipt_parser.dart';
part 'receipt_scan_page_actions.dart';
part 'receipt_scan_page_sections.dart';

enum _Stage { pick, recognizing, confirm, failed }

/// O-01 ~ O-07 OCR 票据成账 / 通用取字：选图 → 本地识别 → 字段确认（低置信度留空可补填）→ 查重 → 成账（source=ocr）。
class ReceiptScanPage extends StatefulWidget {
  const ReceiptScanPage({super.key, this.initialImage});

  /// 系统分享或外部入口传入的图片路径（进入页面后自动开始识别）。
  final String? initialImage;

  @override
  State<ReceiptScanPage> createState() => _ReceiptScanPageState();
}

class _ReceiptScanPageState extends State<ReceiptScanPage> {
  AppServices? _s;
  _Stage _stage = _Stage.pick;
  String? _imagePath;
  OcrResult? _result;
  ReceiptFields _fields = const ReceiptFields();
  bool _generic = false;
  bool _busy = false;
  String? _error;
  bool _initialHandled = false;
  int? _categoryId;
  List<Category> _categories = const [];
  final _amountCtrl = TextEditingController();
  final _dateCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _invoiceCtrl = TextEditingController();
  final _textCtrl = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _loadCategories(s);
    }
    final initial = widget.initialImage;
    if (!_initialHandled && initial != null && initial.isNotEmpty) {
      _initialHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recognize(initial);
      });
    }
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _loadCategories(AppServices s) => ReceiptScanPageActions(this).loadCategoriesImpl(s);
  Future<void> _openCategories() => ReceiptScanPageActions(this).openCategoriesImpl();
  void _snack(String msg) => ReceiptScanPageActions(this).snackImpl(msg);
  Future<void> _pick(ImageSource source) => ReceiptScanPageActions(this).pickImpl(source);
  Future<void> _recognize(String path) => ReceiptScanPageActions(this).recognizeImpl(path);
  Future<void> _confirm() => ReceiptScanPageActions(this).confirmImpl();

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: _generic ? AppStrings.of(context).tr('通用取字') : AppStrings.of(context).tr('拍照记账'), subtitle: AppStrings.of(context).tr('仅在本机识别，不影响离线使用'), showBack: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  PaperPill(label: AppStrings.of(context).tr('票据成账'), selected: !_generic, onTap: () => setState(() => _generic = false)),
                  PaperPill(label: AppStrings.of(context).tr('通用取字'), selected: _generic, onTap: () => setState(() => _generic = true)),
                ],
              ),
            ),
            Expanded(child: _body(t)),
          ],
        ),
      ),
    );
  }

  Widget _body(PaperTheme t) => ReceiptScanPageSections(this).bodyImpl(t);
  Widget _imagePreview(PaperTheme t) => ReceiptScanPageSections(this).imagePreviewImpl(t);
  Widget _confirmBody(PaperTheme t) => ReceiptScanPageSections(this).confirmBodyImpl(t);
}
