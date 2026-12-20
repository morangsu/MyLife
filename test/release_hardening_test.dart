import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('release ProGuard 配置保留 ONNX Runtime JNI 反射类', () {
    final rules = File('android/app/proguard-rules.pro').readAsStringSync();
    expect(rules, contains('-keep class ai.onnxruntime.** { *; }'));
    expect(rules, contains('-keepclassmembers class ai.onnxruntime.** { native <methods>; }'));
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('proguardFiles("proguard-rules.pro")'));
  });

  test('release R8 mapping 不改写 ai.onnxruntime 类名', () {
    final mapping = File('build/app/outputs/mapping/release/mapping.txt');
    if (!mapping.existsSync()) return;
    var checked = 0;
    for (final line in mapping.readAsLinesSync()) {
      if (!line.startsWith('ai.onnxruntime.') || !line.contains(' -> ')) continue;
      final parts = line.split(' -> ');
      if (parts.length != 2) continue;
      final original = parts[0].trim();
      if (original.contains(r'$$ExternalSyntheticLambda')) continue;
      final renamed = parts[1].split(':').first.trim();
      expect(renamed, original, reason: 'R8 不应混淆 JNI 反射访问的 ORT 类');
      checked++;
    }
    expect(checked, greaterThan(0), reason: 'release mapping 应包含 ai.onnxruntime.** 的保留记录');
  });
}
