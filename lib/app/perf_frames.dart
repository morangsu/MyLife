import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 测量构建标记：`--dart-define=PERF_LOG=true` 时在 release/profile 也输出 [perf] 打点；
/// 正常 release 构建该常量为 false，零开销。
const bool kPerfLogs = bool.fromEnvironment('PERF_LOG');

/// 启动阶段打点（仅在 PERF_LOG=true 的测量构建中输出）。
class StartupTrace {
  static final Stopwatch _sw = Stopwatch()..start();

  static void mark(String label) {
    if (!kPerfLogs) return;
    debugPrint('[perf] startup $label=${_sw.elapsedMilliseconds}ms');
  }
}

/// Flutter 帧耗时统计（build/raster 毫秒）：每累计 60 帧输出一次 [perf] 摘要。
/// debug 构建或 PERF_LOG=true 测量构建启用；正常 release 不启用（零开销）。
class PerfFrameMonitor {
  final List<FrameTiming> _buffer = [];
  bool _started = false;

  void start() {
    if (_started || !(kDebugMode || kPerfLogs)) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    _buffer.addAll(timings);
    if (_buffer.length < 60) return;
    final builds = _buffer.map((t) => t.buildDuration.inMicroseconds / 1000.0).toList()..sort();
    final rasters = _buffer.map((t) => t.rasterDuration.inMicroseconds / 1000.0).toList()..sort();
    double avg(List<double> xs) => xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;
    double p(List<double> xs, double q) => xs.isEmpty ? 0 : xs[((xs.length - 1) * q).round()];
    debugPrint(
      '[perf] frames=${_buffer.length} avg_build_ms=${avg(builds).toStringAsFixed(2)} '
      'p90_build_ms=${p(builds, 0.9).toStringAsFixed(2)} max_build_ms=${builds.last.toStringAsFixed(2)} '
      'avg_raster_ms=${avg(rasters).toStringAsFixed(2)} p90_raster_ms=${p(rasters, 0.9).toStringAsFixed(2)} '
      'max_raster_ms=${rasters.last.toStringAsFixed(2)}',
    );
    _buffer.clear();
  }
}
