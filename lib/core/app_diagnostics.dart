import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// 一条本地运行诊断记录（只保留最近若干条，不持久化敏感信息）。
class DiagnosticEntry {
  final DateTime timestamp;
  final String level;
  final String category;
  final String message;
  final String? stack;

  const DiagnosticEntry({required this.timestamp, required this.level, required this.category, required this.message, this.stack});

  String toText() {
    final ts = timestamp.toUtc().toIso8601String();
    final suffix = stack == null || stack!.isEmpty ? '' : '\n$stack';
    return '$ts [$level] $category: $message$suffix';
  }
}

/// 轻量可观测性：内存环形诊断日志 + Flutter/Platform 未捕获错误挂接。
/// 仅用于本机诊断与反馈导出；不收集账号、密钥或令牌。
class AppDiagnostics {
  AppDiagnostics._();

  static final AppDiagnostics instance = AppDiagnostics._();
  static const int maxEntries = 500;

  final List<DiagnosticEntry> _entries = <DiagnosticEntry>[];
  final List<void Function()> _listeners = <void Function()>[];
  bool _hooksInstalled = false;

  List<DiagnosticEntry> get entries => List.unmodifiable(_entries);

  void add(String category, String message, {String level = 'info', Object? error, StackTrace? stackTrace}) {
    final full = error == null ? message : '$message: $error';
    final entry = DiagnosticEntry(
      timestamp: DateTime.now().toUtc(),
      level: level,
      category: category,
      message: redactDiagnosticText(full),
      stack: stackTrace == null ? null : redactDiagnosticText(stackTrace.toString().split('\n').take(12).join('\n')),
    );
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    _notify();
    if (kDebugMode) debugPrint('[diag][$level][$category] ${entry.message}');
  }

  void recordError(String category, Object error, StackTrace stackTrace, {String? message}) {
    add(category, message ?? 'Unhandled error', level: 'error', error: error, stackTrace: stackTrace);
  }

  String exportText() => _entries.map((e) => e.toText()).join('\n');

  void clear() {
    _entries.clear();
    _notify();
  }

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    for (final listener in List<void Function()>.of(_listeners)) {
      try {
        listener();
      } catch (_) {}
    }
  }

  /// 在 main() 尽早安装，捕获 Flutter 框架与平台未处理错误。
  void installErrorHooks() {
    if (_hooksInstalled) return;
    _hooksInstalled = true;
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      recordError('flutter', details.exception, details.stack ?? StackTrace.current, message: details.library ?? 'FlutterError');
      previous?.call(details);
    };
    ui.PlatformDispatcher.instance.onError = (error, stack) {
      recordError('platform', error, stack);
      return false;
    };
    add('app', 'error hooks installed');
  }

  /// 屏蔽常见 Token/Authorization 形态，避免诊断日志泄漏凭据。
  static String redactDiagnosticText(String input) {
    return input.replaceAllMapped(
      RegExp(r'(gh[pousr]_[A-Za-z0-9_]{10,}|github_pat_[A-Za-z0-9_]{10,}|sk-[A-Za-z0-9_-]{10,}|Bearer\s+[A-Za-z0-9._-]{10,}|AIza[0-9A-Za-z_-]{20,})'),
      (_) => '<redacted>',
    );
  }
}
