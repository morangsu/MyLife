import 'package:material_ui/material_ui.dart';

import 'app/bootstrap_app.dart';
import 'app/perf_frames.dart';
import 'core/app_diagnostics.dart';

Future<void> main() async {
  StartupTrace.mark('main_enter');
  WidgetsFlutterBinding.ensureInitialized();
  AppDiagnostics.instance.installErrorHooks();
  AppDiagnostics.instance.add('app', 'main_enter');
  PerfFrameMonitor().start();
  runApp(const MyLifeBootstrapApp());
  AppDiagnostics.instance.add('app', 'runApp_returned');
  StartupTrace.mark('runApp_returned');
}
