import 'package:material_ui/material_ui.dart';

import 'app/bootstrap_app.dart';
import 'app/perf_frames.dart';

Future<void> main() async {
  StartupTrace.mark('main_enter');
  WidgetsFlutterBinding.ensureInitialized();
  PerfFrameMonitor().start();
  runApp(const MyLifeBootstrapApp());
  StartupTrace.mark('runApp_returned');
}
