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

  Widget _body(PaperTheme t) {
    switch (_stage) {
      case _Stage.pick:
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
          children: [
            PaperCard(
              child: Column(
                children: [
                  Container(
                    width: 74,
                    height: 74,
                    decoration: BoxDecoration(color: t.colors.accentSoft, borderRadius: BorderRadius.circular(22)),
                    child: Icon(Icons.camera_alt_outlined, size: 34, color: t.colors.accentStrong),
                  ),
                  const SizedBox(height: 12),
                  Text(_generic ? AppStrings.of(context).tr('拍照或选择图片取字') : AppStrings.of(context).tr('对准票据拍照'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.colors.text)),
                  const SizedBox(height: 6),
                  Text(
                    _generic ? AppStrings.of(context).tr('识别出的文字可编辑、复制；不会自动记账') : AppStrings.of(context).tr('本地 PP-OCRv6 取字 + 纯本地规则提取金额/日期/商户/发票号；字段提取结果不上云'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.hint),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _pick(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt, size: 18),
                          label: Text(AppStrings.of(context).tr('拍照')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pick(ImageSource.gallery),
                          icon: const Icon(Icons.image_outlined, size: 18),
                          label: Text(AppStrings.of(context).tr('相册')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PaperCard(
              color: t.colors.accentSoft,
              child: Text(AppStrings.of(context).tr('识别约 1 秒/页；低置信度字段会留空，由你补填后再确认。系统分享接收的图片也可进入此流程（后续实现）。'), style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
            ),
          ],
        );
      case _Stage.recognizing:
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
          children: [
            if (_imagePath != null) _imagePreview(t),
            const SizedBox(height: 20),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 12),
            Text(AppStrings.of(context).tr('本地识别中…（预处理 → OCR 取字 → 字段提取 → 分类候选）'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: t.colors.hint)),
          ],
        );
      case _Stage.failed:
        return Column(
          children: [
            if (_imagePath != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: _imagePreview(t)),
            Expanded(
              child: EmptyState(
                title: AppStrings.of(context).tr('识别失败'),
                hint: '${_error ?? '没识别到有效内容'}。可重拍，或直接手动录入；失败不会阻塞流程。',
                icon: Icons.error_outline,
                action: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton(onPressed: () => setState(() => _stage = _Stage.pick), child: Text(AppStrings.of(context).tr('重拍'))),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: () => context.pushReplacement('/ledger/new'), child: Text(AppStrings.of(context).tr('手动录入'))),
                  ],
                ),
              ),
            ),
          ],
        );
      case _Stage.confirm:
        return _confirmBody(t);
    }
  }

  Widget _imagePreview(PaperTheme t) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 150,
        width: double.infinity,
        color: t.colors.surface2,
        child: _imagePath != null
            ? Image.file(File(_imagePath!), fit: BoxFit.cover, errorBuilder: (context, error, stack) => Center(child: Icon(Icons.image_outlined, size: 36, color: t.colors.hint)))
            : const SizedBox.shrink(),
      ),
    );
  }

  Widget _confirmBody(PaperTheme t) {
    final partial = _result?.outcome == OcrOutcome.partial;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
      children: [
        if (_imagePath != null) _imagePreview(t),
        const SizedBox(height: 10),
        if (partial)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              children: [
                PaperBadge(label: AppStrings.of(context).tr('部分字段置信度低'), kind: BadgeKind.warn),
                PaperBadge(label: '${AppStrings.of(context).tr('耗时')} ${_result?.elapsedMs ?? 0} ms'),
              ],
            ),
          ),
        if (_generic) ...[
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.of(context).tr('识别文本（可编辑）'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.hint)),
                const SizedBox(height: 6),
                TextField(controller: _textCtrl, maxLines: 10, minLines: 6, decoration: InputDecoration(hintText: AppStrings.of(context).tr('识别结果…'))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _textCtrl.text));
              _snack(AppStrings.of(context).tr('已复制文本'));
            },
            icon: const Icon(Icons.copy, size: 18),
            label: Text(AppStrings.of(context).tr('复制文本')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => setState(() => _stage = _Stage.pick), child: Text(AppStrings.of(context).tr('重新选择图片'))),
          const SizedBox(height: 8),
          Text(AppStrings.of(context).tr('识别文本可编辑后保存，不会自动记账。'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: t.colors.hint)),
        ] else ...[
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.of(context).tr('确认票据信息（识别结果仅供参考，请核对）'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.hint)),
                const SizedBox(height: 10),
                TextField(controller: _amountCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppStrings.of(context).tr('金额'), prefixText: '¥ ')),
                const SizedBox(height: 10),
                TextField(controller: _dateCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('日期'), hintText: 'YYYY-MM-DD')),
                const SizedBox(height: 10),
                TextField(controller: _merchantCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('商户 / 备注'))),
                const SizedBox(height: 10),
                TextField(controller: _invoiceCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('发票号 / 税号（可选）'))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text(AppStrings.of(context).tr('分类候选（可改）'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.hint))),
              TextButton.icon(
                onPressed: _openCategories,
                icon: const Icon(Icons.add, size: 16),
                label: Text(_categories.isEmpty ? AppStrings.of(context).tr('新建分类') : AppStrings.of(context).tr('管理分类')),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _categories)
                PaperPill(label: c.name, selected: _categoryId == c.id, onTap: () => setState(() => _categoryId = _categoryId == c.id ? null : c.id)),
              if (_categories.isEmpty) Text(AppStrings.of(context).tr('还没有分类，点右上角新建'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
            ],
          ),
          const SizedBox(height: 12),
          PaperCard(
            color: t.colors.accentSoft,
            child: Text('提取字段：金额 ${_fields.amountCents != null ? Money.cents(_fields.amountCents!).format(symbol: true) : '留空'} · 日期 ${_fields.localDate ?? '留空'} · 商户 ${_fields.merchant ?? '留空'} · 发票号 ${_fields.invoiceNo ?? '留空'}', style: TextStyle(fontSize: 12, height: 1.7, color: t.colors.accentStrong)),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _confirm, child: Text(_busy ? AppStrings.of(context).tr('成账中…') : AppStrings.of(context).tr('确认成账'))),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => setState(() => _stage = _Stage.pick), child: Text(AppStrings.of(context).tr('重新选择图片'))),
        ],
      ],
    );
  }
}
