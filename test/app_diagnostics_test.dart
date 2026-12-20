import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/app_diagnostics.dart';

void main() {
  test('AppDiagnostics records, redacts, bounds and clears', () {
    final d = AppDiagnostics.instance;
    d.clear();
    d.add('test', 'hello');
    d.recordError('test', Exception('boom ghp_abcdef1234567890'), StackTrace.current);
    expect(d.entries.length, 2);
    expect(d.exportText(), contains('<redacted>'));
    d.clear();
    expect(d.entries, isEmpty);
  });

  test('AppDiagnostics keeps only the newest entries', () {
    final d = AppDiagnostics.instance;
    d.clear();
    for (var i = 0; i < AppDiagnostics.maxEntries + 20; i++) {
      d.add('test', 'entry $i');
    }
    expect(d.entries.length, AppDiagnostics.maxEntries);
    expect(d.entries.first.message, 'entry 20');
    d.clear();
  });
}
